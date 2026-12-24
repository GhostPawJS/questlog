(** The [tools] namespace of the npm package. *)

let text = Json.text
let field = Json.get

(* {1 Definitions} *)

type handler = Db.t -> Json.t -> Json.t

external of_handler : handler -> Json.t = "%identity"
external of_promise : Json.t Later.t -> Json.t = "%identity"

let handler (run : Tool.run) : handler =
  match run with
  | Now run -> fun db input -> Tool.to_json (run db input)
  | Later run -> fun db input -> of_promise (Later.map Tool.to_json (run db input))

(** The answer to input that is no data. *)
let refuse_data (tool : Tool.tool) input error =
  let answer = Tool.to_json (Tool.refuse_input tool input [ Fault.message error ]) in
  match tool.run with Now _ -> answer | Later _ -> of_promise (Later.return answer)

let checked (tool : Tool.tool) : handler =
  let run = handler (Tool.checked tool) in
  fun db input ->
    match Given.data ~is_copied:tool.calendar input with
    | input -> run db input
    | exception error -> refuse_data tool input error

(** The bare handler: it reads calendar times but does not compare the input with the schema, except
    that nothing is written for an action or a kind that does not exist. *)
let unchecked (tool : Tool.tool) : handler =
  let run = handler tool.run in
  let refuse input message =
    Tool.to_json
      (Tool.complain message
         ~summary:
           ("Could not complete "
           ^ Text.replace_all tool.name "_" "-"
           ^ " action `"
           ^ Json.display (field input "action")
           ^ "`."))
  in
  fun db input ->
    match Given.data ~is_copied:tool.calendar (Given.input input) with
    | exception error -> refuse_data tool input error
    | input -> (
        match if tool.calendar then Moment.normalize input ~now:(Clock.now ()) else input with
        | exception error -> refuse input (Fault.message error)
        | input -> (
            match if tool.read_only then [] else Json_schema.validate_choices tool.schema input with
            | [] -> run db input
            | problems -> refuse input (Text.concat "; " problems)))

let definition (tool : Tool.tool) =
  Json.record
    [
      ("name", text tool.name);
      ("description", text tool.description);
      ("whenToUse", text tool.when_to_use);
      ("whenNotToUse", text tool.when_not_to_use);
      ("sideEffects", text (Tool.side_effects tool));
      ("readOnly", Json.boolean tool.read_only);
      ("supportsClarification", Json.boolean tool.clarifies);
      ("targetKinds", Json.list text tool.targets);
      ( "inputDescriptions",
        Json.record
          (List.map
             (fun (name, about) ->
               let unit = if Json_schema.is_time name then Json_schema.in_milliseconds else "" in
               (name, text (about ^ unit)))
             tool.inputs) );
      ("outputDescription", text tool.output);
      ("inputSchema", tool.schema.json);
      ("handler", of_handler (checked tool));
    ]

let manageHooksToolName = Tool_manage_hooks.tool.name
let manageHooksTool = definition Tool_manage_hooks.tool
let searchQuestlogToolName = Tool_search_questlog.tool.name
let searchQuestlogTool = definition Tool_search_questlog.tool
let searchQuestlogToolHandler = unchecked Tool_search_questlog.tool
let reviewQuestlogToolName = Tool_review_questlog.tool.name
let reviewQuestlogTool = definition Tool_review_questlog.tool
let reviewQuestlogToolHandler = unchecked Tool_review_questlog.tool
let inspectQuestlogItemToolName = Tool_inspect_questlog_item.tool.name
let inspectQuestlogItemTool = definition Tool_inspect_questlog_item.tool
let inspectQuestlogItemToolHandler = unchecked Tool_inspect_questlog_item.tool
let captureRumorToolName = Tool_capture_rumor.tool.name
let captureRumorTool = definition Tool_capture_rumor.tool
let captureRumorToolHandler = unchecked Tool_capture_rumor.tool
let shapeWorkToolName = Tool_shape_work.tool.name
let shapeWorkTool = definition Tool_shape_work.tool
let shapeWorkToolHandler = unchecked Tool_shape_work.tool
let planQuestToolName = Tool_plan_quest.tool.name
let planQuestTool = definition Tool_plan_quest.tool
let planQuestToolHandler = unchecked Tool_plan_quest.tool
let runQuestToolName = Tool_run_quest.tool.name
let runQuestTool = definition Tool_run_quest.tool
let runQuestToolHandler = unchecked Tool_run_quest.tool
let organizeWorkToolName = Tool_organize_work.tool.name
let organizeWorkTool = definition Tool_organize_work.tool
let organizeWorkToolHandler = unchecked Tool_organize_work.tool
let manageRepeatableToolName = Tool_manage_repeatable.tool.name
let manageRepeatableTool = definition Tool_manage_repeatable.tool
let manageRepeatableToolHandler = unchecked Tool_manage_repeatable.tool
let tagWorkToolName = Tool_tag_work.tool.name
let tagWorkTool = definition Tool_tag_work.tool
let tagWorkToolHandler = unchecked Tool_tag_work.tool
let rewardWorkToolName = Tool_reward_work.tool.name
let rewardWorkTool = definition Tool_reward_work.tool
let rewardWorkToolHandler = unchecked Tool_reward_work.tool
let retireWorkToolName = Tool_retire_work.tool.name
let retireWorkTool = definition Tool_retire_work.tool
let retireWorkToolHandler = unchecked Tool_retire_work.tool
let dueToolName = Tool_due.tool.name
let dueTool = definition Tool_due.tool

let questlogTools =
  Json.list Fun.id
    [
      manageHooksTool;
      searchQuestlogTool;
      reviewQuestlogTool;
      inspectQuestlogItemTool;
      captureRumorTool;
      shapeWorkTool;
      planQuestTool;
      runQuestTool;
      organizeWorkTool;
      manageRepeatableTool;
      tagWorkTool;
      rewardWorkTool;
      retireWorkTool;
      dueTool;
    ]

let listQuestlogToolDefinitions () = Json.of_array (Array.copy (Json.to_array questlogTools))

let getQuestlogToolByName name =
  Given.nullable Fun.id
    (List.find_opt (fun tool -> field tool "name" == text name) (Json.items questlogTools))

let questlogToolMappings =
  let mapping ?action ?notes source tool =
    Json.record
      ([ ("source", text source); ("tool", text tool) ]
      @ Encode.optional "action" text action
      @ Encode.optional "notes" text notes)
  in
  Json.list Fun.id
    [
      mapping "selectDue" dueToolName;
      mapping "tickQuestlog" manageHooksToolName ~action:"tick";
      mapping "searchQuestlog" searchQuestlogToolName;
      mapping "listRumors" reviewQuestlogToolName ~action:"rumors";
      mapping "listQuestlines" reviewQuestlogToolName ~action:"questlines";
      mapping "listOpenQuests" reviewQuestlogToolName ~action:"quests.open";
      mapping "listActiveQuests" reviewQuestlogToolName ~action:"quests.active";
      mapping "listInProgressQuests" reviewQuestlogToolName ~action:"quests.in_progress";
      mapping "listAvailableQuests" reviewQuestlogToolName ~action:"quests.available";
      mapping "listBlockedQuests" reviewQuestlogToolName ~action:"quests.blocked";
      mapping "listDeferredQuests" reviewQuestlogToolName ~action:"quests.deferred";
      mapping "listDueSoonQuests" reviewQuestlogToolName ~action:"quests.due_soon";
      mapping "listOverdueQuests" reviewQuestlogToolName ~action:"quests.overdue";
      mapping "listScheduledNow" reviewQuestlogToolName ~action:"quests.scheduled_now";
      mapping "listScheduledForDay" reviewQuestlogToolName ~action:"quests.scheduled_for_day";
      mapping "listMissedScheduledQuests" reviewQuestlogToolName ~action:"quests.missed_scheduled";
      mapping "listResolvedQuests" reviewQuestlogToolName ~action:"quests.resolved";
      mapping "listDueRepeatableQuestAnchors" reviewQuestlogToolName
        ~action:"repeatables.due_anchors";
      mapping "getRumorDetail" inspectQuestlogItemToolName ~action:"rumor";
      mapping "getQuestDetail" inspectQuestlogItemToolName ~action:"quest";
      mapping "getQuestlineDetail" inspectQuestlogItemToolName ~action:"questline";
      mapping "getRepeatableQuestOrThrow" inspectQuestlogItemToolName ~action:"repeatable_quest"
        ~notes:"Internal read used so repeatables can also be inspected by the facade.";
      mapping "getRumorOutputs" inspectQuestlogItemToolName ~action:"rumor"
        ~notes:"Folded into rumor detail data instead of exposed separately.";
      mapping "captureRumor" captureRumorToolName;
      mapping "settleRumor" shapeWorkToolName ~action:"settle_rumor";
      mapping "dismissRumor" shapeWorkToolName ~action:"dismiss_rumor";
      mapping "reopenRumor" shapeWorkToolName ~action:"reopen_rumor";
      mapping "createQuest" shapeWorkToolName ~action:"create_quest";
      mapping "createQuestline" shapeWorkToolName ~action:"create_questline";
      mapping "moveQuestToQuestline" shapeWorkToolName ~action:"attach_quest_to_questline";
      mapping "detachQuestFromQuestline" shapeWorkToolName ~action:"detach_quest_from_questline";
      mapping "reviseQuestObjective" planQuestToolName ~action:"revise_objective";
      mapping "planQuestTime" planQuestToolName ~action:"set_time";
      mapping "startQuest" runQuestToolName ~action:"start";
      mapping "logQuestEffort" runQuestToolName ~action:"log_effort";
      mapping "finishQuest" runQuestToolName ~action:"finish";
      mapping "abandonQuest" runQuestToolName ~action:"abandon";
      mapping "abandonQuestAndSpawnFollowups" runQuestToolName ~action:"abandon_and_spawn_followups";
      mapping "updateQuestline" organizeWorkToolName ~action:"set_questline_fields";
      mapping "archiveQuestline" organizeWorkToolName ~action:"archive_questline";
      mapping "addUnlock" organizeWorkToolName ~action:"add_unlock";
      mapping "removeUnlock" organizeWorkToolName ~action:"remove_unlock";
      mapping "replaceUnlocks" organizeWorkToolName ~action:"replace_unlocks";
      mapping "createRepeatableQuest" manageRepeatableToolName ~action:"create";
      mapping "updateRepeatableQuest" manageRepeatableToolName ~action:"update";
      mapping "archiveRepeatableQuest" manageRepeatableToolName ~action:"archive";
      mapping "spawnDueRepeatableQuests" manageRepeatableToolName ~action:"spawn_due";
      mapping "tagQuest" tagWorkToolName ~action:"add";
      mapping "untagQuest" tagWorkToolName ~action:"remove";
      mapping "replaceQuestTags" tagWorkToolName ~action:"replace";
      mapping "replaceRepeatableQuestTags" tagWorkToolName ~action:"replace_repeatable";
      mapping "addQuestReward" rewardWorkToolName ~action:"add";
      mapping "updateQuestReward" rewardWorkToolName ~action:"update";
      mapping "removeQuestReward" rewardWorkToolName ~action:"remove";
      mapping "claimQuestReward" rewardWorkToolName ~action:"claim";
      mapping "replaceRepeatableQuestRewards" rewardWorkToolName
        ~action:"replace_repeatable_template";
      mapping "softDeleteRumor" retireWorkToolName ~action:"hide_rumor";
      mapping "softDeleteQuest" retireWorkToolName ~action:"hide_quest";
      mapping "softDeleteQuestline" retireWorkToolName ~action:"hide_questline";
      mapping "softDeleteRepeatableQuest" retireWorkToolName ~action:"hide_repeatable"
        ~notes:"Canonical hide path for repeatable quests after the boundary review.";
    ]

(* {1 Tools of others} *)

(** Has the fields that hold times say so, as those of questlog's own tools do. *)
let describe_times : Json.t -> Json.t -> string -> unit =
  [%mel.raw
    {|(schema, descriptions, unit) => {
	const isTime = (name) => name === 'now' || name.endsWith('At');
	const visit = (schema) => {
		for (const [name, property] of Object.entries(schema.properties ?? {})) {
			if (['dueAt', 'scheduledStartAt', 'scheduledEndAt'].includes(name)) {
				const canClear = property.oneOf?.filter((branch) => branch.type === 'null') ?? [];
				property.type = undefined;
				property.oneOf = [{ type: 'integer' }, { type: 'string' }, ...canClear];
				property.description = `${property.description ?? ''} Accepts epoch ms (>= 1e12), ISO datetime, YYYY-MM-DD, today, tomorrow, +Nd/+Nh. Calendar days use UTC boundaries (dueAt: end of day); tz selects the local day for relative dates.`;
			} else if (isTime(name)) property.description = (property.description ?? '') + unit;
			visit(property);
		}
		if (schema.items) visit(schema.items);
		for (const branch of schema.oneOf ?? []) visit(branch);
	};
	visit(schema);
	for (const name of Object.keys(descriptions)) if (isTime(name)) descriptions[name] += unit;
}|}]

let copy : Json.t -> Json.t = [%mel.raw "record => ({ ...record })"]

(** Has a tool check its input before it runs; the definition itself is changed and answered. *)
let defineQuestlogTool tool =
  let descriptions = copy (field tool "inputDescriptions") in
  describe_times (field tool "inputSchema") descriptions Json_schema.in_milliseconds;
  Json.set_own tool "inputDescriptions" descriptions;
  let invoke : Json.t -> Db.t -> Json.t -> Json.t =
    [%mel.raw "handler => (db, input) => handler(db, input)"]
  in
  let run = invoke (field tool "handler") in
  let checked db input =
    let schema = Json_schema.of_json (field tool "inputSchema") in
    let name = Json.display (field tool "name") in
    let problems =
      match Json_schema.validate schema (Given.data ~is_copied:false input) with
      | [] when List.exists (fun (tool : Tool.tool) -> tool.calendar && tool.name = name) Tools.all
        -> (
          match Moment.normalize (Given.data ~is_copied:true input) ~now:(Clock.now ()) with
          | _ -> []
          | exception error -> [ Fault.message error ])
      | problems -> problems
      | exception error -> [ Fault.message error ]
    in
    match problems with
    | [] -> run db input
    | problems ->
        Tool.to_json (Tool.refuse_input { Tool_due.tool with name; schema } input problems)
  in
  Json.set_own tool "handler" (of_handler checked);
  tool

(* {1 Schema builders} *)

let typed : string -> Json.t -> Json.t -> Json.t =
  [%mel.raw "(type, description, options) => ({ type, description, ...options })"]

let stringSchema description options = typed "string" description options
let numberSchema description options = typed "number" description options
let integerSchema description options = typed "integer" description options
let booleanSchema description options = typed "boolean" description options
let given name value = if Json.is_undefined value then [] else [ (name, value) ]

let arraySchema items description =
  Json.record [ ("type", text "array"); ("description", description); ("items", items) ]

let objectSchema properties required description =
  Json.record
    ([
       ("type", text "object");
       ("properties", properties);
       ("required", required);
       ("additionalProperties", Json.boolean false);
     ]
    @ given "description" description)

let enumSchema description values =
  Json.record
    ([ ("description", description); ("enum", values) ]
    @ if List.for_all Json.is_text (Json.items values) then [ ("type", text "string") ] else [])

let literalSchema value description =
  let kind =
    if Json.is_null value then "null"
    else if Json.is_text value then "string"
    else if Json.is_number value then "number"
    else "boolean"
  in
  Json.record ([ ("type", text kind); ("const", value) ] @ given "description" description)

let oneOfSchema schemas description =
  Json.record (("oneOf", schemas) :: given "description" description)

(* {1 Results} *)

let toolWarning code message = Json.record [ ("code", code); ("message", message) ]

let result ~ok ~outcome summary body options =
  let filled name =
    let value = field options name in
    if List.is_empty (Json.items value) then [] else [ (name, value) ]
  in
  let entities = field options "entities" in
  Json.record
    ([
       ("ok", Json.boolean ok);
       ("outcome", text outcome);
       ("summary", summary);
       ("entities", if Json.is_nullish entities then Json.list Fun.id [] else entities);
       body;
     ]
    @ filled "next" @ filled "warnings")

let toolSuccess summary data options =
  result ~ok:true ~outcome:"success" summary ("data", data) options

let toolNoOp summary data options = result ~ok:true ~outcome:"no_op" summary ("data", data) options

let toolNeedsClarification code question missing options =
  let clarification =
    Json.record
      [
        ("code", code);
        ("question", question);
        ("missing", missing);
        ("options", field options "options");
      ]
  in
  result ~ok:false ~outcome:"needs_clarification" question ("clarification", clarification) options

let toolFailure kind code summary message options =
  let error =
    Json.record
      [
        ("kind", kind);
        ("code", code);
        ("message", message);
        ("recovery", field options "recovery");
        ("details", field options "details");
      ]
  in
  result ~ok:false ~outcome:"error" summary ("error", error) options
