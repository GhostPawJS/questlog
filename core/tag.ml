(** Labels on quests, and on the repeatable quests that pass them on. *)

type owner = Quest | Repeatable

let table = function Quest -> "quest_tags" | Repeatable -> "repeatable_quest_tags"
let owners = function Quest -> "quests" | Repeatable -> "repeatable_quests"

(** The column that names the owner in tables of tags and of rewards. *)
let key = function Quest -> "quest_id" | Repeatable -> "repeatable_quest_id"

(** What makes two names the same tag. *)
let normalize name = Text.replace_spaces (Text.lowercase (Text.trim name))

let c_name = Db.col 0 "name"
let c_id = Db.col 0 "id"

let find_or_create db name normalized ~now =
  match
    Db.one db "SELECT id FROM tags WHERE normalized_name = ? AND deleted_at IS NULL"
      [ Db.of_text normalized ]
      (fun row -> Db.int row c_id)
  with
  | Some id -> id
  | None ->
      Db.insert db "INSERT INTO tags (name, normalized_name, created_at) VALUES (?, ?, ?)"
        [ Db.of_text name; Db.of_text normalized; Db.of_real now ]

(** Trimmed names with their normal forms; of several names for a tag, the first one counts. *)
let distinct names =
  let known = Tbl.create () in
  List.filter_map
    (fun name ->
      let name = Text.trim name in
      let normalized = normalize name in
      if name = "" || Tbl.mem known normalized then None
      else (
        Tbl.set known normalized true;
        Some (name, normalized)))
    names

let replace db owner id names ~now =
  let table = table owner and key = key owner in
  Db.run db
    ("UPDATE " ^ table ^ " SET deleted_at = ? WHERE " ^ key ^ " = ? AND deleted_at IS NULL")
    [ Db.of_real now; Db.of_int id ];
  List.iter
    (fun (name, normalized) ->
      let tag = find_or_create db name normalized ~now in
      (* The row of a moment ago is in the way if the clock has not moved on. *)
      Db.run db
        ("INSERT INTO " ^ table ^ " (" ^ key ^ ", tag_id, created_at) VALUES (?, ?, ?) ON CONFLICT("
       ^ key ^ ", tag_id, created_at) DO UPDATE SET deleted_at = NULL")
        [ Db.of_int id; Db.of_int tag; Db.of_real now ])
    (distinct names)

let touch db owner id ~now =
  Db.run db
    ("UPDATE " ^ owners owner ^ " SET updated_at = ? WHERE id = ?")
    [ Db.of_real now; Db.of_int id ]

let names db id =
  Db.all db
    "SELECT t.name FROM quest_tags qt JOIN tags t ON t.id = qt.tag_id WHERE qt.quest_id = ? AND \
     qt.deleted_at IS NULL AND t.deleted_at IS NULL"
    [ Db.of_int id ]
    (fun row -> Db.text row c_name)

(** The names in the order of their characters. *)
let sorted db owner id =
  let table = table owner and key = key owner in
  Db.all db
    ("SELECT t.name FROM " ^ table ^ " o JOIN tags t ON t.id = o.tag_id WHERE o." ^ key
   ^ " = ? AND o.deleted_at IS NULL AND t.deleted_at IS NULL ORDER BY t.name")
    [ Db.of_int id ]
    (fun row -> Db.text row c_name)

(* {1 Changes by callers} *)

let set db owner id names ~now =
  Db.atomically db (fun () ->
      (match owner with Quest -> Check.quest db id | Repeatable -> Check.repeatable db id);
      replace db owner id names ~now;
      touch db owner id ~now)

let change db id change ~now =
  Db.atomically db (fun () ->
      Check.quest db id;
      replace db Quest id (change (names db id)) ~now;
      touch db Quest id ~now)

let add db id added ~now = change db id (fun current -> current @ added) ~now

let remove db id removed ~now =
  let plain name = Text.lowercase (Text.trim name) in
  let removed = List.map plain removed in
  change db id (List.filter (fun name -> not (List.mem (plain name) removed))) ~now
