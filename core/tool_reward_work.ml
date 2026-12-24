(** What finished work brings. *)

module S = Json_schema

let schema =
  S.object_
    [
      ( "action",
        S.enum
          [ "add"; "claim"; "remove"; "replace_repeatable_template"; "update" ]
          "Action to perform." );
      ( "target",
        S.object_
          [
            ("id", S.integer "Target entity id.");
            ("kind", S.enum [ "quest"; "reward"; "repeatable_quest" ] "Target kind.");
          ]
          ~required:[ "id"; "kind" ] () );
      ( "reward",
        S.object_
          [
            ("kind", S.string "Reward kind.");
            ("name", S.string "Reward name.");
            ("now", S.integer "Optional update timestamp for the update action.");
          ]
          ~required:[ "kind"; "name" ] () );
      ( "rewards",
        S.array
          (S.object_
             [ ("kind", S.string "Reward kind."); ("name", S.string "Reward name.") ]
             ~required:[ "kind"; "name" ] ())
          "Full future reward template set. Required for replace_repeatable_template." );
      ("claimedAt", S.integer "Optional claim timestamp.");
      ("now", S.integer "Optional timestamp for removal or template replacement.");
    ]
    ~required:[ "action"; "target" ] ~about:"Manage quest rewards and repeatable reward templates."
    ~required_for:
      [
        ("add", [ "reward" ]);
        ("update", [ "reward" ]);
        ("replace_repeatable_template", [ "rewards" ]);
      ]
    ()

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete reward-work action `" ^ action ^ "`.")
    (fun () ->
      let target = Json.get input "target" and given = Json.get input "reward" in
      let id = Json.to_int (Json.get target "id") in
      let now = Decode.now input in
      let data = [ ("action", Json.text action); ("target", target) ] in
      let with_reward reward = data @ [ ("reward", Encode.reward reward) ] in
      match action with
      | "add" ->
          let reward = Reward.add db id (Decode.reward given) ~now:(Decode.now given) in
          Tool.success "Added quest reward." (with_reward reward)
            ~entities:[ Tool.id_ref "quest" id; Tool.reward_ref reward ]
      | "update" ->
          let reward = Reward.update db id (Decode.reward given) ~now:(Decode.now given) in
          Tool.success "Updated quest reward." (with_reward reward)
            ~entities:[ Tool.reward_ref reward ]
      | "remove" ->
          let current = Reward.get db id in
          let entities = [ Tool.reward_ref current ] in
          if Option.is_some current.claimed_at then
            Tool.complain "Claimed rewards cannot be removed." ~entities
              ~summary:"Could not remove the claimed reward."
          else (
            Reward.remove db id ~now;
            Tool.success "Removed quest reward." data ~entities)
      | "claim" ->
          let current = Reward.get db id in
          if Option.is_some current.claimed_at then
            Tool.no_op
              ("Reward `" ^ current.name ^ "` is already claimed.")
              (with_reward current)
              ~entities:[ Tool.reward_ref current ]
          else
            let reward =
              Reward.claim db id ~now:(Decode.time input "claimedAt" ~default:(Clock.now ()))
            in
            Tool.success "Claimed quest reward." (with_reward reward)
              ~entities:[ Tool.reward_ref reward ]
      | _ ->
          Reward.set_templates db id (Decode.needed_list Decode.reward input "rewards") ~now;
          Tool.success "Replaced repeatable quest future reward templates." data
            ~entities:[ Tool.id_ref "repeatable_quest" id ]
            ~warnings:
              [
                ( "future_only_effect",
                  "This change only affects future spawned quests, not historical spawned rewards."
                );
              ])

let tool : Tool.tool =
  {
    name = "reward_work";
    description =
      "Manage rewards by adding, updating, removing, or claiming quest rewards, or by replacing \
       future reward templates on repeatable quests.";
    when_to_use =
      "Use this when a completed or recurring piece of work should grant or update reward \
       information.";
    when_not_to_use =
      "Do not use this to finish quests themselves or to model dependencies, classification, or \
       scheduling.";
    read_only = false;
    clarifies = false;
    targets = [ "quest"; "reward"; "repeatable_quest" ];
    inputs =
      [
        ("action", "Which reward action to perform on the selected target.");
        ("target", "The quest, reward, or repeatable quest that the reward action applies to.");
        ("reward", "Reward fields used when adding or updating one concrete quest reward.");
        ("rewards", "The full future reward template set for a repeatable quest.");
        ("claimedAt", "Optional timestamp for claiming a reward.");
        ("now", "Optional timestamp for removing a reward or replacing repeatable reward templates.");
      ];
    output =
      "Returns the updated or claimed reward when one concrete reward changes, or a structured \
       success result for repeatable future template replacement. Already-claimed rewards return a \
       structured no-op for claim and an error for invalid update or remove attempts.";
    schema;
    calendar = false;
    run = Now run;
  }
