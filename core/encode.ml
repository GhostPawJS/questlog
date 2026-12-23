(** The JSON form of every record. Names and order of the fields are part of the published
    contract. *)

let nullable encode = function Some value -> encode value | None -> Json.null
let optional name encode = function Some value -> [ (name, encode value) ] | None -> []
let id = nullable Json.int
let number = nullable Json.number
let text = nullable Json.text
let marker = nullable (fun marker -> Json.text (Marker.id marker))

let quest_fields (quest : Quest.t) =
  [
    ("id", Json.int quest.id);
    ("questlineId", id quest.questline_id);
    ("sourceRumorId", id quest.source_rumor_id);
    ("spawnedByQuestId", id quest.spawned_by_quest_id);
    ("spawnedFromRepeatableId", id quest.spawned_from_repeatable_id);
    ("spawnedForAt", number quest.spawned_for_at);
    ("title", Json.text quest.title);
    ("objective", Json.text quest.objective);
    ("outcome", text quest.outcome);
    ("createdAt", Json.number quest.created_at);
    ("updatedAt", Json.number quest.updated_at);
    ("startedAt", number quest.started_at);
    ("resolvedAt", number quest.resolved_at);
    ("success", nullable Json.boolean quest.success);
    ("effortSeconds", Json.number quest.effort_seconds);
    ("estimateSeconds", number quest.estimate_seconds);
    ("notBeforeAt", number quest.not_before_at);
    ("dueAt", number quest.due_at);
    ("scheduledStartAt", number quest.scheduled_start_at);
    ("scheduledEndAt", number quest.scheduled_end_at);
    ("allDay", Json.boolean quest.all_day);
    ("deletedAt", number quest.deleted_at);
  ]

let quest quest = Json.record (quest_fields quest)

let reward (reward : Reward.t) =
  Json.record
    [
      ("id", Json.int reward.id);
      ("questId", Json.int reward.quest_id);
      ("kind", Json.text reward.kind);
      ("name", Json.text reward.name);
      ("description", text reward.description);
      ("quantity", number reward.quantity);
      ("createdAt", Json.number reward.created_at);
      ("claimedAt", number reward.claimed_at);
      ("deletedAt", number reward.deleted_at);
    ]

let detail_fields (detail : Detail.t) =
  quest_fields detail.quest
  @ [
      ("state", Json.text (State.quest_name detail.state));
      ("markerId", marker detail.marker);
      ("effectiveDueAt", number detail.effective_due_at);
      ("available", Json.boolean detail.available);
      ("tagNames", Json.list Json.text detail.tag_names);
      ("rewards", Json.list reward detail.rewards);
      ("unlocksQuestIds", Json.list Json.int detail.unlocks);
      ("unlockedByQuestIds", Json.list Json.int detail.unlocked_by);
    ]

let detail detail = Json.record (detail_fields detail)

let questline_fields (questline : Questline.t) =
  [
    ("id", Json.int questline.id);
    ("sourceRumorId", id questline.source_rumor_id);
    ("title", Json.text questline.title);
    ("description", text questline.description);
    ("startsAt", number questline.starts_at);
    ("dueAt", number questline.due_at);
    ("createdAt", Json.number questline.created_at);
    ("updatedAt", Json.number questline.updated_at);
    ("archivedAt", number questline.archived_at);
    ("deletedAt", number questline.deleted_at);
  ]

let questline questline = Json.record (questline_fields questline)

let progress_fields (questline, (stats : Questline.stats)) =
  questline_fields questline
  @ [
      ("totalQuests", Json.int stats.total);
      ("openQuests", Json.int stats.opened);
      ("inProgressQuests", Json.int stats.in_progress);
      ("doneQuests", Json.int stats.completed);
      ("abandonedQuests", Json.int stats.abandoned);
      ("availableQuests", Json.int stats.available);
      ("overdueQuests", Json.int stats.overdue);
    ]

(** A questline and how far it is. *)
let progress progress = Json.record (progress_fields progress)

let rumor_fields (rumor : Rumor.t) =
  [
    ("id", Json.int rumor.id);
    ("title", Json.text rumor.title);
    ("details", text rumor.details);
    ("markerId", marker (Rumor.marker rumor));
    ("createdAt", Json.number rumor.created_at);
    ("updatedAt", Json.number rumor.updated_at);
    ("settledAt", number rumor.settled_at);
    ("dismissedAt", number rumor.dismissed_at);
    ("deletedAt", number rumor.deleted_at);
  ]

let rumor rumor = Json.record (rumor_fields rumor)

let outputs (quests, questlines) =
  let output kind id = Json.record [ ("entityKind", Json.text kind); ("entityId", Json.int id) ] in
  Json.list Fun.id (List.map (output "quest") quests @ List.map (output "questline") questlines)

let intake_fields rumor produced =
  rumor_fields rumor
  @ [
      ("state", Json.text (State.rumor_name (Rumor.state rumor))); ("outputs", outputs produced);
    ]

(** A rumor and what became of it. *)
let intake rumor produced = Json.record (intake_fields rumor produced)

let settlement (settlement : Rumor.settlement) =
  Json.record
    [
      ("rumor", rumor settlement.rumor);
      ("questline", nullable questline settlement.questline);
      ("quests", Json.list quest settlement.quests);
    ]

let repeatable_fields (repeatable : Repeatable.t) =
  [
    ("id", Json.int repeatable.id);
    ("questlineId", id repeatable.questline_id);
    ("title", Json.text repeatable.title);
    ("objective", Json.text repeatable.objective);
    ("tz", text repeatable.tz);
    ("rrule", Json.text repeatable.rrule);
    ("anchorAt", Json.number repeatable.anchor_at);
    ("notBeforeOffsetSeconds", number repeatable.not_before_offset_seconds);
    ("dueOffsetSeconds", number repeatable.due_offset_seconds);
    ("scheduledStartOffsetSeconds", number repeatable.scheduled_start_offset_seconds);
    ("scheduledEndOffsetSeconds", number repeatable.scheduled_end_offset_seconds);
    ("allDay", Json.boolean repeatable.all_day);
    ("estimateSeconds", number repeatable.estimate_seconds);
    ("createdAt", Json.number repeatable.created_at);
    ("updatedAt", Json.number repeatable.updated_at);
    ("archivedAt", number repeatable.archived_at);
    ("deletedAt", number repeatable.deleted_at);
  ]

let repeatable repeatable = Json.record (repeatable_fields repeatable)

(** A time for which a repeatable quest should be there. *)
let anchor ((repeatable : Repeatable.t), at) =
  Json.record
    [
      ("repeatableQuestId", Json.int repeatable.id);
      ("anchorAt", Json.number at);
      ("markerId", Json.text (Marker.id Repeatable));
    ]

let hit (hit : Search.hit) =
  Json.record
    [
      ("entityKind", Json.text (match hit.kind with Quest -> "quest" | Rumor -> "rumor"));
      ("entityId", Json.int hit.id);
      ("title", Json.text hit.title);
      ("snippet", Json.text hit.snippet);
      ("markerId", marker hit.marker);
    ]

let due (answer : Due.answer) =
  Json.record
    ([
       ("items", Json.list (fun item -> Json.record (Due.fields item)) answer.items);
       ("hasMore", Json.boolean answer.has_more);
     ]
    @ optional "released" Json.boolean answer.released)

let hook (hook : Hook.t) =
  Json.record
    [
      ("id", Json.int hook.id);
      ("headers", Json.record (List.map (fun name -> (name, Json.text "***")) hook.header_names));
      ("scope", Json.text (if Option.is_none hook.only_tag then "database" else "tag"));
      ("url", Json.text hook.shown_url);
      ("tag", text hook.only_tag);
      ("events", hook.wanted);
      ("minGap", Json.number hook.gap);
      ("createdAt", Json.number hook.created_at);
      ("lastWake", number hook.last_wake);
      ("pending", Json.int hook.pending);
      ("failed", Json.int hook.failed);
    ]

let delivery ((delivery : Delivery.t), events) =
  Json.record
    [
      ("id", Json.text delivery.id);
      ("targetId", Json.int delivery.target_id);
      ("events", events);
      ("status", Json.text delivery.status);
      ("attempts", Json.int delivery.attempts);
      ("lastAttemptAt", number delivery.last_attempt_at);
      ("httpStatus", id delivery.http_status);
      ("errorClass", text delivery.error_class);
      ("nextAttemptAt", Json.number delivery.next_attempt_at);
    ]
