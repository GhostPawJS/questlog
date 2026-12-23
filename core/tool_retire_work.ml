(** Hiding what should no longer be seen, without forgetting it. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("action", S.enum [ "hide" ] "The retirement action to perform.");
      ( "target",
        S.object_
          [
            ( "kind",
              S.enum
                [ "quest"; "questline"; "repeatable_quest"; "rumor" ]
                "The kind of item to hide." );
            ("id", S.integer "The numeric id of the item to hide.");
          ]
          ~required:[ "kind"; "id" ] ~about:"The target to hide." () );
      ("deletedAt", S.integer "Optional timestamp to record when the item became hidden.");
    ]
    ~required:[ "action"; "target" ] ~about:"Hide a questlog item without rewriting history." ()

let c_title = Db.col 0 "title"
let c_deleted = Db.col 1 "deleted_at"

let run db input =
  let target = Json.get input "target" in
  let kind = Json.to_text (Json.get target "kind") and id = Json.to_int (Json.get target "id") in
  let subject = kind ^ " " ^ Num.show id in
  Tool.guard
    ~summary:("Could not hide " ^ subject ^ ".")
    (fun () ->
      let table, delete =
        match kind with
        | "rumor" -> ("rumors", Rumor.delete)
        | "quest" -> ("quests", Quest.delete)
        | "questline" -> ("questlines", Questline.delete)
        | _ -> ("repeatable_quests", Repeatable.delete)
      in
      let status =
        Db.one db
          ("SELECT title, deleted_at FROM " ^ table ^ " WHERE id = ?")
          [ Db.of_int id ]
          (fun row -> (Db.text row c_title, Option.is_some (Db.real_opt row c_deleted)))
      in
      let data = [ ("action", Json.text "hide"); ("target", target) ] in
      let entities =
        [
          Json.record
            (Tool.id_fields kind id @ [ ("title", Tool.or_undefined (Option.map fst status)) ]);
        ]
      in
      match status with
      | Some (title, true) ->
          Tool.no_op (kind ^ " `" ^ title ^ "` is already hidden.") data ~entities
      | _ ->
          delete db id ~now:(Decode.time input "deletedAt" ~default:(Clock.now ()));
          Tool.success ("Hid " ^ subject ^ ".") data ~entities)

let tool : Tool.tool =
  {
    name = "retire_work";
    description =
      "Hide an item from normal active operation without rewriting history by soft-deleting a \
       rumor, quest, questline, or repeatable quest.";
    when_to_use =
      "Use this when work should disappear from active reads while preserving historical truth.";
    when_not_to_use =
      "Do not use this when you mean to archive a questline or repeatable quest while keeping it \
       visible as retired structure.";
    read_only = false;
    clarifies = false;
    targets = [ "quest"; "questline"; "repeatable_quest"; "rumor" ];
    inputs =
      [
        ("action", "The retirement action to perform. This tool currently supports hiding an item.");
        ("target", "The rumor, quest, questline, or repeatable quest to hide.");
        ("deletedAt", "Optional timestamp to record when the item became hidden.");
      ];
    output =
      "Returns a structured success result for the hidden target, or a structured no-op when the \
       target is already hidden.";
    schema;
    calendar = false;
    run = Now run;
  }
