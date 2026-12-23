(** Full-text search in quests and rumors. *)

type kind = Quest | Rumor
type hit = { kind : kind; id : int; title : string; snippet : string; marker : Marker.t option }

(* FTS5 stops reading at a zero byte, which is a gap between words like any other. *)
let quote text = "\"" ^ Text.replace_all (Text.replace_all text "\000" " ") "\"" "\"\"" ^ "\""

(** What FTS5 is asked: every word, a phrase in double quotes, or [raw] syntax as it is. *)
let expression text ~raw =
  let size = Text.length text in
  if raw then text
  else if size >= 2 && Text.starts_with text "\"" && Text.ends_with text "\"" then
    quote (Text.sub text 1 (size - 2))
  else Text.concat " " (List.map quote (Text.words text))

let c_id = Db.col 0 "id"
let c_title = Db.col 1 "title"
let c_snippet = Db.col 2 "snippet"

(* Without details, a rumor has the word null here. *)
let snippet row = Option.value (Db.text_opt row c_snippet) ~default:"null"
let c_started = Db.col 3 "started_at"
let c_resolved = Db.col 4 "resolved_at"
let c_success = Db.col 5 "success"
let c_not_before = Db.col 6 "not_before_at"
let c_unclaimed = Db.col 7 "has_unclaimed_rewards"
let c_blocked = Db.col 8 "has_blockers"
let c_settled = Db.col 3 "settled_at"
let c_dismissed = Db.col 4 "dismissed_at"

(* The cross joins keep the search outside: SQLite might as well walk over all quests and look for
   each of them in the search index. *)
let quests db expression ~now =
  Db.all db
    ("SELECT q.id, q.title, snippet(quests_fts, 1, '[', ']', '…', 10) AS snippet, q.started_at, \
      q.resolved_at, q.success, q.not_before_at, EXISTS(SELECT 1 FROM quest_rewards qr WHERE \
      qr.quest_id = q.id AND qr.deleted_at IS NULL AND qr.claimed_at IS NULL) AS \
      has_unclaimed_rewards, " ^ Unlock.blocks "q.id"
   ^ " AS has_blockers FROM quests_fts CROSS JOIN quests q ON q.id = quests_fts.rowid WHERE \
      quests_fts MATCH ? AND q.deleted_at IS NULL")
    [ Db.of_text expression ]
    (fun row ->
      let state =
        State.of_quest ~started_at:(Db.real_opt row c_started)
          ~resolved_at:(Db.real_opt row c_resolved)
          ~success:(Option.map (fun value -> value = 1) (Db.int_opt row c_success))
      in
      let deferred =
        match Db.real_opt row c_not_before with Some at -> at > now | None -> false
      in
      let blocked = Db.int row c_blocked = 1 in
      let available = state = Open && (not deferred) && not blocked in
      let unclaimed = Db.int row c_unclaimed = 1 in
      {
        kind = Quest;
        id = Db.int row c_id;
        title = Db.text row c_title;
        snippet = snippet row;
        marker = Marker.of_quest state ~available ~unclaimed ~deferred ~blocked;
      })

let rumors db expression =
  Db.all db
    "SELECT r.id, r.title, snippet(rumors_fts, 1, '[', ']', '…', 10) AS snippet, r.settled_at, \
     r.dismissed_at FROM rumors_fts CROSS JOIN rumors r ON r.id = rumors_fts.rowid WHERE \
     rumors_fts MATCH ? AND r.deleted_at IS NULL"
    [ Db.of_text expression ]
    (fun row ->
      let state =
        State.of_rumor ~settled_at:(Db.real_opt row c_settled)
          ~dismissed_at:(Db.real_opt row c_dismissed)
      in
      {
        kind = Rumor;
        id = Db.int row c_id;
        title = Db.text row c_title;
        snippet = snippet row;
        marker = Marker.of_rumor state;
      })

(** Quests, then rumors. *)
let run db text ~raw ~now =
  match Text.trim text with
  | "" -> []
  | text ->
      let expression = expression text ~raw in
      let quests = quests db expression ~now in
      quests @ rumors db expression
