(** Records from the JSON objects that callers pass. *)

(** A field as [read] understands it; absent, [undefined] and [null] are all nothing. *)
let field read input name =
  match Json.get input name with
  | value when Json.is_nullish value -> None
  | value -> Some (read name value)

let to_number name value =
  let value = Json.plain value in
  if Json.is_number value then Json.to_number value
  else Fault.other (name ^ ": expected a number; received " ^ Json.print value)

let to_id name value =
  let number = to_number name value in
  if Num.is_safe number then Num.to_int number
  else Fault.other (name ^ ": expected an integer; received " ^ Json.print value)

let to_text name value =
  if Json.is_text value then Json.to_text value
  else Fault.other (name ^ ": expected a string; received " ^ Json.print value)

let number = field to_number
let id = field to_id
let text = field to_text

(** What is no list must not pass for an empty one: what it stands for would be lost. *)
let to_list read name value =
  if Json.is_array value then List.map read (Json.items value)
  else Fault.other (name ^ ": expected a list; received " ^ Json.print value)

(** An optional list, which [condition && [...]] may leave out. *)
let list read input name =
  let value = Json.get input name in
  if Json.is_truthy value then to_list read name value else []

(** A list that only [undefined] and [null] may stand for as an empty one: it replaces what there
    is. *)
let whole_list read name value = if Json.is_nullish value then [] else to_list read name value

let texts input name = list (to_text name) input name
let flag input name = Json.is_truthy (Json.get input name)

let needed read input name =
  match field read input name with
  | Some value -> value
  | None -> Fault.other (name ^ ": expected a value")

let needed_text = needed to_text
let needed_id = needed to_id
let needed_number = needed to_number
let needed_list read input name = to_list read name (Json.get input name)

(** A field where [null] is a mistake and does not count as absent. *)
let strict read input name =
  match Json.get input name with
  | value when Json.is_undefined value -> None
  | value -> Some (read name value)

(** A field to change: [None] if it is not given at all, [Some None] to clear it. *)
let change read input name =
  if Json.is_undefined (Json.get input name) then None else Some (field read input name)

let time input name ~default = Option.value (number input name) ~default
let now input = time input "now" ~default:(Clock.now ())

(* {1 Records} *)

let reward input : Reward.draft =
  {
    new_kind = needed_text input "kind";
    new_name = needed_text input "name";
    new_description = text input "description";
    new_quantity = number input "quantity";
  }

(* The check of the moment itself refuses what is none. *)
let to_creation name value = if Json.is_null value then Float.nan else to_number name value

let quest input : Work.draft =
  {
    title = needed_text input "title";
    objective = needed_text input "objective";
    created_at = strict to_creation input "createdAt";
    questline_id = id input "questlineId";
    source_rumor_id = id input "sourceRumorId";
    spawned_by_quest_id = id input "spawnedByQuestId";
    spawned_from_repeatable_id = id input "spawnedFromRepeatableId";
    spawned_for_at = number input "spawnedForAt";
    estimate_seconds = number input "estimateSeconds";
    not_before_at = number input "notBeforeAt";
    due_at = number input "dueAt";
    scheduled_start_at = number input "scheduledStartAt";
    scheduled_end_at = number input "scheduledEndAt";
    all_day = flag input "allDay";
    tags = texts input "tags";
    rewards = list reward input "rewards";
  }

let followup input : Work.followup =
  let input = Json.own input in
  { quest = quest input; unlocks_parent = flag input "unlocksParent" }

let plan input : Quest.plan =
  {
    new_not_before_at = change to_number input "notBeforeAt";
    new_due_at = change to_number input "dueAt";
    new_start_at = change to_number input "scheduledStartAt";
    new_end_at = change to_number input "scheduledEndAt";
    new_all_day =
      (if Json.is_undefined (Json.get input "allDay") then None else Some (flag input "allDay"));
    new_estimate_seconds = change to_number input "estimateSeconds";
  }

let questline input : Questline.draft =
  {
    new_title = needed_text input "title";
    new_description = text input "description";
    new_starts_at = number input "startsAt";
    new_due_at = number input "dueAt";
    new_source_rumor_id = id input "sourceRumorId";
  }

let questline_revision input : Questline.revision =
  {
    title = text input "title";
    description = change to_text input "description";
    starts_at = change to_number input "startsAt";
    due_at = change to_number input "dueAt";
    archived_at = change to_number input "archivedAt";
  }

let repeatable input : Repeatable.draft =
  {
    new_title = needed_text input "title";
    new_objective = needed_text input "objective";
    new_questline_id = id input "questlineId";
    new_tz = text input "tz";
    new_rrule = needed_text input "rrule";
    new_anchor_at = needed_number input "anchorAt";
    new_not_before_offset = number input "notBeforeOffsetSeconds";
    new_due_offset = number input "dueOffsetSeconds";
    new_start_offset = number input "scheduledStartOffsetSeconds";
    new_end_offset = number input "scheduledEndOffsetSeconds";
    new_all_day = flag input "allDay";
    new_estimate = number input "estimateSeconds";
    tags = texts input "tags";
    rewards = list reward input "rewards";
  }

let repeatable_revision input : Repeatable.revision =
  {
    title = text input "title";
    objective = text input "objective";
    questline_id = change to_id input "questlineId";
    tz = change to_text input "tz";
    rrule = text input "rrule";
    anchor_at = number input "anchorAt";
    not_before_offset = change to_number input "notBeforeOffsetSeconds";
    due_offset = change to_number input "dueOffsetSeconds";
    start_offset = change to_number input "scheduledStartOffsetSeconds";
    end_offset = change to_number input "scheduledEndOffsetSeconds";
    all_day =
      (if Json.is_undefined (Json.get input "allDay") then None else Some (flag input "allDay"));
    estimate = change to_number input "estimateSeconds";
    archived_at = change to_number input "archivedAt";
  }

let due input : Due.request =
  {
    within = strict to_text input "within";
    tag_names = texts input "tags";
    limit = number input "limit";
    claim = strict to_text input "claim";
    release = strict to_text input "release";
  }

(** The quests to list; [null] and empty lists do not filter. *)
let filter input : Detail.filter =
  {
    questline_id = id input "questlineId";
    tag_names = texts input "tagNames";
    include_deleted = flag input "includeDeleted";
  }
