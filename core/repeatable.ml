(** Definitions that bring forth a quest at each of their moments. *)

type t = {
  id : int;
  questline_id : int option;
  title : string;
  objective : string;
  tz : string option;
  rrule : string;
  anchor_at : float;
  not_before_offset_seconds : float option;
  due_offset_seconds : float option;
  scheduled_start_offset_seconds : float option;
  scheduled_end_offset_seconds : float option;
  all_day : bool;
  estimate_seconds : float option;
  created_at : float;
  updated_at : float;
  archived_at : float option;
  deleted_at : float option;
}

let columns =
  "id, questline_id, title, objective, tz, rrule, anchor_at, not_before_offset_seconds, \
   due_offset_seconds, scheduled_start_offset_seconds, scheduled_end_offset_seconds, all_day, \
   estimate_seconds, created_at, updated_at, archived_at, deleted_at"

let c_id = Db.col 0 "id"
let c_questline = Db.col 1 "questline_id"
let c_title = Db.col 2 "title"
let c_objective = Db.col 3 "objective"
let c_tz = Db.col 4 "tz"
let c_rrule = Db.col 5 "rrule"
let c_anchor = Db.col 6 "anchor_at"
let c_not_before = Db.col 7 "not_before_offset_seconds"
let c_due = Db.col 8 "due_offset_seconds"
let c_start = Db.col 9 "scheduled_start_offset_seconds"
let c_end = Db.col 10 "scheduled_end_offset_seconds"
let c_all_day = Db.col 11 "all_day"
let c_estimate = Db.col 12 "estimate_seconds"
let c_created = Db.col 13 "created_at"
let c_updated = Db.col 14 "updated_at"
let c_archived = Db.col 15 "archived_at"
let c_deleted = Db.col 16 "deleted_at"

let of_row row =
  {
    id = Db.int row c_id;
    questline_id = Db.int_opt row c_questline;
    title = Db.text row c_title;
    objective = Db.text row c_objective;
    tz = Db.text_opt row c_tz;
    rrule = Db.text row c_rrule;
    anchor_at = Db.real row c_anchor;
    not_before_offset_seconds = Db.real_opt row c_not_before;
    due_offset_seconds = Db.real_opt row c_due;
    scheduled_start_offset_seconds = Db.real_opt row c_start;
    scheduled_end_offset_seconds = Db.real_opt row c_end;
    all_day = Db.int row c_all_day = 1;
    estimate_seconds = Db.real_opt row c_estimate;
    created_at = Db.real row c_created;
    updated_at = Db.real row c_updated;
    archived_at = Db.real_opt row c_archived;
    deleted_at = Db.real_opt row c_deleted;
  }

let get db id =
  match
    Db.one db
      ("SELECT " ^ columns ^ " FROM repeatable_quests WHERE id = ? AND deleted_at IS NULL")
      [ Db.of_int id ]
      of_row
  with
  | Some repeatable -> repeatable
  | None -> Check.missing "Repeatable quest" id

(** Those that still bring forth quests. *)
let active db =
  Db.all db
    ("SELECT " ^ columns
   ^ " FROM repeatable_quests WHERE deleted_at IS NULL AND archived_at IS NULL ORDER BY id")
    [] of_row

(* {1 Changes} *)

let check_zone tz =
  Option.iter
    (fun name ->
      let is_offset = Text.starts_with name "+" || Text.starts_with name "-" in
      if is_offset || name = "" || Option.is_none (Zones.find name) then
        Fault.other ("Invalid time zone: " ^ name))
    tz

type draft = {
  new_title : string;
  new_objective : string;
  new_questline_id : int option;
  new_tz : string option;
  new_rrule : string;
  new_anchor_at : float;
  new_not_before_offset : float option;
  new_due_offset : float option;
  new_start_offset : float option;
  new_end_offset : float option;
  new_all_day : bool;
  new_estimate : float option;
  tags : string list;
  rewards : Reward.draft list;
}

let check_not_before value = Check.not_negative value "Repeatable not-before offset"
let check_due value = Check.not_negative value "Repeatable due offset"
let check_estimate value = Check.not_negative value "Repeatable estimate"

let create db draft ~now =
  Db.transaction db (fun () ->
      let title = Check.not_empty draft.new_title "Repeatable quest title" in
      let objective = Check.not_empty draft.new_objective "Repeatable quest objective" in
      ignore (Recurrence.parse draft.new_rrule);
      check_zone draft.new_tz;
      Option.iter (Check.questline db) draft.new_questline_id;
      let not_before = check_not_before draft.new_not_before_offset in
      let due = check_due draft.new_due_offset in
      let estimate = check_estimate draft.new_estimate in
      let id =
        Db.insert db
          "INSERT INTO repeatable_quests (questline_id, title, objective, tz, rrule, anchor_at, \
           not_before_offset_seconds, due_offset_seconds, scheduled_start_offset_seconds, \
           scheduled_end_offset_seconds, all_day, estimate_seconds, created_at, updated_at) VALUES \
           (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)"
          [
            Db.of_int_opt draft.new_questline_id;
            Db.of_text title;
            Db.of_text objective;
            Db.of_text_opt draft.new_tz;
            Db.of_text draft.new_rrule;
            Db.of_real draft.new_anchor_at;
            Db.of_real_opt not_before;
            Db.of_real_opt due;
            Db.of_real_opt draft.new_start_offset;
            Db.of_real_opt draft.new_end_offset;
            Db.of_bool draft.new_all_day;
            Db.of_real_opt estimate;
            Db.of_real now;
            Db.of_real now;
          ]
      in
      if not (List.is_empty draft.tags) then Tag.replace db Repeatable id draft.tags ~now;
      if not (List.is_empty draft.rewards) then Reward.replace db Repeatable id draft.rewards ~now;
      get db id)

type revision = {
  title : string option;
  objective : string option;
  questline_id : int option option;
  tz : string option option;
  rrule : string option;
  anchor_at : float option;
  not_before_offset : float option option;
  due_offset : float option option;
  start_offset : float option option;
  end_offset : float option option;
  all_day : bool option;
  estimate : float option option;
  archived_at : float option option;
}
(** [None] keeps what is there, [Some None] clears it. *)

let unchanged =
  {
    title = None;
    objective = None;
    questline_id = None;
    tz = None;
    rrule = None;
    anchor_at = None;
    not_before_offset = None;
    due_offset = None;
    start_offset = None;
    end_offset = None;
    all_day = None;
    estimate = None;
    archived_at = None;
  }

(** Changes what quests will be from now on, not those that exist. *)
let update db id revision ~now =
  Db.transaction db (fun () ->
      let current = get db id in
      let rrule = Option.value revision.rrule ~default:current.rrule in
      ignore (Recurrence.parse rrule);
      check_zone (Option.join revision.tz);
      let text change label current =
        match change with None -> current | Some value -> Check.not_empty value label
      in
      let title = text revision.title "Repeatable quest title" current.title in
      let objective = text revision.objective "Repeatable quest objective" current.objective in
      let checked change check current =
        match change with None -> current | Some value -> check value
      in
      let not_before =
        checked revision.not_before_offset check_not_before current.not_before_offset_seconds
      in
      let due = checked revision.due_offset check_due current.due_offset_seconds in
      let estimate = checked revision.estimate check_estimate current.estimate_seconds in
      let number change current = Db.of_real_opt (Option.value change ~default:current) in
      Db.run db
        "UPDATE repeatable_quests SET questline_id = ?, title = ?, objective = ?, tz = ?, rrule = \
         ?, anchor_at = ?, not_before_offset_seconds = ?, due_offset_seconds = ?, \
         scheduled_start_offset_seconds = ?, scheduled_end_offset_seconds = ?, all_day = ?, \
         estimate_seconds = ?, archived_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL"
        [
          Db.of_int_opt (Option.value revision.questline_id ~default:current.questline_id);
          Db.of_text title;
          Db.of_text objective;
          Db.of_text_opt (Option.value revision.tz ~default:current.tz);
          Db.of_text rrule;
          Db.of_real (Option.value revision.anchor_at ~default:current.anchor_at);
          Db.of_real_opt not_before;
          Db.of_real_opt due;
          number revision.start_offset current.scheduled_start_offset_seconds;
          number revision.end_offset current.scheduled_end_offset_seconds;
          Db.of_bool (Option.value revision.all_day ~default:current.all_day);
          Db.of_real_opt estimate;
          number revision.archived_at current.archived_at;
          Db.of_real now;
          Db.of_int id;
        ];
      get db id)

let archive db id ~at ~now = update db id { unchanged with archived_at = Some (Some at) } ~now

let delete db id ~now =
  Check.repeatable db id;
  Db.run db
    "UPDATE repeatable_quests SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS \
     NULL"
    [ Db.of_real now; Db.of_real now; Db.of_int id ]

(* {1 Moments} *)

let c_spawned_for = Db.col 0 "spawned_for_at"

(* A time in the wrong unit would otherwise stand for millions of quests. *)
let check_time time =
  if Num.max time (-.time) > 253_402_300_799_999. then
    Fault.other
      "Repeatable quests cannot be followed beyond the year 9999. Times are milliseconds since \
       1970."

(** Calls [visit] with the moments up to [until] that have no quest yet, not even a deleted one, in
    ascending order and for as long as it answers [true]. *)
let iter_unspawned db (repeatable : t) ~until visit =
  let spawned =
    ref
      (Db.all db
         "SELECT spawned_for_at FROM quests WHERE spawned_from_repeatable_id = ? AND \
          spawned_for_at <= ? ORDER BY spawned_for_at"
         [ Db.of_int repeatable.id; Db.of_real until ]
         (fun row -> Db.real row c_spawned_for))
  in
  let rec is_spawned (time : float) =
    match !spawned with
    | earlier :: rest when earlier < time ->
        spawned := rest;
        is_spawned time
    | same :: _ -> same = time
    | [] -> false
  in
  if repeatable.anchor_at <= until then check_time repeatable.anchor_at;
  Recurrence.iter (Recurrence.parse repeatable.rrule)
    ~tz:repeatable.tz ~start:repeatable.anchor_at ~until (fun time ->
      check_time time;
      is_spawned time || visit time)

(** Every such moment of every active definition, the earliest first. *)
let due db ~now =
  let found = ref [] in
  List.iter
    (fun repeatable ->
      iter_unspawned db repeatable ~until:now (fun time ->
          found := (repeatable, time) :: !found;
          true))
    (active db);
  List.stable_sort
    (fun ((a : t), (x : float)) ((b : t), y) ->
      if x < y then -1 else if x > y then 1 else Int.compare a.id b.id)
    (List.rev !found)

let spawn_one db (repeatable : t) at ~now =
  let shifted = function
    | None -> Db.of_real_opt None
    | Some seconds -> Db.of_real (at +. (seconds *. 1000.))
  in
  let id =
    Db.insert db
      "INSERT INTO quests (questline_id, spawned_from_repeatable_id, spawned_for_at, title, \
       objective, created_at, updated_at, effort_seconds, estimate_seconds, not_before_at, due_at, \
       scheduled_start_at, scheduled_end_at, all_day) VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, \
       ?, ?)"
      [
        Db.of_int_opt repeatable.questline_id;
        Db.of_int repeatable.id;
        Db.of_real at;
        Db.of_text repeatable.title;
        Db.of_text repeatable.objective;
        Db.of_real now;
        Db.of_real now;
        Db.of_real_opt repeatable.estimate_seconds;
        shifted repeatable.not_before_offset_seconds;
        shifted repeatable.due_offset_seconds;
        shifted repeatable.scheduled_start_offset_seconds;
        shifted repeatable.scheduled_end_offset_seconds;
        Db.of_bool repeatable.all_day;
      ]
  in
  let origin = [ Db.of_int id; Db.of_real now; Db.of_int repeatable.id ] in
  Db.run db
    "INSERT INTO quest_tags (quest_id, tag_id, created_at) SELECT ?, tag_id, ? FROM \
     repeatable_quest_tags WHERE repeatable_quest_id = ? AND deleted_at IS NULL ORDER BY tag_id"
    origin;
  Db.run db
    "INSERT INTO quest_rewards (quest_id, kind, name, description, quantity, created_at) SELECT ?, \
     kind, name, description, quantity, ? FROM repeatable_quest_rewards WHERE repeatable_quest_id \
     = ? AND deleted_at IS NULL ORDER BY id"
    origin;
  Quest.get db id

(** Brings forth a quest for every due moment. *)
let spawn db ~now =
  Db.transaction db (fun () ->
      List.map (fun (repeatable, at) -> spawn_one db repeatable at ~now) (due db ~now))
