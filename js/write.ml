(** The [write] namespace of the npm package. *)

(* {1 Quests} *)

let createQuest db input =
  Encode.quest (Work.create db (Decode.quest input) ~now:(Decode.now input))

let startQuest db id at = Encode.quest (Quest.start db id ~now:(Given.time at))
let finishQuest db id outcome at = Encode.quest (Quest.finish db id outcome ~now:(Given.time at))
let abandonQuest db id outcome at = Encode.quest (Quest.abandon db id outcome ~now:(Given.time at))

let abandonQuestAndSpawnFollowups db id outcome followups at =
  let followups = Decode.to_list Decode.followup "followups" followups in
  let abandoned, created = Work.abandon_for db id outcome followups ~now:(Given.time at) in
  Json.record
    [
      ("abandonedQuest", Encode.quest abandoned); ("followupQuests", Json.list Encode.quest created);
    ]

let logQuestEffort db id seconds now =
  Encode.quest (Quest.log_effort db id seconds ~now:(Given.time now))

let planQuestTime db id input =
  let input = Given.input input in
  Encode.quest (Quest.plan db id (Decode.plan input) ~now:(Decode.now input))

let reviseQuestObjective db id objective now =
  Encode.quest (Quest.revise db id objective ~now:(Given.time now))

let softDeleteQuest db id at = Quest.delete db id ~now:(Given.time at)

(* {1 Questlines} *)

let createQuestline db input =
  Encode.questline (Questline.create db (Decode.questline input) ~now:(Decode.now input))

let updateQuestline db id input =
  let input = Given.input input in
  Encode.questline
    (Questline.update db id (Decode.questline_revision input) ~now:(Decode.now input))

let archiveQuestline db id at =
  Encode.questline (Questline.archive db id ~at:(Given.time at) ~now:(Clock.now ()))

let softDeleteQuestline db id at = Questline.delete db id ~now:(Given.time at)

let moveQuestToQuestline db id questline_id now =
  (* As an option, it would mean none. *)
  if Json.is_undefined (Json.int questline_id) then Fault.other "Questline undefined was not found.";
  Quest.join db id (Some questline_id) ~now:(Given.time now)

let detachQuestFromQuestline db id now = Quest.join db id None ~now:(Given.time now)

(* {1 Repeatable quests} *)

let createRepeatableQuest db input =
  Encode.repeatable (Repeatable.create db (Decode.repeatable input) ~now:(Decode.now input))

let updateRepeatableQuest db id input =
  let input = Given.input input in
  Encode.repeatable
    (Repeatable.update db id (Decode.repeatable_revision input) ~now:(Decode.now input))

let archiveRepeatableQuest db id at =
  Encode.repeatable (Repeatable.archive db id ~at:(Given.time at) ~now:(Clock.now ()))

let softDeleteRepeatableQuest db id at = Repeatable.delete db id ~now:(Given.time at)

let spawnDueRepeatableQuests db now =
  (* Not the current time, as elsewhere: without a time, 0.15.0 spawned nothing. *)
  Json.list Encode.quest
    (if Json.is_nullish now then [] else Repeatable.spawn db ~now:(Given.compared now))

(* {1 Rewards} *)

let addQuestReward db id input =
  Encode.reward (Reward.add db id (Decode.reward input) ~now:(Decode.now input))

let updateQuestReward db id input =
  Encode.reward (Reward.update db id (Decode.reward input) ~now:(Decode.now input))

let claimQuestReward db id at = Encode.reward (Reward.claim db id ~now:(Given.time at))
let removeQuestReward db id now = Reward.remove db id ~now:(Given.time now)

let replaceRepeatableQuestRewards db id rewards now =
  Reward.set_templates db id
    (Decode.to_list Decode.reward "rewards" (Given.each rewards))
    ~now:(Given.time now)

(* {1 Rumors} *)

let captureRumor db input =
  Encode.rumor
    (Rumor.capture db
       (Decode.needed_text input "title")
       (Decode.text input "details") ~now:(Decode.now input))

let updateRumor db id input =
  Encode.rumor
    (Rumor.revise db id (Decode.text input "title") (Decode.text input "details")
       ~now:(Decode.now input))

let dismissRumor db id at = Encode.rumor (Rumor.dismiss db id ~now:(Given.time at))
let reopenRumor db id now = Encode.rumor (Rumor.reopen db id ~now:(Given.time now))
let softDeleteRumor db id at = Rumor.delete db id ~now:(Given.time at)

let settleRumor db id input =
  let input = Given.input input in
  let questline = Json.get input "questline" and quests = Json.get input "quests" in
  Encode.settlement
    (Rumor.settle db id
       (if Json.is_truthy questline then Some (Decode.questline (Json.own questline)) else None)
       (Decode.whole_list Given.(own Decode.quest) "quests" quests)
       ~now:(Decode.time input "settledAt" ~default:(Clock.now ())))

(* {1 Tags} *)

let tagQuest db id names now = Tag.add db id (Given.tags (Given.each names)) ~now:(Given.time now)
let untagQuest db id names now = Tag.remove db id (Given.tags names) ~now:(Given.time now)
let replaceQuestTags db id names now = Tag.set db Quest id (Given.tags names) ~now:(Given.time now)

let replaceRepeatableQuestTags db id names now =
  Tag.set db Repeatable id (Given.tags names) ~now:(Given.time now)

(* {1 Unlocks} *)

let addUnlock db from_quest to_quest now = Unlock.add db ~from_quest ~to_quest ~now:(Given.time now)

let removeUnlock db from_quest to_quest now =
  Unlock.remove db ~from_quest ~to_quest ~now:(Given.time now)

let replaceUnlocks db to_quest quests now =
  let quests = if Json.is_nullish quests then quests else Given.each quests in
  Unlock.replace db ~to_quest
    (Decode.whole_list (Decode.to_id "id") "quests" quests)
    ~now:(Given.time now)
