(** Operating webhooks that are set up already. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("action", S.enum [ "list"; "remove"; "tick"; "deliveries" ] "Operation.");
      ("id", S.integer "Target id.");
      ("dry_run", S.boolean "Preview only.");
      ("claim", S.string "Consumer for due claims.");
      ("within", S.string "Due duration such as 15m or 1d.");
    ]
    ~required:[ "action" ]
    ~required_for:[ ("remove", [ "id" ]) ]
    ()

let remove db input =
  let id = Decode.number input "id" in
  match id with
  | Some number when Num.is_safe number && number >= 1. ->
      let id = Json.to_int (Json.get input "id") in
      if Hook.exists db id then (
        Hook.remove db id;
        Tool.success "Webhook target removed." [])
      else
        Tool.failure ~kind:"domain" ~code:"not_found" "The requested hook was not found."
          ("Hook " ^ Num.show id ^ " not found")
          ~recovery:"List hooks and retry with the correct target id."
  | _ ->
      Tool.refuse "Target id required." "Provide a positive target id."
        ~recovery:{|Pass {"action":"remove","id":1}|}

let run db input =
  let listed summary encode list =
    Later.return (Tool.make (Success (Json.list encode list)) summary)
  in
  match Json_schema.action_of input with
  | "list" -> listed "Webhook targets." Encode.hook (Hook.list db)
  | "deliveries" ->
      listed "Pending and failed deliveries." Encode.delivery
        (Delivery.list db ~all:false ~quest_id:None)
  | "remove" -> Later.return (remove db input)
  | _ ->
      Later.map
        (fun report -> Tool.make (Success (Tick.to_json report)) "Webhook tick completed.")
        (Http.tick db ~dry_run:(Decode.flag input "dry_run") ~consumer:(Decode.text input "claim")
           ~within:(Decode.text input "within"))

let tool : Tool.tool =
  {
    name = "manage_hooks";
    description =
      "List or remove outbound webhook targets, run a tick, or inspect pending and failed \
       deliveries.";
    when_to_use = "Use to operate configured outbound webhooks. Add and test targets with the CLI.";
    when_not_to_use = "Use quest tools to change work itself.";
    read_only = false;
    clarifies = false;
    targets = [ "hook" ];
    inputs =
      [
        ("claim", "Claim due work for this consumer during tick.");
        ("within", "Due selection duration, default 0m.");
        ("action", "Operation to perform.");
        ("id", "Target id for removal.");
        ("dry_run", "Preview a tick without recording or sending.");
      ];
    output =
      "Returns redacted targets, delivery metadata, or a tick summary. Never returns signing \
       secrets.";
    schema;
    calendar = false;
    run = Later run;
  }
