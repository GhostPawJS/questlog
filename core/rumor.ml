(** Something heard of that is not a commitment yet. *)

type t = {
  id : int;
  title : string;
  details : string option;
  created_at : float;
  updated_at : float;
  settled_at : float option;
  dismissed_at : float option;
  deleted_at : float option;
}

let columns = "id, title, details, created_at, updated_at, settled_at, dismissed_at, deleted_at"
let c_id = Db.col 0 "id"
let c_title = Db.col 1 "title"
let c_details = Db.col 2 "details"
let c_created = Db.col 3 "created_at"
let c_updated = Db.col 4 "updated_at"
let c_settled = Db.col 5 "settled_at"
let c_dismissed = Db.col 6 "dismissed_at"
let c_deleted = Db.col 7 "deleted_at"

let of_row row =
  {
    id = Db.int row c_id;
    title = Db.text row c_title;
    details = Db.text_opt row c_details;
    created_at = Db.real row c_created;
    updated_at = Db.real row c_updated;
    settled_at = Db.real_opt row c_settled;
    dismissed_at = Db.real_opt row c_dismissed;
    deleted_at = Db.real_opt row c_deleted;
  }

let state rumor = State.of_rumor ~settled_at:rumor.settled_at ~dismissed_at:rumor.dismissed_at
let marker rumor = Marker.of_rumor (state rumor)

let get db id =
  match
    Db.one db
      ("SELECT " ^ columns ^ " FROM rumors WHERE id = ? AND deleted_at IS NULL")
      [ Db.of_int id ] of_row
  with
  | Some rumor -> rumor
  | None -> Check.missing "Rumor" id

let list db =
  Db.all db
    ("SELECT " ^ columns ^ " FROM rumors WHERE deleted_at IS NULL ORDER BY created_at DESC, id DESC")
    [] of_row

(** The quests and the questlines that came out of a rumor. *)
let outputs db id =
  let from table =
    Db.all db
      ("SELECT id FROM " ^ table ^ " WHERE source_rumor_id = ? AND deleted_at IS NULL ORDER BY id")
      [ Db.of_int id ]
      (fun row -> Db.int row c_id)
  in
  let quests = from "quests" in
  (quests, from "questlines")

(* {1 Changes} *)

let assign db id assignments values ~now =
  Db.run db
    ("UPDATE rumors SET " ^ assignments ^ ", updated_at = ? WHERE id = ? AND deleted_at IS NULL")
    (values @ [ Db.of_real now; Db.of_int id ])

let capture db title details ~now =
  let title = Check.not_empty title "Rumor title" in
  let details = Check.optional details in
  get db
    (Db.insert db "INSERT INTO rumors (title, details, created_at, updated_at) VALUES (?, ?, ?, ?)"
       [ Db.of_text title; Db.of_text_opt details; Db.of_real now; Db.of_real now ])

(** Adds what was learned meanwhile about an open rumor. *)
let revise db id title details ~now =
  if Option.is_none title && Option.is_none details then
    Fault.other "At least one of title or details must be provided to update a rumor.";
  let current = get db id in
  let refuse reason = Fault.other ("Rumor " ^ Num.show id ^ " is " ^ reason) in
  if Option.is_some current.settled_at then refuse "already settled and cannot be updated.";
  if Option.is_some current.dismissed_at then
    refuse "dismissed and cannot be updated. Reopen it first.";
  let title =
    match title with None -> current.title | Some title -> Check.not_empty title "Rumor title"
  in
  let details = match details with None -> current.details | given -> Check.optional given in
  assign db id "title = ?, details = ?" [ Db.of_text title; Db.of_text_opt details ] ~now;
  get db id

let dismiss db id ~now =
  Check.rumor db id;
  assign db id "dismissed_at = ?, settled_at = NULL" [ Db.of_real now ] ~now;
  get db id

let reopen db id ~now =
  Check.rumor db id;
  assign db id "settled_at = NULL, dismissed_at = NULL" [] ~now;
  get db id

let delete db id ~now =
  Check.rumor db id;
  assign db id "deleted_at = ?" [ Db.of_real now ] ~now

type settlement = { rumor : t; questline : Questline.t option; quests : Quest.t list }

(** Turns a rumor into a questline, quests, both or nothing. *)
let settle db id questline quests ~now =
  Db.transaction db (fun () ->
      Check.rumor db id;
      let questline =
        Option.map
          (fun draft ->
            Questline.create db { draft with Questline.new_source_rumor_id = Some id } ~now)
          questline
      in
      let create (draft : Work.draft) =
        let questline_id =
          match draft.questline_id with
          | None -> Option.map (fun (questline : Questline.t) -> questline.id) questline
          | own -> own
        in
        Work.create db { draft with source_rumor_id = Some id; questline_id } ~now
      in
      let quests = List.map create quests in
      assign db id "settled_at = ?" [ Db.of_real now ] ~now;
      { rumor = get db id; questline; quests })
