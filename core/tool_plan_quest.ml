(** What a quest is about, and when. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("action", S.enum [ "revise_objective"; "revise_title"; "set_time" ] "Action to perform.");
      ("questId", S.integer "The quest to refine.");
      ("title", S.string "New title. Required for revise_title.");
      ("objective", S.string "The new quest objective text. Required for revise_objective.");
      ("notBeforeAt", S.integer "Optional earliest actionable timestamp.");
      ("dueAt", S.integer "Optional latest acceptable completion timestamp.");
      ("scheduledStartAt", S.integer "Optional planned schedule window start.");
      ("scheduledEndAt", S.integer "Optional planned schedule window end.");
      ("allDay", S.boolean "Whether the planned schedule window is all-day.");
      ("estimateSeconds", S.integer "Optional active-effort estimate in seconds.");
      ("now", S.integer "Optional update timestamp.");
      ( "tz",
        S.string "IANA time zone for relative calendar days; defaults to TZ or process local zone."
      );
    ]
    ~required:[ "action"; "questId" ] ~about:"Refine a quest objective or planning state."
    ~required_for:[ ("revise_title", [ "title" ]); ("revise_objective", [ "objective" ]) ]
    ()

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete plan-quest action `" ^ action ^ "`.")
    (fun () ->
      let now = Clock.now () in
      let at = Decode.time input "now" ~default:now in
      let id = Decode.needed_id input "questId" in
      let current = Detail.get db id ~now in
      let title = "`" ^ current.quest.title ^ "`" in
      let answer make summary detail =
        make summary
          [ ("action", Json.text action); ("quest", Encode.detail detail) ]
          ~entities:[ Tool.quest_ref detail ]
      in
      let done_ summary =
        answer (fun s d ~entities -> Tool.success s d ~entities) summary (Detail.get db id ~now)
      in
      let same what =
        answer
          (fun s d ~entities -> Tool.no_op s d ~entities)
          ("Quest " ^ title ^ " already has that " ^ what ^ ".")
          current
      in
      match action with
      | "revise_title" ->
          Quest.retitle db id (Decode.needed_text input "title") ~now:at;
          done_ ("Retitled quest " ^ Num.show id ^ ".")
      | "revise_objective" ->
          let objective = Decode.needed_text input "objective" in
          if Text.trim objective = current.quest.objective then same "objective"
          else (
            ignore (Quest.revise db id objective ~now:at);
            done_ ("Revised quest objective for " ^ title ^ "."))
      | _ ->
          let plan = Decode.plan input and quest = current.quest in
          let is_same change current =
            match change with None -> true | Some value -> value = current
          in
          if
            is_same plan.new_not_before_at quest.not_before_at
            && is_same plan.new_due_at quest.due_at
            && is_same plan.new_start_at quest.scheduled_start_at
            && is_same plan.new_end_at quest.scheduled_end_at
            && is_same plan.new_all_day quest.all_day
            && is_same plan.new_estimate_seconds quest.estimate_seconds
          then same "planning state"
          else (
            ignore (Quest.plan db id plan ~now:at);
            done_ ("Updated planning for quest " ^ title ^ ".")))

let tool : Tool.tool =
  {
    name = "plan_quest";
    description =
      "Refine a quest by revising its objective before actual start or by changing its temporal \
       planning fields.";
    when_to_use =
      "Use this when you need to sharpen what the quest means or how it is timed without starting \
       or resolving it.";
    when_not_to_use =
      "Do not use this for lifecycle execution such as start, finish, abandon, or effort logging.";
    read_only = false;
    clarifies = false;
    targets = [ "quest" ];
    inputs =
      [
        ( "action",
          "Whether to revise the quest objective or update the quest timing and estimate fields." );
        ("questId", "The concrete quest to refine.");
        ("title", "The new quest title for revise_title.");
        ("objective", "The new quest objective text for the revise-objective action.");
        ("notBeforeAt", "Optional earliest actionable timestamp for the quest.");
        ("dueAt", "Optional latest acceptable completion timestamp for the quest.");
        ("scheduledStartAt", "Optional planned schedule window start timestamp.");
        ("scheduledEndAt", "Optional planned schedule window end timestamp.");
        ("allDay", "Whether the scheduled window should be treated as all-day.");
        ("estimateSeconds", "Optional estimate of active effort in seconds.");
        ("now", "Optional timestamp for updating the quest.");
        ("tz", "IANA time zone for relative calendar days.");
      ];
    output =
      "Returns the updated quest detail after objective or planning changes. If the requested \
       planning state is already present, the tool returns a structured no-op result.";
    schema;
    calendar = true;
    run = Now run;
  }
