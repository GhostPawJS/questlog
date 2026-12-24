(** One item in depth. *)

module S = Json_schema

let schema =
  S.object_
    [
      ( "target",
        S.object_
          [
            ( "kind",
              S.enum
                [ "quest"; "questline"; "repeatable_quest"; "rumor" ]
                "The kind of item to inspect." );
            ("id", S.integer "The numeric id of the item to inspect.");
          ]
          ~required:[ "kind"; "id" ] ~about:"The specific item to inspect." () );
      ("detailLevel", S.enum [ "compact"; "full" ] "How much detail to return.");
      ("now", S.integer "Optional evaluation timestamp for time-sensitive detail.");
    ]
    ~required:[ "target" ] ~about:"Inspect one specific questlog item." ()

let of_quest db id ~is_full ~now =
  let detail = Detail.get db id ~now in
  let quest = detail.quest in
  let compact () =
    Tool.resolution quest
    @ [
        ("id", Json.int quest.id);
        ("title", Json.text quest.title);
        ("objective", Json.text quest.objective);
        ("state", Json.text (State.quest_name detail.state));
        ("markerId", Encode.marker detail.marker);
        ("available", Json.boolean detail.available);
        ("effectiveDueAt", Encode.number detail.effective_due_at);
        ("tagNames", Json.list Json.text detail.tag_names);
        ("questlineId", Encode.id quest.questline_id);
        ("sourceRumorId", Encode.id quest.source_rumor_id);
        ("spawnedFromRepeatableId", Encode.id quest.spawned_from_repeatable_id);
      ]
  in
  let origin kind id = Option.map (Tool.id_ref kind) id in
  let origins =
    [
      origin "questline" quest.questline_id;
      origin "rumor" quest.source_rumor_id;
      origin "quest" quest.spawned_by_quest_id;
      origin "repeatable_quest" quest.spawned_from_repeatable_id;
    ]
  in
  ( Tool.quest_ref detail,
    quest.title,
    (if is_full then Encode.detail_fields detail else compact ()),
    List.filter_map Fun.id origins @ List.map Tool.reward_ref detail.rewards )

let of_questline db id ~is_full ~now =
  let (((questline : Questline.t), stats) as progress) = Questline.detail db id ~now in
  let compact () =
    [
      ("id", Json.int questline.id);
      ("title", Json.text questline.title);
      ("description", Encode.text questline.description);
      ("dueAt", Encode.number questline.due_at);
      ("archivedAt", Encode.number questline.archived_at);
      ("totalQuests", Json.int stats.total);
      ("availableQuests", Json.int stats.available);
      ("overdueQuests", Json.int stats.overdue);
      ("sourceRumorId", Encode.id questline.source_rumor_id);
    ]
  in
  ( Tool.questline_ref questline,
    questline.title,
    (if is_full then Encode.progress_fields progress else compact ()),
    List.map (Tool.id_ref "rumor") (Option.to_list questline.source_rumor_id) )

let of_repeatable db id ~is_full =
  let repeatable = Repeatable.get db id in
  let compact () =
    [
      ("id", Json.int repeatable.id);
      ("title", Json.text repeatable.title);
      ("objective", Json.text repeatable.objective);
      ("rrule", Json.text repeatable.rrule);
      ("anchorAt", Json.number repeatable.anchor_at);
      ("questlineId", Encode.id repeatable.questline_id);
      ("archivedAt", Encode.number repeatable.archived_at);
      ("deletedAt", Encode.number repeatable.deleted_at);
    ]
  in
  ( Tool.repeatable_ref repeatable,
    repeatable.title,
    (if is_full then Encode.repeatable_fields repeatable else compact ()),
    List.map (Tool.id_ref "questline") (Option.to_list repeatable.questline_id) )

let of_rumor db id ~is_full =
  let rumor = Rumor.get db id in
  let ((quests, questlines) as outputs) = Rumor.outputs db id in
  let compact () =
    [
      ("id", Json.int rumor.id);
      ("title", Json.text rumor.title);
      ("details", Encode.text rumor.details);
      ("state", Json.text (State.rumor_name (Rumor.state rumor)));
      ("markerId", Encode.marker (Rumor.marker rumor));
      ("outputs", Encode.outputs outputs);
    ]
  in
  ( Tool.rumor_ref rumor,
    rumor.title,
    (if is_full then Encode.intake_fields rumor outputs else compact ()),
    List.map (Tool.id_ref "quest") quests @ List.map (Tool.id_ref "questline") questlines )

let run db input =
  let target = Json.get input "target" in
  let kind = Json.to_text (Json.get target "kind") and id = Json.to_int (Json.get target "id") in
  Tool.guard
    ~summary:("Could not inspect " ^ kind ^ " " ^ Num.show id ^ ".")
    ~entities:[ Tool.id_ref kind id ]
    (fun () ->
      let now = Decode.now input in
      let id = Decode.needed_id target "id" in
      let level = Option.value (Decode.text input "detailLevel") ~default:"compact" in
      let is_full = level = "full" in
      let entity, title, detail, related =
        match kind with
        | "quest" -> of_quest db id ~is_full ~now
        | "questline" -> of_questline db id ~is_full ~now
        | "repeatable_quest" -> of_repeatable db id ~is_full
        | "rumor" -> of_rumor db id ~is_full
        | _ -> Fault.other ("Unknown kind: " ^ kind)
      in
      let label = if kind = "repeatable_quest" then "repeatable quest" else kind in
      let deliveries =
        if kind <> "quest" then []
        else
          [
            ( "deliveries",
              Json.list Encode.delivery (Delivery.list db ~all:false ~quest_id:(Some id)) );
          ]
      in
      Tool.success
        ("Loaded " ^ label ^ " `" ^ title ^ "`.")
        ([
           ("item", Json.record [ ("kind", Json.text kind); ("detail", Json.record detail) ]);
           ("related", Json.list Fun.id related);
           ("detailLevel", Json.text level);
         ]
        @ deliveries)
        ~entities:[ entity ])

let tool : Tool.tool =
  {
    name = "inspect_questlog_item";
    description =
      "Inspect one specific questlog item in depth and return its richer structured detail and \
       important related refs.";
    when_to_use =
      "Use this when you already know the target item id and want either compact or full detail \
       for one rumor, quest, questline, or repeatable quest.";
    when_not_to_use = "Do not use this to discover items when the exact target is not known yet.";
    read_only = true;
    clarifies = false;
    targets = [ "quest"; "questline"; "repeatable_quest"; "rumor" ];
    inputs =
      [
        ("target", "The specific item to inspect, identified by its kind and numeric id.");
        ( "detailLevel",
          "Use `compact` by default for low-token summaries, or `full` when you need the entire \
           domain detail payload." );
        ( "now",
          "Optional evaluation timestamp used when inspecting time-sensitive quest or questline \
           detail." );
      ];
    output =
      "Returns one detail payload for the requested item plus compact refs for related downstream \
       or linked items. Compact detail is the default to reduce token load, while full detail \
       preserves the original richer domain shape.";
    schema;
    calendar = false;
    run = Now run;
  }
