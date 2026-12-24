(** Deciding which work exists, and how it belongs together. *)

module S = Json_schema

let schema =
  S.object_
    [
      ( "action",
        S.enum
          [
            "attach_quest_to_questline";
            "create_quest";
            "create_questline";
            "detach_quest_from_questline";
            "dismiss_rumor";
            "reopen_rumor";
            "settle_rumor";
            "update_rumor";
          ]
          "Action to perform." );
      ("questId", S.integer "Quest to attach or detach.");
      ("questlineId", S.integer "Questline that should receive the quest.");
      ( "quest",
        S.object_
          [
            ("title", S.string "Title for the new quest.");
            ( "createdAt",
              S.integer "Optional creation time in epoch milliseconds; takes precedence over now."
            );
            ("now", S.integer "Optional creation timestamp in epoch milliseconds.");
            ("objective", S.string "Objective for the new quest.");
            ("questlineId", S.integer "Optional questline to place the quest in.");
            ("tags", S.array (S.string "Tag name.") "Optional tags to apply at creation.");
            ( "rewards",
              S.array
                (S.object_
                   [ ("kind", S.string "Reward kind."); ("name", S.string "Reward name.") ]
                   ~required:[ "kind"; "name" ] ())
                "Optional rewards to attach at creation." );
            ("dueAt", S.integer "Optional latest acceptable completion timestamp.");
            ("notBeforeAt", S.integer "Optional earliest actionable timestamp.");
            ("scheduledStartAt", S.integer "Optional planned schedule window start.");
            ("scheduledEndAt", S.integer "Optional planned schedule window end.");
            ("allDay", S.boolean "Whether the scheduled window is all-day.");
            ("estimateSeconds", S.integer "Optional active-effort estimate in seconds.");
          ]
          ~required:[ "title"; "objective" ] () );
      ( "questline",
        S.object_
          [
            ("title", S.string "Questline title.");
            ("now", S.integer "Optional creation timestamp in epoch milliseconds.");
            ("description", S.string "Optional questline description.");
          ]
          ~required:[ "title" ] () );
      ("rumorId", S.integer "Rumor to settle, dismiss, or reopen.");
      ("dismissedAt", S.integer "Optional dismissal timestamp.");
      ("settledAt", S.integer "Optional settlement timestamp.");
      ( "quests",
        S.array
          (S.object_
             [
               ("title", S.string "Title for a created quest.");
               ("createdAt", S.integer "Optional creation time in epoch milliseconds.");
               ("now", S.integer "Optional creation timestamp in epoch milliseconds.");
               ("objective", S.string "Objective for a created quest.");
               ("tags", S.array (S.string "Tag name.") "Optional tags to apply at creation.");
               ( "rewards",
                 S.array
                   (S.object_
                      [ ("kind", S.string "Reward kind."); ("name", S.string "Reward name.") ]
                      ~required:[ "kind"; "name" ] ())
                   "Optional rewards to attach at creation." );
               ("dueAt", S.integer "Optional latest acceptable completion timestamp.");
               ("notBeforeAt", S.integer "Optional earliest actionable timestamp.");
               ("scheduledStartAt", S.integer "Optional planned schedule window start.");
               ("scheduledEndAt", S.integer "Optional planned schedule window end.");
               ("allDay", S.boolean "Whether the scheduled window is all-day.");
               ("estimateSeconds", S.integer "Optional active-effort estimate in seconds.");
             ]
             ~required:[ "title"; "objective" ] ())
          "Quests to create during rumor settlement. Include timing and tags directly." );
      ( "now",
        S.integer
          "Optional epoch milliseconds for creation, settlement, dismissal, membership, reopen, or \
           rumor update." );
      ("title", S.string "New title for the update_rumor action.");
      ("details", S.string "New or enriched context text for the update_rumor action.");
      ( "tz",
        S.string "IANA time zone for relative calendar days; defaults to TZ or process local zone."
      );
    ]
    ~required:[ "action" ]
    ~about:
      "Create quests with timing and tags, create questlines, settle rumors into work, manage \
       quest-questline membership, or enrich open rumors with new context."
    ~required_for:
      [
        ("create_quest", [ "quest" ]);
        ("create_questline", [ "questline" ]);
        ("attach_quest_to_questline", [ "questId"; "questlineId" ]);
        ("detach_quest_from_questline", [ "questId" ]);
        ("dismiss_rumor", [ "rumorId" ]);
        ("reopen_rumor", [ "rumorId" ]);
        ("settle_rumor", [ "rumorId" ]);
        ("update_rumor", [ "rumorId" ]);
      ]
    ()

let list = Json.list Fun.id

let created ?next ~action name entity json label title =
  Tool.success
    ("Created " ^ label ^ " `" ^ title ^ "`.")
    [
      ("action", Json.text action); ("primary", entity); ("created", list [ entity ]); (name, json);
    ]
    ~entities:[ entity ] ?next

(** The answer about a rumor after an action. *)
let of_rumor ?next db ~action verb id =
  let rumor = Rumor.get db id in
  let entity = Tool.rumor_ref rumor in
  Tool.success
    (verb ^ " rumor `" ^ rumor.title ^ "`.")
    [
      ("action", Json.text action);
      ("primary", entity);
      ("updated", list [ entity ]);
      ("rumor", Encode.intake rumor (Rumor.outputs db id));
    ]
    ~entities:[ entity ] ?next

let unchanged_rumor db ~action (rumor : Rumor.t) state =
  let entity = Tool.rumor_ref rumor in
  Tool.no_op
    ("Rumor `" ^ rumor.title ^ "` is already " ^ state ^ ".")
    [
      ("action", Json.text action);
      ("primary", entity);
      ("rumor", Encode.intake rumor (Rumor.outputs db rumor.id));
    ]
    ~entities:[ entity ]

let unchanged_quest ~action (detail : Detail.t) state =
  let entity = Tool.quest_ref detail in
  Tool.no_op
    ("Quest `" ^ detail.quest.title ^ "` is " ^ state ^ ".")
    [ ("action", Json.text action); ("primary", entity); ("quest", Encode.detail detail) ]
    ~entities:[ entity ]

let settle db input id ~action ~now ~at =
  let questline = Json.get input "questline" and quests = Decode.list Decode.quest input "quests" in
  let has_questline = Json.is_truthy questline in
  if (not has_questline) && List.is_empty quests then
    Tool.clarify "How should this rumor be settled into real work?" [ "questline"; "quests" ]
  else
    let settled =
      Rumor.settle db id
        (if has_questline then Some (Decode.questline questline) else None)
        quests
        ~now:(Decode.time input "settledAt" ~default:at)
    in
    let rumor = Tool.rumor_ref settled.rumor in
    let questline =
      Option.map (fun (line : Questline.t) -> Questline.detail db line.id ~now) settled.questline
    in
    let details =
      Detail.many db (List.map (fun (quest : Quest.t) -> quest.id) settled.quests) ~now
    in
    let created =
      List.map (fun (line, _) -> Tool.questline_ref line) (Option.to_list questline)
      @ List.map Tool.quest_ref details
    in
    Tool.success
      ("Settled rumor `" ^ settled.rumor.title ^ "`.")
      [
        ("action", Json.text action);
        ("primary", rumor);
        ("created", list created);
        ("updated", list [ rumor ]);
        ("rumor", Encode.intake settled.rumor (Rumor.outputs db id));
        ( "questline",
          match questline with Some line -> Encode.progress line | None -> Json.undefined );
        ("quests", Json.list Encode.detail details);
      ]
      ~entities:(rumor :: created)
      ~next:[ Tool.review_next "quests.available" ]

let attach db id questline_id ~action ~now ~at =
  let current = Detail.get db id ~now in
  if current.quest.questline_id = Some questline_id then
    unchanged_quest ~action current "already in that questline"
  else (
    Quest.join db id (Some questline_id) ~now:at;
    let detail = Detail.get db id ~now in
    let ((questline, _) as progress) = Questline.detail db questline_id ~now in
    let entity = Tool.quest_ref detail in
    Tool.success
      ("Attached quest `" ^ detail.quest.title ^ "` to questline " ^ Num.show questline_id ^ ".")
      [
        ("action", Json.text action);
        ("primary", entity);
        ("updated", list [ entity; Tool.questline_ref questline ]);
        ("quest", Encode.detail detail);
        ("questline", Encode.progress progress);
      ]
      ~entities:[ entity; Tool.id_ref "questline" questline_id ])

let detach db id ~action ~now ~at =
  let current = Detail.get db id ~now in
  if Option.is_none current.quest.questline_id then
    unchanged_quest ~action current "not attached to a questline"
  else (
    Quest.join db id None ~now:at;
    let detail = Detail.get db id ~now in
    let entity = Tool.quest_ref detail in
    Tool.success
      ("Detached quest `" ^ detail.quest.title ^ "` from its questline.")
      [
        ("action", Json.text action);
        ("primary", entity);
        ("updated", list [ entity ]);
        ("quest", Encode.detail detail);
      ]
      ~entities:[ entity ])

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete shape-work action `" ^ action ^ "`.")
    (fun () ->
      let now = Clock.now () in
      let at = Decode.time input "now" ~default:now in
      let quest_id () = Decode.needed_id input "questId" in
      let rumor () = Rumor.get db (Decode.needed_id input "rumorId") in
      match action with
      | "create_quest" ->
          let given = Json.get input "quest" in
          let quest =
            Work.create db (Decode.quest given) ~now:(Decode.time given "now" ~default:at)
          in
          let detail = Detail.get db quest.id ~now in
          created ~action "quest" (Tool.quest_ref detail) (Encode.detail detail) "quest" quest.title
            ~next:[ Tool.inspect_next "quest" quest.id ]
      | "create_questline" ->
          let given = Json.get input "questline" in
          let questline =
            Questline.create db (Decode.questline given) ~now:(Decode.time given "now" ~default:at)
          in
          created ~action "questline" (Tool.questline_ref questline)
            (Encode.progress (Questline.detail db questline.id ~now))
            "questline" questline.title
      | "attach_quest_to_questline" ->
          attach db (quest_id ()) (Decode.needed_id input "questlineId") ~action ~now ~at
      | "detach_quest_from_questline" -> detach db (quest_id ()) ~action ~now ~at
      | "dismiss_rumor" ->
          let current = rumor () in
          if Rumor.state current = Dismissed then unchanged_rumor db ~action current "dismissed"
          else (
            ignore (Rumor.dismiss db current.id ~now:(Decode.time input "dismissedAt" ~default:at));
            of_rumor db ~action "Dismissed" current.id)
      | "reopen_rumor" ->
          let current = rumor () in
          if Rumor.state current = Unsettled then unchanged_rumor db ~action current "open"
          else (
            ignore (Rumor.reopen db current.id ~now:at);
            of_rumor db ~action "Reopened" current.id ~next:[ Tool.inspect_next "rumor" current.id ])
      | "settle_rumor" -> settle db input (Decode.needed_id input "rumorId") ~action ~now ~at
      | _ ->
          let id = Decode.needed_id input "rumorId" in
          ignore
            (Rumor.revise db id (Decode.text input "title") (Decode.text input "details") ~now:at);
          of_rumor db ~action "Updated" id ~next:[ Tool.inspect_next "rumor" id ])

let tool : Tool.tool =
  {
    name = "shape_work";
    description =
      {js|Create a quest (with timing, tags, and objective in one call), create a questline, settle a rumor into concrete work, or manage quest-questline membership. Use create_quest for clear commitments — include tags and timing directly to avoid follow-up calls.|js};
    when_to_use =
      "Use this when deciding what real work exists and how it should be grouped before or around \
       execution. Prefer a single create_quest call with all fields over separate create + \
       plan_quest + tag_work calls.";
    when_not_to_use =
      "Do not use this for quest execution steps like starting, finishing, abandoning, or logging \
       effort.";
    read_only = false;
    clarifies = true;
    targets = [ "quest"; "questline"; "rumor" ];
    inputs =
      [
        ( "action",
          "Which structure-shaping action to perform, such as settling a rumor, creating a quest, \
           or attaching a quest to a questline." );
        ("rumorId", "The rumor to dismiss, reopen, or settle when the action targets intake.");
        ( "questline",
          "Questline creation data used when creating a questline directly or as part of rumor \
           settlement. Include description for context." );
        ( "quests",
          {js|Concrete quest creation inputs when settling a rumor into real work. Each quest supports the same fields as the quest property — include timing and tags directly.|js}
        );
        ("settledAt", "Optional settlement timestamp for rumor settlement.");
        ( "quest",
          "Quest creation input when directly creating one concrete quest. Include \
           dueAt/scheduledStartAt/scheduledEndAt as epoch milliseconds (>= 1e12), ISO datetime, \
           YYYY-MM-DD, today, tomorrow or +Nd/+Nh, optional now or createdAt for historical \
           creation, tags, and rewards to create a fully specified quest in one call." );
        ("questId", "The concrete quest being attached to or detached from a questline.");
        ("questlineId", "The questline that should receive the quest for attach actions.");
        ("dismissedAt", "Optional dismissal timestamp for dismissing a rumor.");
        ( "now",
          "Optional epoch milliseconds for creation, settlement, dismissal, reopen, membership, or \
           rumor update. Nested creation timestamps and explicit action timestamps take \
           precedence." );
        ("title", "New title for the update_rumor action.");
        ( "details",
          "New or enriched context for the update_rumor action. Append evidence as rumors \
           accumulate information across conversations." );
        ("tz", "IANA time zone for relative calendar days.");
      ];
    output =
      "Returns the changed or created rumor, quest, questline, or created quest set for the \
       selected shape-work action, plus purpose-shaped primary and created or updated refs. \
       Repeated safe actions return structured no-op results, and rumor settlement can ask for \
       missing structure instead of failing.";
    schema;
    calendar = true;
    run = Now run;
  }
