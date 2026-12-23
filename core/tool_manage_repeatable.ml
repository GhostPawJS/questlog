(** Work that comes back. *)

module S = Json_schema

let schema =
  S.object_
    [
      ( "action",
        S.enum
          [ "archive"; "create"; "preview_due"; "spawn_due"; "update"; "revise" ]
          "Action to perform." );
      ("repeatableQuestId", S.integer "Repeatable quest to archive or update.");
      ( "repeatableQuest",
        S.object_
          [
            ("title", S.string "Title for the new repeatable quest.");
            ("objective", S.string "Objective for the new repeatable quest.");
            ("tz", S.nullable_string "IANA time zone for wall-clock recurrence; null uses UTC.");
            ("rrule", S.string "RRULE describing recurrence.");
            ("anchorAt", S.integer "Recurrence anchor timestamp.");
          ]
          ~required:[ "title"; "objective"; "rrule"; "anchorAt" ]
          () );
      ("title", S.string "Optional new title for the update action.");
      ("objective", S.string "Optional new objective for the update action.");
      ("questlineId", S.integer "Optional new questline id.");
      ("tz", S.nullable_string "IANA time zone; null clears it (update or revise).");
      ("rrule", S.string "Optional new RRULE.");
      ("anchorAt", S.integer "Optional new recurrence anchor timestamp.");
      ("notBeforeOffsetSeconds", S.integer "Optional new not-before offset in seconds.");
      ("dueOffsetSeconds", S.integer "Optional new due offset in seconds.");
      ("scheduledStartOffsetSeconds", S.integer "Optional new scheduled-start offset in seconds.");
      ("scheduledEndOffsetSeconds", S.integer "Optional new scheduled-end offset in seconds.");
      ("allDay", S.boolean "Whether future schedules are all-day.");
      ("estimateSeconds", S.integer "Optional new effort estimate.");
      ("archivedAt", S.integer "Optional archive timestamp.");
      ("now", S.integer "Evaluation or update timestamp.");
    ]
    ~required:[ "action" ] ~about:"Manage repeatable quest definitions and due materialization."
    ~required_for:
      [
        ("create", [ "repeatableQuest" ]);
        ("archive", [ "repeatableQuestId" ]);
        ("update", [ "repeatableQuestId" ]);
        ("revise", [ "repeatableQuestId"; "tz" ]);
      ]
    ()

let changed ~action ~list verb (repeatable : Repeatable.t) =
  let entity = Tool.repeatable_ref repeatable in
  Tool.success
    (verb ^ " repeatable quest `" ^ repeatable.title ^ "`.")
    [
      ("action", Json.text action);
      ("primary", entity);
      (list, Json.list Fun.id [ entity ]);
      ("repeatableQuest", Encode.repeatable repeatable);
    ]
    ~entities:[ entity ]

let preview db input =
  let items = List.map Tool.anchor_item (Repeatable.due db ~now:(Decode.now input)) in
  let none = List.is_empty items in
  let empty = Json.list Fun.id [] in
  Tool.success
    (if none then "No repeatable quest anchors are currently due."
     else "Found " ^ Num.show (List.length items) ^ " due repeatable anchors.")
    [
      ("action", Json.text "preview_due");
      ("created", empty);
      ("updated", empty);
      ("items", Json.list Fun.id items);
    ]
    ~entities:(List.map Tool.item_ref items)
    ~warnings:
      (if none then [ ("empty_result", "No repeatable anchors are due right now.") ] else [])

let spawn db input =
  let clock = Clock.now () in
  match Repeatable.spawn db ~now:(Decode.time input "now" ~default:clock) with
  | [] ->
      let empty = Json.list Fun.id [] in
      Tool.no_op "No repeatable quest anchors were due to spawn."
        [ ("action", Json.text "spawn_due"); ("created", empty); ("spawnedQuests", empty) ]
        ~warnings:[ ("empty_result", "There was nothing due to materialize.") ]
  | spawned ->
      let details =
        Detail.many db (List.map (fun (quest : Quest.t) -> quest.id) spawned) ~now:clock
      in
      let entities = List.map Tool.quest_ref details in
      Tool.success
        ("Spawned " ^ Num.show (List.length details) ^ " repeatable quest occurrences.")
        [
          ("action", Json.text "spawn_due");
          ("created", Json.list Fun.id entities);
          ("spawnedQuests", Json.list Encode.detail details);
        ]
        ~entities

let archive db input id =
  let current = Repeatable.get db id in
  if Option.is_none current.archived_at then
    let now = Clock.now () in
    changed ~action:"archive" ~list:"updated" "Archived"
      (Repeatable.archive db id ~at:(Decode.time input "archivedAt" ~default:now) ~now)
  else
    let entity = Tool.repeatable_ref current in
    Tool.no_op
      ("Repeatable quest `" ^ current.title ^ "` is already archived.")
      [
        ("action", Json.text "archive");
        ("primary", entity);
        ("repeatableQuest", Encode.repeatable current);
      ]
      ~entities:[ entity ]

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete manage-repeatable action `" ^ action ^ "`.")
    (fun () ->
      let id () = Decode.needed_id input "repeatableQuestId" in
      match action with
      | "preview_due" -> preview db input
      | "spawn_due" -> spawn db input
      | "create" ->
          let draft = Json.get input "repeatableQuest" in
          changed ~action ~list:"created" "Created"
            (Repeatable.create db (Decode.repeatable draft) ~now:(Decode.now draft))
      | "archive" -> archive db input (id ())
      | _ ->
          changed ~action ~list:"updated" "Updated"
            (Repeatable.update db (id ())
               (Decode.repeatable_revision input)
               ~now:(Decode.now input)))

let tool : Tool.tool =
  {
    name = "manage_repeatable";
    description =
      "Manage recurring work definitions by creating, updating, previewing, spawning, or archiving \
       repeatable quests.";
    when_to_use =
      "Use this when the work is a repeatable template or when due recurring anchors need to be \
       previewed or materialized.";
    when_not_to_use =
      "Do not use this for one-off concrete quest execution, for inspecting an existing concrete \
       quest, or for hiding a repeatable quest. Use `retire_work` for hiding.";
    read_only = false;
    clarifies = false;
    targets = [ "repeatable_quest"; "quest" ];
    inputs =
      [
        ("action", "Which repeatable quest lifecycle action to perform.");
        ("repeatableQuest", "The repeatable quest creation input used for the create action.");
        ("repeatableQuestId", "The repeatable quest definition being updated or archived.");
        ( "tz",
          "Optional IANA time zone for wall-clock recurrence; null clears it. Omit to preserve UTC \
           behavior." );
        ("rrule", "Optional new RRULE that changes future materialization behavior.");
        ("anchorAt", "Optional new recurrence anchor timestamp for future materialization.");
        ( "notBeforeOffsetSeconds",
          "Optional not-before offset in seconds applied to future spawned quests." );
        ("dueOffsetSeconds", "Optional due offset in seconds applied to future spawned quests.");
        ( "scheduledStartOffsetSeconds",
          "Optional scheduled-start offset in seconds applied to future spawned quests." );
        ( "scheduledEndOffsetSeconds",
          "Optional scheduled-end offset in seconds applied to future spawned quests." );
        ("allDay", "Whether future spawned schedule windows should be treated as all-day.");
        ("estimateSeconds", "Optional active-effort estimate in seconds for future spawned quests.");
        ("title", "Optional new repeatable quest title.");
        ("objective", "Optional new repeatable quest objective.");
        ("questlineId", "Optional questline that should own the repeatable quest.");
        ("archivedAt", "Optional archive timestamp for the archive action.");
        ( "now",
          "Evaluation or spawn timestamp for previewing or materializing due anchors; defaults to \
           the current time." );
      ];
    output =
      "Returns the changed repeatable quest, due anchor preview items, or spawned quest details \
       for the selected recurrence action. Empty previews and empty spawns return structured \
       success or no-op results, and repeatable hiding is now intentionally routed through \
       `retire_work`.";
    schema;
    calendar = false;
    run = Now run;
  }
