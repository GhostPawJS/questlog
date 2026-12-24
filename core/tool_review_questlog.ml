(** Lists for a look at where things stand. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("countBy", S.enum [ "tag"; "prefix" ] "Count quests by tag or title prefix.");
      ( "view",
        S.enum
          [
            "deliveries";
            "questlines";
            "quests.active";
            "quests.available";
            "quests.blocked";
            "quests.deferred";
            "quests.due_soon";
            "quests.in_progress";
            "quests.missed_scheduled";
            "quests.duplicates";
            "quests.open";
            "quests.overdue";
            "quests.resolved";
            "quests.scheduled_for_day";
            "quests.scheduled_now";
            "repeatables.due_anchors";
            "rumors";
          ]
          "Which operational review surface to return." );
      ( "filters",
        S.object_
          [
            ("questlineId", S.integer "Optional questline id used by quest views.");
            ("tagNames", S.array (S.string "Tag name.") "Optional tag names used by quest views.");
            ("includeDeleted", S.boolean "Whether deleted quests should be included in quest views.");
            ("dayAt", S.integer "UTC timestamp within the day to review for scheduled-for-day.");
          ]
          ~required:[] ~about:"Optional filters for supported review surfaces." () );
      ("now", S.integer "Optional evaluation timestamp for time-sensitive views.");
    ]
    ~required:[ "view" ] ~about:"Review one questlog surface." ()

let count_by input = match Decode.text input "countBy" with Some "" -> None | by -> by

let check ~view ~counts filters =
  let has name = not (Json.is_nullish (Json.get filters name)) in
  let has_day = has "dayAt" in
  let has_quest_filters =
    has "questlineId"
    || (not (List.is_empty (Json.items (Json.get filters "tagNames"))))
    || Decode.flag filters "includeDeleted"
  in
  if counts && not (Text.starts_with view "quests.") then
    Some (Tool.refuse "Counts require a quest view." "Use a quest view.")
  else
    match view with
    | "quests.scheduled_for_day" ->
        if has_day then None
        else
          Some
            (Tool.clarify "Which day should be reviewed for the scheduled-for-day view?"
               [ "filters.dayAt" ])
    | _ when has_day ->
        Some
          (Tool.refuse "The `dayAt` filter is only valid for the scheduled-for-day view."
             {|Use `filters.dayAt` only with `view: "quests.scheduled_for_day"`.|})
    | ("rumors" | "questlines" | "deliveries") when has_quest_filters ->
        Some
          (Tool.refuse "Quest filters are not valid for this review view."
             "Use quest filters only with quest list views.")
    | "repeatables.due_anchors" when has_quest_filters ->
        Some
          (Tool.refuse "Filters are not supported for the due repeatable anchors view."
             "Call the due repeatable anchors view without quest filters.")
    | _ -> None

let quests db view input filters ~now =
  let show (view : Detail.view) = Detail.list db view filters ~now in
  match view with
  | "quests.active" -> show Active
  | "quests.in_progress" -> show In_progress
  | "quests.available" -> show Available
  | "quests.blocked" -> show Blocked
  | "quests.deferred" -> show Deferred
  | "quests.due_soon" -> show (Due_within (now +. (7. *. Calendar.day_ms)))
  | "quests.overdue" -> show Overdue
  | "quests.scheduled_now" -> show (Scheduled (now, now +. 1.))
  | "quests.missed_scheduled" -> show Missed
  | "quests.resolved" -> show Resolved
  | "quests.scheduled_for_day" ->
      let day = Decode.time (Json.get input "filters") "dayAt" ~default:now in
      let start = float_of_int (Calendar.day_of day) *. Calendar.day_ms in
      show (Scheduled (start, start +. Calendar.day_ms))
  | "quests.open" | "quests.duplicates" -> show Open
  | _ -> []

let review db view input ~now =
  let filters = Json.get input "filters" in
  let count_by = count_by input in
  let items, extra =
    match view with
    | "rumors" -> (List.map Tool.rumor_item (Rumor.list db), [])
    | "questlines" -> (List.map Tool.questline_item (Questline.list db ~now), [])
    | "repeatables.due_anchors" -> (List.map Tool.anchor_item (Repeatable.due db ~now), [])
    | _ ->
        let quests = quests db view input (Decode.filter filters) ~now in
        let groups = if view = "quests.duplicates" then Some (Groups.duplicates quests) else None in
        let quests =
          match groups with None -> quests | Some groups -> Groups.members groups quests
        in
        let counts by =
          Json.list
            (fun (key, count) -> Json.record [ ("key", Json.text key); ("count", Json.int count) ])
            (Groups.tally quests ~by_tag:(by = "tag"))
        in
        let group (ids, title) =
          Json.record [ ("ids", Json.list Json.int ids); ("title", Json.text title) ]
        in
        ( List.map Tool.quest_item quests,
          Encode.optional "counts" counts count_by
          @ Encode.optional "groups" (Json.list group) groups )
  in
  let count = List.length items in
  Tool.success
    (match count with
    | 0 -> "No items are currently in the `" ^ view ^ "` view."
    | 1 -> "Found 1 item."
    | _ -> "Found " ^ Num.show count ^ " items.")
    ([
       ("view", Json.text view);
       ("items", Json.list Fun.id (if Option.is_none count_by then items else []));
     ]
    @ extra
    @ [ ("count", Json.int count); ("appliedFilters", filters); ("evaluatedAt", Json.number now) ])
    ~entities:(List.map Tool.item_ref items)
    ~warnings:
      (if count = 0 then [ ("empty_result", "This review view is currently empty.") ] else [])

let run db input =
  let view = Json.to_text (Json.get input "view") and filters = Json.get input "filters" in
  Tool.guard ~summary:("Could not review `" ^ view ^ "`.") @@ fun () ->
  let now = Decode.now input in
  match check ~view ~counts:(Option.is_some (count_by input)) filters with
  | Some answer -> answer
  | None when view = "deliveries" ->
      let deliveries = Delivery.list db ~all:false ~quest_id:None in
      Tool.success "Pending and failed deliveries."
        [
          ("view", Json.text view);
          ("items", Json.list Fun.id []);
          ("deliveries", Json.list Encode.delivery deliveries);
          ("count", Json.int (List.length deliveries));
          ("appliedFilters", filters);
          ("evaluatedAt", Json.number now);
        ]
  | None -> review db view input ~now

let tool : Tool.tool =
  {
    name = "review_questlog";
    description =
      "Review one operational questlog surface such as available quests, open rumors, blocked \
       work, or due repeatable anchors.";
    when_to_use =
      "Use this when you want a dashboard-style list view instead of inspecting one specific item.";
    when_not_to_use =
      "Do not use this when you already know the exact item you want to inspect in depth.";
    read_only = true;
    clarifies = true;
    targets = [ "quest"; "questline"; "repeatable_quest"; "rumor" ];
    inputs =
      [
        ("countBy", "Count quests by tag or title prefix.");
        ( "view",
          "Which operational read surface to return, such as available quests, open rumors, or due \
           repeatable anchors." );
        ( "filters",
          "Optional quest-list filters. Questline, tag, and deleted filters apply only to quest \
           views. `dayAt` applies only to the scheduled-for-day view." );
        ( "now",
          "Optional evaluation timestamp used for time-sensitive views like availability, overdue \
           status, and due repeatable anchors." );
      ];
    output =
      "Returns compact list items for the chosen view, the item count, the applied filters, and \
       the evaluation timestamp. Empty views return a structured success result, and the \
       scheduled-for-day view can ask for a missing day instead of failing.";
    schema;
    calendar = false;
    run = Now run;
  }
