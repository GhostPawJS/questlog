(** What is due, for consumers that take each item once. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("within", S.string "Duration: 15m, 2h, 1d, 7d; default 0m.");
      ("tags", S.array (S.string "Tag.") "Require every tag.");
      ("limit", S.integer "Default 100, maximum 1000.");
      ("claim", S.string "Consumer name; records claims.");
      ("release", S.string "Quest id or occurrence:<repeatableId>:<timestamp>.");
    ]
    ~required:[] ()

let run db input =
  match Due.select db (Decode.due input) ~now:(Clock.now ()) with
  | answer ->
      let is_release =
        match Decode.text input "release" with None | Some "" -> false | _ -> true
      in
      Tool.make
        (Success (Encode.due answer))
        (if is_release then "Claim released."
         else Num.show (List.length answer.items) ^ " due items.")
  | exception error when Fault.is_own error -> Tool.refuse (Fault.message error) "Check due inputs."

let tool : Tool.tool =
  {
    name = "due";
    description =
      "Select open due quests and recurring occurrences, optionally claiming them per consumer.";
    when_to_use = "Read due work or claim a batch for an automation consumer.";
    when_not_to_use = "Use inspection tools for full entity details.";
    read_only = false;
    clarifies = false;
    targets = [ "quest"; "repeatable_quest" ];
    inputs =
      [
        ("within", "Duration, default 0m.");
        ("tags", "Require every tag.");
        ("limit", "Default 100; maximum 1000.");
        ("claim", "Independent consumer name.");
        ("release", "Quest id or occurrence:<repeatableId>:<epoch milliseconds>; requires claim.");
      ];
    output =
      "Items with stable keys, dueAt, overdue and tags, plus hasMore. Release removes a claim \
       without selecting items.";
    schema;
    calendar = false;
    run = Now run;
  }
