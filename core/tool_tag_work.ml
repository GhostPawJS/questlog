(** Labels for finding, counting and filtering. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("action", S.enum [ "add"; "remove"; "replace" ] "Action to perform.");
      ( "target",
        S.object_
          [
            ("id", S.integer "Target entity id.");
            ("kind", S.enum [ "quest"; "repeatable_quest" ] "Target kind.");
          ]
          ~required:[ "id"; "kind" ] () );
      ("tagNames", S.array (S.string "Tag name.") "Tag names to add, remove, or replace.");
      ("now", S.integer "Optional timestamp for the tag mutation.");
    ]
    ~required:[ "action"; "target"; "tagNames" ]
    ~about:"Mutate tags on quests or repeatable quests." ()

let plain name = Text.lowercase (Text.trim name)

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete tag-work action `" ^ action ^ "`.")
    (fun () ->
      let target = Json.get input "target" in
      let id = Json.to_int (Json.get target "id")
      and kind = Json.to_text (Json.get target "kind") in
      let owner = if kind = "quest" then Tag.Quest else Repeatable in
      let entities = [ Tool.id_ref kind id ] in
      let data () =
        [
          ("action", Json.text action);
          ("target", target);
          ("tagNames", Json.list Json.text (Tag.sorted db owner id));
        ]
      in
      if owner = Repeatable && action <> "replace" then
        Tool.failure ~kind:"protocol" ~code:"unsupported_target"
          "Repeatable quest tags only support replacement."
          "Use the replace action when changing the future auto-tag template set for a repeatable \
           quest."
          ~entities
      else (
        (match owner with Quest -> Check.quest db id | Repeatable -> Check.repeatable db id);
        let names =
          List.filter (( <> ) "")
            (List.map Text.trim (Decode.needed_list (Decode.to_text "tagNames") input "tagNames"))
        in
        let current = List.map plain (Tag.sorted db owner id) in
        let wanted = List.map plain names in
        let is_current name = List.mem name current and is_wanted name = List.mem name wanted in
        let now = Decode.now input in
        let unless is_done message change =
          if is_done then Tool.no_op message (data ()) ~entities
          else (
            change ();
            Tool.success
              (if owner = Quest then "Updated quest tags."
               else "Updated repeatable quest future tags.")
              (data ()) ~entities)
        in
        match action with
        | "add" ->
            unless (List.for_all is_current wanted) "Those tags are already present on the quest."
              (fun () -> Tag.add db id names ~now)
        | "remove" ->
            unless
              (not (List.exists is_current wanted))
              "None of those tags are present on the quest."
              (fun () -> Tag.remove db id names ~now)
        | _ ->
            unless
              (List.for_all is_current wanted && List.for_all is_wanted current)
              (if owner = Quest then "The quest already has exactly that tag set."
               else "The repeatable quest already has exactly that future tag template set.")
              (fun () -> Tag.set db owner id names ~now)))

let tool : Tool.tool =
  {
    name = "tag_work";
    description =
      "Classify work by adding, removing, or replacing tags on quests and by replacing the future \
       tag template set on repeatable quests.";
    when_to_use =
      "Use this when you want classification, reporting, or saved-filter semantics rather than \
       lifecycle or dependency semantics.";
    when_not_to_use = "Do not use tags to model status, time planning, or hard prerequisites.";
    read_only = false;
    clarifies = false;
    targets = [ "quest"; "repeatable_quest" ];
    inputs =
      [
        ("action", "Whether to add, remove, or replace tags on the chosen target.");
        ("target", "The quest or repeatable quest whose tag set should change.");
        ("tagNames", "The tag names to add, remove, or make the full replacement set.");
        ("now", "Optional timestamp for the tag mutation.");
      ];
    output =
      "Returns the normalized final tag set for the target after the selected tag action. Repeated \
       equivalent changes return structured no-op results.";
    schema;
    calendar = false;
    run = Now run;
  }
