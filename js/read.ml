(** The [read] namespace of the npm package. *)

let getQuestDetail db id now = Encode.detail (Detail.get db id ~now:(Given.moment now))
let getQuestlineDetail db id now = Encode.progress (Questline.detail db id ~now:(Given.moment now))
let listQuestlines db now = Json.list Encode.progress (Questline.list db ~now:(Given.moment now))

let quests view db filters now =
  let now = Given.moment now and filters = Given.options filters in
  Json.list Encode.detail (Detail.list db (view now) (Decode.filter filters) ~now)

let listActiveQuests db filters now = quests (fun _ -> Active) db filters now
let listOpenQuests db filters now = quests (fun _ -> Open) db filters now
let listInProgressQuests db filters now = quests (fun _ -> In_progress) db filters now
let listResolvedQuests db filters now = quests (fun _ -> Resolved) db filters now
let listAvailableQuests db filters now = quests (fun _ -> Available) db filters now
let listBlockedQuests db filters now = quests (fun _ -> Blocked) db filters now
let listDeferredQuests db filters now = quests (fun _ -> Deferred) db filters now
let listOverdueQuests db filters now = quests (fun _ -> Overdue) db filters now
let listMissedScheduledQuests db filters now = quests (fun _ -> Missed) db filters now

let listDueSoonQuests db horizon filters now =
  quests (fun now -> Due_within (now +. Given.compared horizon)) db filters now

let listScheduledForDay db first last filters now =
  quests (fun _ -> Scheduled (Given.compared first, Given.compared last)) db filters now

let listScheduledNow db filters now = quests (fun now -> Scheduled (now, now +. 1.)) db filters now

(** Callers have to say up to when: nothing is due without a time. *)
let listDueRepeatableQuestAnchors db now =
  Json.list Encode.anchor
    (if Json.is_undefined now then [] else Repeatable.due db ~now:(Given.compared now))

let getRumorDetail db id =
  let rumor = Rumor.get db id in
  Encode.intake rumor (Rumor.outputs db id)

let getRumorOutputs db id = Encode.outputs (Rumor.outputs db id)
let listRumors db = Json.list Encode.rumor (Rumor.list db)

let searchQuestlog db query options =
  let options = Given.options options in
  Json.list Encode.hit (Search.run db query ~raw:(Decode.flag options "fts") ~now:(Clock.now ()))
