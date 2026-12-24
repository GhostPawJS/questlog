(** A concrete commitment with one objective and one outcome. *)

type t = {
  id : int;
  questline_id : int option;
  source_rumor_id : int option;
  spawned_by_quest_id : int option;
  spawned_from_repeatable_id : int option;
  spawned_for_at : float option;
  title : string;
  objective : string;
  outcome : string option;
  created_at : float;
  updated_at : float;
  started_at : float option;
  resolved_at : float option;
  success : bool option;
  effort_seconds : float;
  estimate_seconds : float option;
  not_before_at : float option;
  due_at : float option;
  scheduled_start_at : float option;
  scheduled_end_at : float option;
  all_day : bool;
  deleted_at : float option;
}

(** The columns that {!of_row} reads; they have to come first. *)
let columns =
  "q.id, q.questline_id, q.source_rumor_id, q.spawned_by_quest_id, q.spawned_from_repeatable_id, \
   q.spawned_for_at, q.title, q.objective, q.outcome, q.created_at, q.updated_at, q.started_at, \
   q.resolved_at, q.success, q.effort_seconds, q.estimate_seconds, q.not_before_at, q.due_at, \
   q.scheduled_start_at, q.scheduled_end_at, q.all_day, q.deleted_at"

(** How many there are. *)
let width = 22

let c_id = Db.col 0 "id"
let c_questline = Db.col 1 "questline_id"
let c_rumor = Db.col 2 "source_rumor_id"
let c_spawned_by = Db.col 3 "spawned_by_quest_id"
let c_repeatable = Db.col 4 "spawned_from_repeatable_id"
let c_spawned_for = Db.col 5 "spawned_for_at"
let c_title = Db.col 6 "title"
let c_objective = Db.col 7 "objective"
let c_outcome = Db.col 8 "outcome"
let c_created = Db.col 9 "created_at"
let c_updated = Db.col 10 "updated_at"
let c_started = Db.col 11 "started_at"
let c_resolved = Db.col 12 "resolved_at"
let c_success = Db.col 13 "success"
let c_effort = Db.col 14 "effort_seconds"
let c_estimate = Db.col 15 "estimate_seconds"
let c_not_before = Db.col 16 "not_before_at"
let c_due = Db.col 17 "due_at"
let c_start = Db.col 18 "scheduled_start_at"
let c_end = Db.col 19 "scheduled_end_at"
let c_all_day = Db.col 20 "all_day"
let c_deleted = Db.col 21 "deleted_at"

let of_row row =
  {
    id = Db.int row c_id;
    questline_id = Db.int_opt row c_questline;
    source_rumor_id = Db.int_opt row c_rumor;
    spawned_by_quest_id = Db.int_opt row c_spawned_by;
    spawned_from_repeatable_id = Db.int_opt row c_repeatable;
    spawned_for_at = Db.real_opt row c_spawned_for;
    title = Db.text row c_title;
    objective = Db.text row c_objective;
    outcome = Db.text_opt row c_outcome;
    created_at = Db.real row c_created;
    updated_at = Db.real row c_updated;
    started_at = Db.real_opt row c_started;
    resolved_at = Db.real_opt row c_resolved;
    success = Option.map (fun value -> value = 1) (Db.int_opt row c_success);
    effort_seconds = Db.real row c_effort;
    estimate_seconds = Db.real_opt row c_estimate;
    not_before_at = Db.real_opt row c_not_before;
    due_at = Db.real_opt row c_due;
    scheduled_start_at = Db.real_opt row c_start;
    scheduled_end_at = Db.real_opt row c_end;
    all_day = Db.int row c_all_day = 1;
    deleted_at = Db.real_opt row c_deleted;
  }

let select = "SELECT " ^ columns ^ " FROM quests q WHERE q.id = ? AND q.deleted_at IS NULL"

(** A quest that is not deleted, or an error. *)
let get db id =
  match Db.one db select [ Db.of_int id ] of_row with
  | Some quest -> quest
  | None -> Check.missing "Quest" id

let state quest =
  State.of_quest ~started_at:quest.started_at ~resolved_at:quest.resolved_at ~success:quest.success

(* {1 Progress} *)

let assign db id assignments values ~now =
  Db.run db
    ("UPDATE quests SET " ^ assignments ^ ", updated_at = ? WHERE id = ? AND deleted_at IS NULL")
    (values @ [ Db.of_real now; Db.of_int id ])

let start db id ~now =
  let quest = get db id in
  if Option.is_some quest.started_at then quest
  else if Option.is_some quest.resolved_at then Fault.other "Resolved quests cannot be started."
  else (
    assign db id "started_at = ?" [ Db.of_real now ] ~now;
    get db id)

let log_effort db id seconds ~now =
  if seconds <= 0. then Fault.other "Quest effort increment must be greater than zero.";
  Exact.demand ((get db id).effort_seconds +. seconds);
  assign db id "effort_seconds = effort_seconds + ?" [ Db.of_real seconds ] ~now;
  get db id

let resolve db id outcome ~success ~now =
  let quest = get db id in
  if Option.is_some quest.resolved_at then
    Fault.other "Resolved quests cannot be resolved again.";
  let outcome = Check.not_empty outcome "Quest outcome" in
  assign db id "outcome = ?, resolved_at = ?, success = ?"
    [ Db.of_text outcome; Db.of_real now; Db.of_bool success ]
    ~now;
  get db id

let finish = resolve ~success:true
let abandon = resolve ~success:false

let retitle db id title ~now =
  match Text.trim title with
  | "" -> Fault.other ("Quest title " ^ Json.print (Json.text title) ^ " must not be empty.")
  | title -> assign db id "title = ?" [ Db.of_text title ] ~now

let revise db id objective ~now =
  let quest = get db id in
  if Option.is_some quest.started_at then
    Fault.other "Quest objective cannot change after the quest has actually started.";
  let objective = Check.not_empty objective "Quest objective" in
  assign db id "objective = ?" [ Db.of_text objective ] ~now;
  get db id

(** New times of a quest: [None] keeps what is there, [Some None] clears it. *)
type plan = {
  new_not_before_at : float option option;
  new_due_at : float option option;
  new_start_at : float option option;
  new_end_at : float option option;
  new_all_day : bool option;
  new_estimate_seconds : float option option;
}

let plan db id plan ~now =
  let quest = get db id in
  let number change current = Db.of_real_opt (Option.value change ~default:current) in
  Option.iter
    (fun estimate -> ignore (Check.not_negative estimate "Quest estimate"))
    plan.new_estimate_seconds;
  assign db id
    "not_before_at = ?, due_at = ?, scheduled_start_at = ?, scheduled_end_at = ?, all_day = ?, \
     estimate_seconds = ?"
    [
      number plan.new_not_before_at quest.not_before_at;
      number plan.new_due_at quest.due_at;
      number plan.new_start_at quest.scheduled_start_at;
      number plan.new_end_at quest.scheduled_end_at;
      Db.of_bool (Option.value plan.new_all_day ~default:quest.all_day);
      number plan.new_estimate_seconds quest.estimate_seconds;
    ]
    ~now;
  get db id

let delete db id ~now =
  Check.quest db id;
  assign db id "deleted_at = ?" [ Db.of_real now ] ~now

(** Moves a quest into a questline, or out of any. *)
let join db id questline ~now =
  Check.quest db id;
  Option.iter (Check.questline db) questline;
  assign db id "questline_id = ?" [ Db.of_int_opt questline ] ~now
