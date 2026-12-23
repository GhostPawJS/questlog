(** What is due soon, for consumers that take each item only once. *)

type kind =
  | Quest of int
  | Occurrence of int * float option  (** without a moment only if a caller made it so *)

type item = { kind : kind; title : string; due_at : float; overdue : bool; tags : string list }

let key = function
  | Quest id -> "quest:" ^ Num.show id
  | Occurrence (repeatable, at) ->
      "occurrence:" ^ Num.show repeatable ^ ":" ^ Option.fold at ~none:"null" ~some:Num.to_string

(** An item as callers see it. *)
let fields (item : item) =
  let kind, ids =
    match item.kind with
    | Quest id -> ("quest", [ ("questId", Json.int id) ])
    | Occurrence (repeatable, at) ->
        ( "occurrence",
          [
            ("repeatableId", Json.int repeatable);
            ("occurrenceAt", Json.number (Option.value at ~default:0.));
          ] )
  in
  (("kind", Json.text kind) :: ("key", Json.text (key item.kind)) :: ids)
  @ [
      ("title", Json.text item.title);
      ("dueAt", Json.number item.due_at);
      ("overdue", Json.boolean item.overdue);
      ("tags", Json.list Json.text item.tags);
    ]

type request = {
  within : string option;
  tag_names : string list;
  limit : float option;
  claim : string option;
  release : string option;
}

let nothing_asked = { within = None; tag_names = []; limit = None; claim = None; release = None }

type answer = { items : item list; has_more : bool; released : bool option }

(* {1 What callers ask for} *)

(** Milliseconds of a duration like [15m], [2h] or [7d]. *)
let duration text =
  let size = Text.length text in
  let digits = if size > 1 then Text.sub text 0 (size - 1) else "" in
  let unit =
    match if size > 1 then Text.sub text (size - 1) 1 else "" with
    | "m" -> 60_000.
    | "h" -> 3_600_000.
    | "d" -> Calendar.day_ms
    | _ -> 0.
  in
  if unit = 0. || not (Text.is_digits digits) then
    Fault.other "within must be a duration such as 15m, 2h, or 7d";
  let duration = Num.of_text digits *. unit in
  if Num.is_safe duration then duration else Fault.other "within is too large"

(** The key of what a release names: a quest's id, or a key. *)
let released_key text =
  if Text.is_digits text then Some ("quest:" ^ text)
  else
    let is_moment text =
      Text.is_digits
        (if Text.starts_with text "-" then Text.sub text 1 (Text.length text - 1) else text)
    in
    match Text.split text ":" with
    | [ "quest"; id ] when Text.is_digits id -> Some text
    | [ "occurrence"; id; at ] when Text.is_digits id && is_moment at -> Some text
    | _ -> None

(* {1 Claims} *)

let is_claimed db consumer key =
  Option.is_some
    (Db.one db "SELECT 1 AS found FROM due_claims WHERE consumer = ? AND item_key = ?"
       [ Db.of_text consumer; Db.of_text key ]
       (fun _ -> true))

let release db consumer key =
  Db.change db "DELETE FROM due_claims WHERE consumer = ? AND item_key = ?"
    [ Db.of_text consumer; Db.of_text key ]
  > 0

(* {1 Selection} *)

let c_id = Db.col 0 "id"
let c_title = Db.col 1 "title"
let c_repeatable = Db.col 2 "spawned_from_repeatable_id"
let c_spawned_for = Db.col 3 "spawned_for_at"
let c_due = Db.col 4 "selected_due"
let c_owner = Db.col 0 "owner"
let c_name = Db.col 1 "name"

(** The tags of each owner in the order of their normal forms. *)
let tags db owner ids =
  match ids with
  | [] -> fun _ -> []
  | ids ->
      let column = "qt." ^ Tag.key owner in
      let condition, params = Ids.condition column ids in
      Ids.group db
        ("SELECT " ^ column ^ " AS owner, t.name FROM " ^ Tag.table owner
       ^ " qt JOIN tags t ON t.id = qt.tag_id WHERE " ^ condition
       ^ " AND qt.deleted_at IS NULL AND t.deleted_at IS NULL ORDER BY owner, t.normalized_name")
        params c_owner
        (fun row -> Db.text row c_name)

(** The first quests by deadline. The start of a spawned quest counts where it has none, then the
    deadline of the questline. *)
let rec quests db ~consumer ~required ~horizon ~count ~now =
  let columns = "q.id, q.title, q.spawned_from_repeatable_id, q.spawned_for_at" in
  let is_free, consumers =
    match consumer with
    | None -> ("", [])
    | Some consumer ->
        ( " AND NOT EXISTS (SELECT 1 FROM due_claims c WHERE c.consumer = ? AND c.item_key = CASE \
           WHEN q.spawned_from_repeatable_id IS NULL THEN 'quest:' || q.id ELSE 'occurrence:' || \
           q.spawned_from_repeatable_id || ':' || COALESCE(q.spawned_for_at, 'null') END)",
          [ Db.of_text consumer ] )
  in
  let is_tagged _ =
    " AND EXISTS (SELECT 1 FROM quest_tags qt JOIN tags t ON t.id = qt.tag_id WHERE qt.quest_id = \
     q.id AND qt.deleted_at IS NULL AND t.deleted_at IS NULL AND t.normalized_name = ?)"
  in
  let filter = is_free ^ Text.concat "" (List.map is_tagged required) in
  let params = (Db.of_real horizon :: consumers) @ List.map Db.of_text required in
  let first = [ Db.of_int count ] in
  (* Two sorted lists: the first follows its index and stops early. Without [likely], SQLite would
     rather sort all that is not deleted. *)
  let rows =
    Db.all db
      ("SELECT * FROM (SELECT * FROM (SELECT " ^ columns
     ^ ", COALESCE(q.due_at, q.spawned_for_at) AS selected_due FROM quests q WHERE \
        likely(q.deleted_at IS NULL) AND q.resolved_at IS NULL AND COALESCE(q.due_at, \
        q.spawned_for_at) <= ?" ^ filter
     ^ " ORDER BY COALESCE(q.due_at, q.spawned_for_at), q.id LIMIT ?) UNION ALL SELECT * FROM \
        (SELECT " ^ columns
     ^ ", l.due_at AS selected_due FROM questlines l CROSS JOIN quests q ON q.questline_id = l.id \
        WHERE likely(l.deleted_at IS NULL) AND l.due_at <= ? AND q.deleted_at IS NULL AND \
        q.resolved_at IS NULL AND q.due_at IS NULL AND q.spawned_for_at IS NULL" ^ filter
     ^ " ORDER BY l.due_at, q.id LIMIT ?)) ORDER BY selected_due, id LIMIT ?")
      (params @ first @ params @ first @ first)
      (fun row ->
        let id = Db.int row c_id in
        let kind =
          match Db.int_opt row c_repeatable with
          | Some repeatable -> Occurrence (repeatable, Db.real_opt row c_spawned_for)
          | None -> Quest id
        in
        (id, kind, Db.text row c_title, Db.real row c_due))
  in
  (* SQL writes fractions of milliseconds in its own way, so it misses claims at such times. *)
  let is_free (_, kind, _, _) =
    match (consumer, kind) with
    | Some consumer, Occurrence (_, Some at) when not (Num.is_integer at) ->
        not (is_claimed db consumer (key kind))
    | _ -> true
  in
  let free = List.filter is_free rows in
  if List.compare_length_with rows count = 0 && List.compare_length_with free count < 0 then
    quests db ~consumer ~required ~horizon ~count:(2 * count) ~now
  else
    let tags = tags db Quest (List.map (fun (id, _, _, _) -> id) free) in
    List.map
      (fun (id, kind, title, due_at) ->
        { kind; title; due_at; overdue = due_at < now; tags = tags id })
      free

(** The first moments of a repeatable quest that have no quest yet. *)
let occurrences db (repeatable : Repeatable.t) tags ~consumer ~horizon ~count ~now =
  let offset = Option.value repeatable.due_offset_seconds ~default:0. *. 1000. in
  let found = ref [] and left = ref count in
  Repeatable.iter_unspawned db repeatable ~until:(horizon -. offset) (fun at ->
      let kind = Occurrence (repeatable.id, Some at) and due_at = at +. offset in
      let is_taken =
        match consumer with None -> false | Some consumer -> is_claimed db consumer (key kind)
      in
      if (not is_taken) && due_at <= horizon then (
        found := { kind; title = repeatable.title; due_at; overdue = due_at < now; tags } :: !found;
        decr left);
      !left > 0);
  !found

let compare a b =
  if a.due_at < b.due_at then -1
  else if a.due_at > b.due_at then 1
  else Order.compare (key a.kind) (key b.kind)

(** The first items due within a while; those that a consumer claims are not given to it again. *)
let select db request ~now =
  let horizon = now +. duration (Option.value request.within ~default:"0m") in
  let limit = Option.value request.limit ~default:100. in
  if not (Num.is_safe horizon && Num.is_integer limit && limit >= 1. && limit <= 1000.) then
    Fault.other "limit must be between 1 and 1000 and horizon must be a valid timestamp";
  let limit = int_of_float limit in
  (match request.claim with
  | Some consumer when Text.is_blank consumer -> Fault.other "claim must be a nonempty consumer"
  | _ -> ());
  let freed =
    Option.map
      (fun wanted ->
        match (request.claim, released_key wanted) with
        | Some consumer, Some key -> (consumer, key)
        | _ ->
            Fault.other
              "release requires claim and a quest id or occurrence:<repeatableId>:<timestamp>")
      request.release
  in
  let required = List.map Tag.normalize request.tag_names in
  let consumer = request.claim and count = limit + 1 in
  Db.transaction db (fun () ->
      match freed with
      | Some (consumer, key) ->
          { items = []; has_more = false; released = Some (release db consumer key) }
      | None ->
          let quests = quests db ~consumer ~required ~horizon ~count ~now in
          let repeatables = Repeatable.active db in
          let tags = tags db Repeatable (List.map (fun (r : Repeatable.t) -> r.id) repeatables) in
          let is_wanted names =
            let names = List.map Tag.normalize names in
            List.for_all (fun name -> List.mem name names) required
          in
          let occurrences =
            Slice.concat_map
              (fun (repeatable : Repeatable.t) ->
                let names = tags repeatable.id in
                if is_wanted names then
                  occurrences db repeatable names ~consumer ~horizon ~count ~now
                else [])
              repeatables
          in
          let found = List.sort compare (quests @ occurrences) in
          let items = Slice.take limit found in
          Option.iter
            (fun consumer ->
              List.iter
                (fun item ->
                  Db.run db
                    "INSERT INTO due_claims(consumer, item_key, claimed_at) VALUES (?, ?, ?)"
                    [ Db.of_text consumer; Db.of_text (key item.kind); Db.of_real now ])
                items)
            consumer;
          { items; has_more = List.compare_length_with found limit > 0; released = None })
