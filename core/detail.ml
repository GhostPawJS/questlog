(** Quests with everything that surrounds them. *)

type t = {
  quest : Quest.t;
  state : State.quest;
  marker : Marker.t option;
  effective_due_at : float option;  (** the quest's own deadline, or else its questline's *)
  available : bool;
  tag_names : string list;
  rewards : Reward.t list;
  unlocks : int list;
  unlocked_by : int list;
}

type filter = { questline_id : int option; tag_names : string list; include_deleted : bool }

let everything = { questline_id = None; tag_names = []; include_deleted = false }

type view =
  | All
  | One of int
  | Many of int list
  | Active
  | Open
  | In_progress
  | Resolved
  | Available
  | Blocked
  | Deferred
  | Due_within of float
  | Overdue
  | Missed
  | Scheduled of float * float

let effective_due = "COALESCE(q.due_at, ql.due_at)"

let condition view ~now =
  let now = Db.of_real now in
  match view with
  | All -> ("TRUE", [])
  | One id -> ("q.id = ?", [ Db.of_int id ])
  | Many ids -> Ids.condition "q.id" ids
  | Active -> ("q.resolved_at IS NULL", [])
  | Open -> ("q.resolved_at IS NULL AND q.started_at IS NULL", [])
  | In_progress -> ("q.resolved_at IS NULL AND q.started_at IS NOT NULL", [])
  | Resolved -> ("q.resolved_at IS NOT NULL", [])
  | Available ->
      ( "q.deleted_at IS NULL AND q.resolved_at IS NULL AND (q.not_before_at IS NULL OR \
         q.not_before_at <= ?) AND NOT " ^ Unlock.blocks "q.id",
        [ now ] )
  | Blocked -> ("q.resolved_at IS NULL AND " ^ Unlock.blocks "q.id", [])
  | Deferred -> ("q.resolved_at IS NULL AND q.not_before_at > ?", [ now ])
  | Due_within until ->
      ( "q.resolved_at IS NULL AND " ^ effective_due ^ " >= ? AND " ^ effective_due ^ " <= ?",
        [ now; Db.of_real until ] )
  | Overdue -> ("q.resolved_at IS NULL AND " ^ effective_due ^ " < ?", [ now ])
  | Missed -> ("q.resolved_at IS NULL AND q.scheduled_end_at < ?", [ now ])
  | Scheduled (first, last) ->
      ( "q.scheduled_start_at < ? AND COALESCE(q.scheduled_end_at, q.scheduled_start_at) >= ?",
        [ Db.of_real last; Db.of_real first ] )

let conditions filter =
  let tags =
    List.map
      (fun (_, normalized) ->
        ( "q.id IN (SELECT qt.quest_id FROM tags t JOIN quest_tags qt ON qt.tag_id = t.id WHERE \
           qt.deleted_at IS NULL AND t.deleted_at IS NULL AND t.normalized_name = ?)",
          [ Db.of_text normalized ] ))
      (Tag.distinct filter.tag_names)
  in
  (if filter.include_deleted then [] else [ ("likely(q.deleted_at IS NULL)", []) ])
  @ (match filter.questline_id with
    | None -> []
    | Some id -> [ ("q.questline_id = ?", [ Db.of_int id ]) ])
  @ tags

let c_effective = Db.col Quest.width "effective_due_at"
let c_blocked = Db.col (Quest.width + 1) "blocked"
let c_owner = Db.col 0 "quest_id"
let c_name = Db.col 1 "name"
let c_other = Db.col 1 "other_id"

(** Completes rows of quests with what other tables hold about them. *)
let complete db rows ~now =
  let among column sql_before sql_after key read =
    let condition, params =
      Ids.condition column (List.map (fun ((quest : Quest.t), _, _) -> quest.id) rows)
    in
    Ids.group db (sql_before ^ condition ^ sql_after) params key read
  in
  let tags =
    among "qt.quest_id"
      "SELECT qt.quest_id, t.name FROM quest_tags qt JOIN tags t ON t.id = qt.tag_id WHERE "
      " AND qt.deleted_at IS NULL AND t.deleted_at IS NULL ORDER BY qt.quest_id, t.name" c_owner
      (fun row -> Db.text row c_name)
  in
  let rewards =
    among "quest_id"
      ("SELECT " ^ Reward.columns ^ " FROM quest_rewards WHERE ")
      " AND deleted_at IS NULL ORDER BY quest_id, created_at, id" Reward.c_quest Reward.of_row
  in
  let unlocks owner other =
    among owner
      ("SELECT " ^ owner ^ " AS quest_id, " ^ other ^ " AS other_id FROM quest_unlocks WHERE ")
      (" AND deleted_at IS NULL ORDER BY " ^ owner ^ ", " ^ other)
      c_owner
      (fun row -> Db.int row c_other)
  in
  let unlocking = unlocks "from_quest_id" "to_quest_id" in
  let unlocked = unlocks "to_quest_id" "from_quest_id" in
  List.map
    (fun ((quest : Quest.t), effective_due_at, blocked) ->
      let state = Quest.state quest and rewards = rewards quest.id in
      let deferred = match quest.not_before_at with Some at -> at > now | None -> false in
      let available =
        Option.is_none quest.deleted_at && Option.is_none quest.resolved_at && (not deferred)
        && not blocked
      in
      let unclaimed =
        List.exists (fun (reward : Reward.t) -> Option.is_none reward.claimed_at) rewards
      in
      {
        quest;
        state;
        marker = Marker.of_quest state ~available ~unclaimed ~deferred ~blocked;
        effective_due_at;
        available;
        tag_names = tags quest.id;
        rewards;
        unlocks = unlocking quest.id;
        unlocked_by = unlocked quest.id;
      })
    rows

(** Quests of a view, the newest first. SQLite takes few rows for being not deleted, and an index in
    the wanted order for a gain: [likely] and the plus lead it to the index of the view. *)
let list db view filter ~now =
  let conditions = conditions filter @ [ condition view ~now ] in
  let rows =
    Db.all db
      ("SELECT " ^ Quest.columns ^ ", " ^ effective_due
     ^ " AS effective_due_at, q.resolved_at IS NULL AND " ^ Unlock.blocks "q.id"
     ^ " AS blocked FROM quests q LEFT JOIN questlines ql ON ql.id = q.questline_id AND \
        ql.deleted_at IS NULL WHERE "
      ^ Text.concat " AND " (List.map fst conditions)
      ^ " ORDER BY +q.created_at DESC, q.id DESC")
      (Slice.concat_map snd conditions)
      (fun row -> (Quest.of_row row, Db.real_opt row c_effective, Db.int row c_blocked = 1))
  in
  if List.is_empty rows then [] else complete db rows ~now

let get db id ~now =
  match list db (One id) everything ~now with
  | detail :: _ -> detail
  | [] -> Check.missing "Quest" id

(** The quests with these ids, in their order. *)
let many db ids ~now =
  if List.is_empty ids then []
  else
    let found = Tbl.create () in
    List.iter
      (fun detail -> Tbl.set found detail.quest.id detail)
      (list db (Many ids) everything ~now);
    List.filter_map (Tbl.find found) ids
