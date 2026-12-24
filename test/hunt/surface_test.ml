(* The tools, the MCP server and the command line, given anything at all. *)

open Questlog_engine
module Gen = Hunt.Prop.Gen
module Print = Hunt.Prop.Print

let forall = Hunt.Prop.forall

(* {1 Tools} *)

(** Values for a property: usually of its type, sometimes of another. *)
let rec gen_value (schema : Json_schema.t) =
  Gen.(
    let any = Text_test.gen_json in
    let fitting (schema : Json_schema.t) =
      match
        ( Option.to_list schema.const @ Json_schema.choices schema,
          match Json_schema.kinds schema with kind :: _ -> kind | [] -> "" )
      with
      | (_ :: _ as values), _ -> oneof_list values
      | [], ("integer" | "number") ->
          map Json.number
            (oneof_list [ 0.; 1.; 2.; 3.; -1.; 0.5; 20.; 1e6; 1e18; 1e30; -1e30; 1.75e12 ])
      | [], "boolean" -> map Json.boolean bool
      | [], _ when not (List.is_empty schema.properties && Option.is_none schema.one_of) ->
          gen_fields schema (fun _ value -> value)
      | [], ("object" | "array") -> any
      | [], _ -> map Json.text (oneof [ Sample.title; Sample.word; map Unicode.well_formed string ])
    in
    let typed =
      match schema.items with
      | Some items -> map (Json.list Fun.id) (list_size (int_range 0 4) (fitting items))
      | None -> fitting schema
    in
    oneof_weighted [ (9, typed); (1, any) ])

(** An object; what its action requires is rarely missing. *)
and gen_fields (schema : Json_schema.t) change =
  let actions =
    match List.assoc_opt "action" schema.properties with
    | Some { enum = Some (_ :: _ as actions); _ } -> List.map Option.some actions
    | _ -> [ None ]
  in
  let branches action =
    let fits (branch : Json_schema.t) =
      match (action, List.assoc_opt "action" branch.properties) with
      | Some action, Some about -> List.is_empty (Json_schema.validate about action)
      | _ -> true
    in
    match List.filter fits (Json_schema.branches schema) with
    | [] -> [ Json_schema.any ]
    | fitting -> fitting
  in
  let named = Option.fold ~none:"" ~some:Json.to_text in
  Gen.(
    oneof_list actions >>= fun action ->
    oneof_list (branches action) >>= fun branch ->
    let required = schema.required @ Json_schema.needed schema (named action) @ branch.required in
    let field (name, about) =
      let about = Option.value (List.assoc_opt name branch.properties) ~default:about in
      let present, absent = if List.mem name required then (39, 1) else (2, 3) in
      let value =
        match action with
        | Some action when name = "action" ->
            oneof_weighted [ (39, return action); (1, gen_value about) ]
        | _ -> gen_value about
      in
      oneof_weighted
        [
          (present, map (fun value -> Some (name, change name value)) value); (absent, return None);
        ]
    in
    let others =
      List.filter (fun (name, _) -> not (List.mem_assoc name schema.properties)) branch.properties
    in
    map
      (fun fields -> Json.record (List.filter_map Fun.id fields))
      (flatten_list (List.map field (schema.properties @ others))))

(* Moments are counted one by one, so their number stays small here: see the test in model_test. *)
let harmless name value =
  if name = "now" && Json.to_number value > 1e16 then Json.number Sample.start else value

let gen_input (tool : Tool.tool) = gen_fields tool.schema harmless

let gen_request =
  Gen.(oneof_list Tools.all >>= fun tool -> map (fun input -> (tool, input)) (gen_input tool))

let print_request ((tool : Tool.tool), input) = tool.name ^ " " ^ Json.print input

let is_result (json : Json.t) =
  let has name = not (Json.is_undefined (Json.get json name)) in
  let outcome = Json.to_text (Json.get json "outcome") in
  List.mem outcome [ "success"; "no_op"; "needs_clarification"; "error" ]
  && Json.is_true (Json.get json "ok") = (outcome = "success" || outcome = "no_op")
  && has "summary"
  && has
       (match outcome with
       | "error" -> "error"
       | "needs_clarification" -> "clarification"
       | _ -> "data")

let some_work db =
  let line =
    Questline.create db ~now:Sample.start
      {
        new_title = "Shipping";
        new_description = None;
        new_starts_at = None;
        new_due_at = Some (Sample.start +. Sample.day);
        new_source_rumor_id = None;
      }
  in
  let a = Sample.add db ~tags:[ "ship" ] "ship the release"
  and b = Sample.add db "review the notes" in
  ignore (Sample.add db "ship the releases");
  Unlock.add db ~from_quest:a ~to_quest:b ~now:Sample.start;
  Quest.join db a (Some line.id) ~now:Sample.start;
  ignore (Rumor.capture db "the café closes" None ~now:Sample.start);
  ignore (Sample.repeat db ~rrule:"FREQ=WEEKLY" ~anchor_at:Sample.start "water")

(* Waking a hook needs a network. *)
let is_local ((tool : Tool.tool), input) =
  match tool.run with
  | Now _ -> true
  | Later _ -> not (List.mem (Json.to_text (Json.get input "action")) [ "tick"; "test" ])

(** Every tool answers whatever it is given, and one that fails has changed nothing. *)
let%prop "tools answer everything [budget 10s: 4,000 calls, each between two looks at all tables]" =
  forall ~count:400 ~print:(Print.list print_request)
    Gen.(list_size (int_range 1 20) gen_request)
    (fun requests ->
      Sample.with_db (fun db ->
          some_work db;
          List.for_all
            (fun (((tool : Tool.tool), input) as request) ->
              (not (is_local request))
              ||
              let before = Model_test.stored db in
              let result = Session.run_on db tool input in
              let json = Tool.to_json result in
              let is_system =
                match result.body with Failure { kind = "system_error"; _ } -> true | _ -> false
              in
              Hunt.Unit.check
                (print_request request ^ " answers " ^ Json.print json)
                (not is_system);
              let demand what = Hunt.Unit.check (print_request request ^ " answers " ^ Json.print json ^ ": " ^ what) in
              demand "a result" (is_result json);
              demand "the same when indented" (Json.parse (Json.print json) = Json.parse (Json.print_pretty json));
              demand "well-formed text" (Unicode.well_formed (Readable.show json) = Readable.show json);
              demand "nothing changed" ((Tool.is_ok result && not tool.read_only) || Model_test.stored db = before);
              true)
            requests
          && Model_test.is_sound db))

(* {1 MCP} *)

let gen_message =
  Gen.(
    let id = oneof_list Json.[ int 1; text "a"; null; number 1.5; boolean true; undefined ] in
    let name =
      oneof
        [ map (fun (t : Tool.tool) -> Json.text t.name) (oneof_list Tools.all); Text_test.gen_json ]
    in
    let params =
      oneof
        [
          return Json.undefined;
          Text_test.gen_json;
          map2
            (fun name arguments -> Json.record [ ("name", name); ("arguments", arguments) ])
            name
            (oneof [ map snd gen_request; Text_test.gen_json ]);
          map
            (fun version ->
              Json.record
                [
                  ( "_meta",
                    Json.record
                      [
                        ("io.modelcontextprotocol/protocolVersion", version);
                        ("io.modelcontextprotocol/clientCapabilities", Json.record []);
                      ] );
                ])
            (oneof_list Json.[ text Mcp.latest; text "1999-01-01"; int 3 ]);
        ]
    in
    let method_ =
      oneof_list
        Json.
          [
            text "initialize";
            text "ping";
            text "tools/list";
            text "tools/call";
            text "server/discover";
            text "no";
            int 1;
          ]
    in
    oneof_weighted
      [
        ( 9,
          map3
            (fun id method_ params ->
              Json.record
                (List.filter
                   (fun (_, value) -> not (Json.is_undefined value))
                   [
                     ("jsonrpc", Json.text "2.0");
                     ("id", id);
                     ("method", method_);
                     ("params", params);
                   ]))
            id method_ params );
        (1, Text_test.gen_json);
      ])

let%prop "the server answers every request once, under its id [budget 5s: 10,000 messages]" =
  forall ~count:1000
    ~print:Print.(list Json.print)
    Gen.(list_size (return 10) gen_message)
    (fun messages ->
      let server = Mcp.questlog () in
      List.for_all
        (fun message ->
          let named reply = Json.get reply "id" = Json.get message "id" in
          let well_formed reply =
            Json.get reply "jsonrpc" = Json.text "2.0"
            && Json.has reply "id"
            && Json.has reply "result" <> Json.has reply "error"
          in
          match Mcp.handle server message with
          | Silent -> Json.is_object message && not (Json.has message "id")
          | Reply reply ->
              well_formed reply
              && (named reply || Json.to_int (Json.get (Json.get reply "error") "code") = -32600)
          | Call { finish; crash; _ } ->
              let answers =
                [
                  finish (Json.record []) ~is_error:false;
                  finish Json.null ~is_error:true;
                  crash "no";
                ]
              in
              List.for_all (fun reply -> well_formed reply && named reply) answers)
        messages)

(* {1 Arguments} *)

let gen_arguments =
  let some =
    [
      "--json";
      "--quiet";
      "--";
      "-";
      "--limit";
      "3";
      "--limit=x";
      "--at";
      "--db";
      "--due";
      "tomorrow";
      "+3d";
      "--tag";
      "red";
      "-1";
      "1e30";
      "=";
      "--=";
      "--no-";
      "--claim";
      "--within";
      "2h";
      "active";
      "quest:1";
      "1";
      "--action=create";
      "--rrule";
      "FREQ=DAILY";
      "--interval";
      "--dry-run";
      "";
      "Title";
      "2026-02-30";
      "[1,2]";
    ]
  in
  Gen.(list_size (int_range 0 7) (oneof_weighted [ (9, oneof_list some); (1, string) ]))

let is_explained run =
  match run () with
  | _ -> true
  | exception Opening.Refused { message; _ } -> message <> ""
  | exception Fault.Other message -> message <> ""
  | exception Cli.Bad_input message -> message <> ""

let%prop "arguments are understood or explained [budget 3s: 5,000 lines for each command]" =
  forall ~count:5000
    ~print:Print.(list string)
    gen_arguments
    (fun arguments ->
      (* Reading a file is the one thing here that could leave this process. *)
      List.exists (fun argument -> Text.contains argument "@") arguments
      || List.for_all
           (fun (command : Commands.t) ->
             is_explained (fun () -> Args.parse arguments command.spec |> Commands.input command))
           Commands.all
         && List.for_all
              (fun tool ->
                is_explained (fun () ->
                    Cli.parameters tool [] arguments |> Json_schema.validate tool.Tool.schema))
              Tools.all)

let%prop "a value given with = or as the next word is the same" =
  forall
    ~print:Print.(pair string string)
    Gen.(pair (oneof_list [ "due"; "tag"; "objective" ]) (oneof [ Sample.title; string ]))
    (fun (name, value) ->
      let spec = (Option.get (Commands.find "add")).spec in
      let parse arguments =
        match Args.parse arguments spec with parsed -> Ok parsed | exception error -> Error error
      in
      Args.looks_like_flag value
      || (not (List.exists (fun (flag : Args.argument) -> flag.name = name) spec.flags))
      || parse [ "Title"; "--" ^ name; value ] = parse [ "Title"; "--" ^ name ^ "=" ^ value ])
