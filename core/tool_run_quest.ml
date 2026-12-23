(** Doing the work: start, effort, end. *)

module S = Json_schema

let schema =
  S.object_
    [
      ( "action",
        S.enum
          [ "start"; "log_effort"; "finish"; "abandon"; "abandon_and_spawn_followups" ]
          "Action to perform." );
      ("questId", S.integer "Quest whose execution state should change.");
      ("startedAt", S.integer "Optional start timestamp for the start action.");
      ("force", S.boolean "Start despite unmet unlock prerequisites. Defaults to false.");
      ( "effortSeconds",
        S.integer "Positive active-effort increment in seconds. Required for log_effort." );
      ("now", S.integer "Optional epoch milliseconds for any lifecycle action.");
      ( "outcome",
        S.string
          "Terminal outcome text. Required for finish, abandon, and abandon_and_spawn_followups." );
      ("resolvedAt", S.integer "Optional resolved timestamp for finish or abandon actions.");
      ( "followups",
        S.array
          (S.object_
             [
               ("title", S.string "Title for a follow-up quest.");
               ("objective", S.string "Objective for a follow-up quest.");
             ]
             ~required:[ "title"; "objective" ] ())
          "Follow-up quests to create atomically. Required for abandon_and_spawn_followups." );
    ]
    ~required:[ "action"; "questId" ] ~about:"Run quest lifecycle actions."
    ~required_for:
      [ ("abandon_and_spawn_followups", [ "followups" ]); ("log_effort", [ "effortSeconds" ]) ]
    ()

let titles details = Text.concat ", " (List.map (fun (d : Detail.t) -> d.quest.title) details)

(** The answer about a quest after an action. *)
let answer ?(created = []) ?warnings ~action ~before ~after (detail : Detail.t) =
  let entity = Tool.quest_ref detail in
  let created_refs = List.map Tool.quest_ref created in
  let list = Json.list Fun.id in
  let if_created fields = if List.is_empty created then [] else fields in
  Tool.success
    (before ^ "`" ^ detail.quest.title ^ "`" ^ after)
    ([ ("action", Json.text action); ("primary", entity) ]
    @ if_created [ ("created", list created_refs) ]
    @ [ ("updated", list [ entity ]); ("quest", Encode.detail detail) ]
    @ if_created [ ("followupQuests", Json.list Encode.detail created) ])
    ~entities:(entity :: created_refs) ?warnings
    ~next:(match created with [ only ] -> [ Tool.inspect_next "quest" only.quest.id ] | _ -> [])

let start db input (current : Detail.t) ~now =
  let quest = current.quest in
  let entity = Tool.quest_ref current in
  if Option.is_some quest.resolved_at then
    Tool.complain "Resolved quests cannot be started." ~entities:[ entity ]
      ~summary:("Could not start quest `" ^ quest.title ^ "`.")
  else if Option.is_some quest.started_at then
    Tool.no_op
      ("Quest `" ^ quest.title ^ "` is already started.")
      [ ("action", Json.text "start"); ("primary", entity); ("quest", Encode.detail current) ]
      ~entities:[ entity ]
  else
    let blockers = Detail.many db (Unlock.blockers db quest.id) ~now in
    if List.is_empty blockers || Decode.flag input "force" then (
      let at = Decode.time input "startedAt" ~default:(Decode.time input "now" ~default:now) in
      ignore (Quest.start db quest.id ~now:at);
      answer ~action:"start" ~before:"Started quest " ~after:"." (Detail.get db quest.id ~now)
        ~warnings:
          (if List.is_empty blockers then []
           else
             [
               ( "derived_value_used",
                 "Forced start with unmet prerequisites: " ^ titles blockers ^ "." );
             ]))
    else
      let next (blocker : Detail.t) =
        Tool.inspect_next "quest" blocker.quest.id
          ~message:("Inspect and finish blocker \"" ^ blocker.quest.title ^ "\".")
      in
      Tool.failure ~kind:"domain" ~code:"invalid_state"
        ("Quest \"" ^ quest.title ^ "\" is blocked by " ^ titles blockers ^ ".")
        "Finish the blocking prerequisites before starting this quest, or set force to true."
        ~entities:(entity :: List.map Tool.quest_ref blockers)
        ~next:(List.map next blockers)

let abandon_for db input (current : Detail.t) ~action ~outcome ~at ~now =
  match Json.items (Json.get input "followups") with
  | [] ->
      Tool.refuse "Follow-up quests are required for this action."
        "Provide at least one follow-up quest, or use the plain abandon action instead."
        ~entities:[ Tool.quest_ref current ]
  | followups ->
      let id = current.quest.id in
      let _, created =
        Work.abandon_for db id outcome (List.map Decode.followup followups) ~now:at
      in
      let details =
        Detail.many db (id :: List.map (fun (quest : Quest.t) -> quest.id) created) ~now
      in
      answer ~action ~before:"Abandoned quest " ~after:" and created follow-up work."
        ~created:(List.tl details) (List.hd details)

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete run-quest action `" ^ action ^ "`.")
    (fun () ->
      let id = Decode.needed_id input "questId" and now = Clock.now () in
      let current = Detail.get db id ~now in
      let at = Decode.time input "now" ~default:now in
      let answer before = answer ~action ~before ~after:"." (Detail.get db id ~now) in
      match (action, Decode.text input "outcome") with
      | "start", _ -> start db input current ~now
      | "log_effort", _ ->
          ignore (Quest.log_effort db id (Decode.needed_number input "effortSeconds") ~now:at);
          answer "Logged effort on quest "
      | _, None ->
          Tool.clarify
            ("What outcome should be recorded for quest `" ^ current.quest.title ^ "`?")
            [ "outcome" ]
      | _, Some outcome -> (
          let at = Decode.time input "resolvedAt" ~default:at in
          match action with
          | "finish" ->
              ignore (Quest.finish db id outcome ~now:at);
              answer "Finished quest "
          | "abandon" ->
              ignore (Quest.abandon db id outcome ~now:at);
              answer "Abandoned quest "
          | _ -> abandon_for db input current ~action ~outcome ~at ~now))

let tool : Tool.tool =
  {
    name = "run_quest";
    description =
      "Run quest lifecycle actions such as starting, logging effort, finishing, abandoning, or \
       abandoning and spawning follow-up quests atomically.";
    when_to_use = "Use this for actual execution lifecycle steps after the quest already exists.";
    when_not_to_use = "Do not use this for work shaping, planning-only edits, tagging, or rewards.";
    read_only = false;
    clarifies = false;
    targets = [ "quest" ];
    inputs =
      [
        ("action", "Which execution lifecycle step to perform on the quest.");
        ("questId", "The concrete quest whose execution state should change.");
        ("startedAt", "Optional actual start timestamp for the start action.");
        ("force", "Start despite unmet unlock prerequisites. Defaults to false.");
        ("effortSeconds", "Positive active-effort increment in seconds for the log-effort action.");
        ( "now",
          "Optional epoch milliseconds for any lifecycle action; explicit startedAt or resolvedAt \
           takes precedence." );
        ("outcome", "Terminal outcome text for finish or abandon actions.");
        ("resolvedAt", "Optional terminal timestamp for finish or abandon actions.");
        ( "followups",
          "Follow-up quest creation inputs used only for the abandon-and-spawn-followups action." );
      ];
    output =
      "Returns the updated quest detail after the selected lifecycle action, plus purpose-shaped \
       primary, updated, and created refs when follow-up work is spawned. Safe repeated starts \
       return structured no-op results.";
    schema;
    calendar = false;
    run = Now run;
  }
