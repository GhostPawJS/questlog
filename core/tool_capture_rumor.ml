(** Taking in what may become work. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("title", S.string "Short rumor title describing the incoming signal or possible work.");
      ("details", S.string "Optional supporting context that explains why the rumor might matter.");
      ("now", S.integer "Optional creation timestamp for the rumor.");
    ]
    ~required:[ "title" ] ~about:"Capture uncertain incoming work as a rumor." ()

let run db input =
  Tool.guard ~summary:"Could not capture the rumor." (fun () ->
      let rumor =
        Rumor.capture db
          (Decode.needed_text input "title")
          (Decode.text input "details") ~now:(Decode.now input)
      in
      Tool.success
        ("Captured rumor `" ^ rumor.title ^ "`.")
        [ ("rumor", Encode.rumor rumor) ]
        ~entities:[ Tool.rumor_ref rumor ]
        ~next:
          [
            Tool.inspect_next "rumor" rumor.id;
            Tool.use_next "shape_work"
              "Settle, dismiss, or reopen this rumor later when its next action is clear."
              [ ("action", Json.text "settle_rumor"); ("rumorId", Json.int rumor.id) ];
          ])

let tool : Tool.tool =
  {
    name = "capture_rumor";
    description =
      "Capture uncertain incoming work as a rumor so it can be triaged later without prematurely \
       turning it into committed execution.";
    when_to_use =
      "Use this when something matters enough to record but is not yet ready to become a quest or \
       questline.";
    when_not_to_use =
      "Do not use this for already-committed work that should be created directly as a quest or \
       questline.";
    read_only = false;
    clarifies = false;
    targets = [ "rumor" ];
    inputs =
      [
        ("title", "Short rumor title describing the incoming signal or possible work.");
        ("details", "Optional supporting context that explains why the rumor might matter.");
        ("now", "Optional creation timestamp for the rumor.");
      ];
    output =
      "Returns the captured rumor, its ref, and follow-up hints for inspecting or later shaping \
       the rumor into real work.";
    schema;
    calendar = false;
    run = Now run;
  }
