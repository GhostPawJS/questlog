(** A longer arc of related quests, which may lend them its deadline. *)

type t = {
  id : int;
  source_rumor_id : int option;
  title : string;
  description : string option;
  starts_at : float option;
  due_at : float option;
  created_at : float;
  updated_at : float;
  archived_at : float option;
  deleted_at : float option;
}

let columns =
  "id, source_rumor_id, title, description, starts_at, due_at, created_at, updated_at, \
   archived_at, deleted_at"

let c_id = Db.col 0 "id"
let c_rumor = Db.col 1 "source_rumor_id"
let c_title = Db.col 2 "title"
let c_description = Db.col 3 "description"
let c_starts = Db.col 4 "starts_at"
let c_due = Db.col 5 "due_at"
let c_created = Db.col 6 "created_at"
let c_updated = Db.col 7 "updated_at"
let c_archived = Db.col 8 "archived_at"
let c_deleted = Db.col 9 "deleted_at"

let of_row row =
  {
    id = Db.int row c_id;
    source_rumor_id = Db.int_opt row c_rumor;
    title = Db.text row c_title;
    description = Db.text_opt row c_description;
    starts_at = Db.real_opt row c_starts;
    due_at = Db.real_opt row c_due;
    created_at = Db.real row c_created;
    updated_at = Db.real row c_updated;
    archived_at = Db.real_opt row c_archived;
    deleted_at = Db.real_opt row c_deleted;
  }

let get db id =
  match
    Db.one db
      ("SELECT " ^ columns ^ " FROM questlines WHERE id = ? AND deleted_at IS NULL")
      [ Db.of_int id ]
      of_row
  with
  | Some questline -> questline
  | None -> Check.missing "Questline" id

(* {1 Changes} *)

type draft = {
  new_title : string;
  new_description : string option;
  new_starts_at : float option;
  new_due_at : float option;
  new_source_rumor_id : int option;
}

let create db draft ~now =
  let title = Check.not_empty draft.new_title "Questline title" in
  Option.iter (Check.rumor db) draft.new_source_rumor_id;
  get db
    (Db.insert db
       "INSERT INTO questlines (source_rumor_id, title, description, starts_at, due_at, \
        created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
       [
         Db.of_int_opt draft.new_source_rumor_id;
         Db.of_text title;
         Db.of_text_opt (Check.optional draft.new_description);
         Db.of_real_opt draft.new_starts_at;
         Db.of_real_opt draft.new_due_at;
         Db.of_real now;
         Db.of_real now;
       ])

type revision = {
  title : string option;
  description : string option option;
  starts_at : float option option;
  due_at : float option option;
  archived_at : float option option;
}
(** [None] keeps what is there, [Some None] clears it. *)

let unchanged =
  { title = None; description = None; starts_at = None; due_at = None; archived_at = None }

let update db id (revision : revision) ~now =
  Db.transaction db (fun () ->
      let current = get db id in
      let title =
        match revision.title with
        | None -> current.title
        | Some title -> Check.not_empty title "Questline title"
      in
      let description =
        match revision.description with
        | None -> current.description
        | Some description -> Check.optional description
      in
      let time change current = Db.of_real_opt (Option.value change ~default:current) in
      Db.run db
        "UPDATE questlines SET title = ?, description = ?, starts_at = ?, due_at = ?, archived_at \
         = ?, updated_at = ? WHERE id = ?"
        [
          Db.of_text title;
          Db.of_text_opt description;
          time revision.starts_at current.starts_at;
          time revision.due_at current.due_at;
          time revision.archived_at current.archived_at;
          Db.of_real now;
          Db.of_int id;
        ];
      get db id)

let archive db id ~at ~now = update db id { unchanged with archived_at = Some (Some at) } ~now

let delete db id ~now =
  Check.questline db id;
  Db.run db
    "UPDATE questlines SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL"
    [ Db.of_real now; Db.of_real now; Db.of_int id ]

(* {1 Progress} *)

type stats = {
  total : int;
  opened : int;
  in_progress : int;
  completed : int;
  abandoned : int;
  available : int;
  overdue : int;
}

let no_quests =
  {
    total = 0;
    opened = 0;
    in_progress = 0;
    completed = 0;
    abandoned = 0;
    available = 0;
    overdue = 0;
  }

let c_questline = Db.col 0 "questline_id"
let c_total = Db.col 1 "total_quests"
let c_opened = Db.col 2 "open_quests"
let c_in_progress = Db.col 3 "in_progress_quests"
let c_completed = Db.col 4 "done_quests"
let c_abandoned = Db.col 5 "abandoned_quests"
let c_available = Db.col 6 "available_quests"
let c_overdue = Db.col 7 "overdue_quests"

(** Counts the quests of questlines; [which] is a condition on [q.questline_id]. The plus keeps
    SQLite from taking the index on [deleted_at], which would have it sort all quests to group them.
*)
let stats db which params ~now =
  (* Nothing is due before a time that is none; as NULL it would leave the counts empty. *)
  let now = if now > 0. then now else 0. in
  let counts = Tbl.create () in
  Db.iter db
    ("SELECT q.questline_id, COUNT(*) AS total_quests, SUM(q.started_at IS NULL AND q.resolved_at \
      IS NULL) AS open_quests, SUM(q.started_at IS NOT NULL AND q.resolved_at IS NULL) AS \
      in_progress_quests, SUM(q.resolved_at IS NOT NULL AND q.success = 1) AS done_quests, \
      SUM(q.resolved_at IS NOT NULL AND q.success = 0) AS abandoned_quests, SUM(q.resolved_at IS \
      NULL AND (q.not_before_at IS NULL OR q.not_before_at <= ?) AND NOT " ^ Unlock.blocks "q.id"
   ^ ") AS available_quests, SUM(q.resolved_at IS NULL AND COALESCE(q.due_at, ql.due_at, ?) < ?) \
      AS overdue_quests FROM quests q LEFT JOIN questlines ql ON ql.id = q.questline_id AND \
      ql.deleted_at IS NULL WHERE +q.deleted_at IS NULL AND " ^ which ^ " GROUP BY q.questline_id")
    ([ Db.of_real now; Db.of_real now; Db.of_real now ] @ params)
    (fun row ->
      Tbl.set counts (Db.int row c_questline)
        {
          total = Db.int row c_total;
          opened = Db.int row c_opened;
          in_progress = Db.int row c_in_progress;
          completed = Db.int row c_completed;
          abandoned = Db.int row c_abandoned;
          available = Db.int row c_available;
          overdue = Db.int row c_overdue;
        });
  fun id -> Option.value (Tbl.find counts id) ~default:no_quests

let detail db id ~now =
  let questline = get db id in
  (questline, stats db "q.questline_id = ?" [ Db.of_int id ] ~now id)

let list db ~now =
  match
    Db.all db
      ("SELECT " ^ columns
     ^ " FROM questlines WHERE deleted_at IS NULL ORDER BY created_at DESC, id DESC")
      [] of_row
  with
  | [] -> []
  | questlines ->
      let stats = stats db "q.questline_id IS NOT NULL" [] ~now in
      List.map (fun (questline : t) -> (questline, stats questline.id)) questlines
