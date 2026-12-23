(** The [ghostpaw-questlog] command line. Pure control flow: all effects go through {!Host}. *)

let bin = "ghostpaw-questlog"

type outcome = Exit of int | Wait of int Later.t | Serve_mcp of string option
type options = { db : string option; compact : bool; quiet : bool }

exception Bad_input = Commands.Bad_input

let fail ?(code = 2) message =
  Host.err (message ^ "\n");
  code

let print text =
  Host.out text;
  Exit 0

let rec without_first name = function
  | [] -> []
  | first :: rest -> if first = name then rest else first :: without_first name rest

let has_help args = List.mem "--help" args || List.mem "-h" args

(* {1 The database} *)

let path_of options =
  let path = Opening.resolve options.db in
  if path = Opening.memory then path else Host.absolute path

(** Tells which database is used if nothing says so. *)
let notice options =
  let is_chosen =
    options.db <> None
    || match Host.env "GHOSTPAW_QUESTLOG_DB" with Some path -> path <> "" | None -> false
  in
  if not (is_chosen || options.quiet) then Host.err ("using default db " ^ path_of options ^ "\n")

(** Why a command could not do its work. *)
let failure = function
  | Opening.Refused { message; exit } -> fail ~code:exit message
  | error -> fail ~code:1 (Fault.describe error)

(** Opens the database for writing and tells if that created it. *)
let connect options ~read_only =
  let path = path_of options in
  let is_new = (not read_only) && path <> Opening.memory && not (Host.exists path) in
  let db = Opening.connect path ~read_only in
  if is_new then Host.err ("created " ^ path ^ "\n");
  db

(* {1 About the program} *)

let version args =
  let { Host.variant; target } = Host.build in
  if List.mem "--json" args then
    Json.print
      (Json.record
         [
           ("name", Json.text "questlog");
           ("version", Json.text Version.current);
           ("variant", Json.text variant);
           ("target", Json.text target);
         ])
  else if List.mem "--short" args then Version.current
  else
    "questlog " ^ Version.current ^ " ("
    ^ (if variant = "binary" then "binary, " ^ target else variant)
    ^ ")"

let overview options =
  bin ^ " " ^ Version.current ^ "\nLocal task and calendar library\n\nUsage: " ^ bin
  ^ " [--db path] <command>\n\
     Core flow:\n\
    \  add \"<title>\" --due tomorrow --tag work --tag review\n\
    \  list\n\
    \  start <id>\n\
    \  done <id> --outcome text\n\
    \  due\n\
    \  drop <id> [--reason text] (alias: quest abandon)\n\
     More: show, search, quest revise <id> --title text, review\n\
     Advanced:\n\
    \  repeatable, hook, watch, tick\n\
    \  Rumors: shape_work, show rumor:1, list --view rumors.open\n\
    \  Unlocks: organize_work; rewards: reward_work\n\
    \  tools [--json], describe <tool>, call <tool> [JSON|-], <tool> --parameter value, migrate, \
     mcp, skill\n\
     Use <command> --help.\n\
     Output: --json or GHOSTPAW_OUTPUT=json\n\
     Options: --help, --version, --compact, -q, --quiet (or GHOSTPAW_QUIET=1), --db <path>\n\
     Version formats: --version --short, --version --json\n\
     Database: " ^ path_of options
  ^ "\n\
     Use --db <path> or GHOSTPAW_QUESTLOG_DB to override the default ~/.ghostpaw/questlog.db.\n\n\n"

let skill args =
  let one_line text = Text.replace_spaces text in
  match args with
  | args when has_help args ->
      print
        (Text.concat ""
           (List.map
              (fun rest -> "  " ^ bin ^ " skill" ^ rest ^ "\n")
              [ ""; " --list"; " --short"; " <guide>" ])
        |> ( ^ ) "Usage:\n")
  | _ :: _ :: _ -> Exit (fail ("Usage: " ^ bin ^ " skill [--short | --list | <guide> | --help]"))
  | [ "--short" ] -> print (Skill.short ())
  | [ "--list" ] ->
      print
        (Plain.lines
           (fun (guide : Guides.t) -> guide.name ^ "  " ^ one_line guide.description)
           Guides.all
        ^ "\n")
  | [] | [ "" ] -> print (Skill.markdown ())
  | [ name ] -> (
      match Guides.find name with
      | Some guide -> print guide.content
      | None -> Exit (fail ("unknown guide " ^ name ^ "; run " ^ bin ^ " skill --list")))

(* {1 About tools} *)

let normalize name = Text.lowercase (Text.replace_all (Text.replace_all name "-" "") "_" "")

let definition (tool : Tool.tool) =
  Json.record
    [
      ("name", Json.text tool.name);
      ("description", Json.text tool.description);
      ("whenToUse", Json.text tool.when_to_use);
      ("whenNotToUse", Json.text tool.when_not_to_use);
      ("readOnly", Json.boolean tool.read_only);
      ("sideEffects", Json.text (Tool.side_effects tool));
      ("inputSchema", tool.schema.json);
    ]

let list_tools args =
  print
    ((if List.mem "--json" args then Json.print_pretty (Json.list definition Tools.all)
      else
        Plain.lines
          (fun (tool : Tool.tool) -> tool.name ^ "\t" ^ Text.replace_spaces tool.description)
          Tools.all)
    ^ "\n")

let describe (tool : Tool.tool) =
  print
    (tool.name ^ "\nUsage: " ^ bin ^ " " ^ tool.name ^ " --parameter value [--json]\n"
   ^ tool.description ^ "\nUse when: " ^ tool.when_to_use ^ "\nNot for: " ^ tool.when_not_to_use
   ^ "\nRead only: " ^ string_of_bool tool.read_only
   ^ "\n\nParameter | Type | Required | Description\n"
    ^ Text.concat "\n" (Skill.rows tool.schema)
    ^ "\n\n"
    ^ Json.print_pretty tool.schema.json
    ^ "\n")

(* {1 Input given as flags} *)

let rec coerce (schema : Json_schema.t) value =
  match (Json_schema.kinds schema, Json_schema.branches schema) with
  | ("number" | "integer") :: _, _ -> Json.number (Num.of_text value)
  | "boolean" :: _, _ -> (
      match value with
      | "true" -> Json.boolean true
      | "false" -> Json.boolean false
      | _ -> raise (Bad_input ("Expected true or false: " ^ value)))
  | ("object" | "array") :: _, _ -> Json.parse value
  | _, branches ->
      let fits branch =
        match coerce branch value with
        | json when List.is_empty (Json_schema.validate branch json) -> Some json
        | _ | (exception _) -> None
      in
      Option.value (List.find_map fits branches) ~default:(Json.text value)

let rec parameters (tool : Tool.tool) values = function
  | [] -> Json.record values
  | flag :: rest when Text.starts_with flag "--" -> (
      let name, inline = Args.split_flag flag in
      let key = Args.strip "--" name in
      match
        List.find_opt (fun (name, _) -> normalize name = normalize key) tool.schema.properties
      with
      | None -> Args.usage_error ("Unknown parameter: " ^ key)
      | Some (property, schema) ->
          let is_switch =
            Json_schema.kinds schema = [ "boolean" ]
            && match rest with [] -> true | next :: _ -> next = "" || Text.starts_with next "--"
          in
          let raw, rest =
            match (inline, rest) with
            | Some raw, _ -> (raw, rest)
            | None, _ when is_switch -> ("true", rest)
            | None, raw :: rest -> (raw, rest)
            | None, [] -> Args.usage_error ("Missing value: " ^ key)
          in
          let value =
            if Json_schema.kinds schema = [ "array" ] && not (Text.starts_with raw "[") then
              let prior =
                match List.assoc_opt property values with
                | Some list -> Json.items list
                | None -> []
              in
              let item = coerce (Option.value schema.items ~default:Json_schema.any) raw in
              Json.list Fun.id (prior @ [ item ])
            else coerce schema raw
          in
          parameters tool (Json.assign values property value) rest)
  | flag :: _ -> Args.usage_error ("Expected parameter flag: " ^ flag)

let called args =
  match args with
  | _ :: _ :: _ -> Args.usage_error "Expected a single JSON argument"
  | [ "-" ] -> Json.parse (Host.read_stdin ())
  | [ raw ] -> Json.parse raw
  | [] -> Json.parse (if Host.stdin_is_tty () then "{}" else Host.read_stdin ())

(* {1 Running a tool} *)

type how =
  | Plain of Commands.t * Commands.values
  | Call of string list  (** with one JSON argument *)
  | Flags of string list

let exit_code how (tool : Tool.tool) input result =
  let error = Json.get result "error" in
  let is_invalid = Plain.text error "code" = "invalid_input" in
  let is_call = match how with Call _ -> true | Plain _ | Flags _ -> false in
  if Json.has result "outcome" && Plain.text result "outcome" = "needs_clarification" then 3
  else if (not (Json.has result "ok")) || Plain.is_ok result then 0
  else if
    (is_call && is_invalid)
    || Text.starts_with (Plain.text error "message") "Invalid time zone:"
    || (tool.name = "search_questlog" && is_invalid && Json.is_truthy (Json.get input "fts"))
  then 2
  else if Plain.text error "code" = "not_found" then 3
  else 1

(** What a result looks like, and the exit code. *)
let render how options (tool : Tool.tool) input db answer =
  let json value = (if options.compact then Json.print value else Json.print_pretty value) ^ "\n" in
  let result = Tool.to_json answer in
  match how with
  | Plain (command, values) ->
      let result = command.adapt values result in
      ( (if Commands.is_on values "json" then json (Plain.with_dates result)
         else command.show values db result),
        exit_code how tool input result )
  | Call _ | Flags _ -> (json result, exit_code how tool input result)

let finish how (text, code) =
  Host.out text;
  match how with
  | Plain (command, values)
    when command.spec.command = "done" && not (Commands.has values "outcome") ->
      fail "Usage: questlog done <id> --outcome '...'"
  | _ -> code

(** Input that does not fit the schema. *)
let refuse how options (tool : Tool.tool) input problems =
  let action = Json.get input "action" in
  let example =
    Json.print
      (if Json.is_nullish action then Json_schema.example tool.schema
       else Json_schema.example ~action tool.schema)
  in
  let message =
    Text.concat "; " problems
    ^ (if List.mem tool.name [ "shape_work"; "tag_work" ] then
         "; expected nested input shape: " ^ example
       else "")
    ^ "; pass " ^ example
  in
  match how with
  | Call _ ->
      let answer = Tool.to_json (Tool.refuse message message ~recovery:message) in
      Host.out ((if options.compact then Json.print answer else Json.print_pretty answer) ^ "\n");
      fail message
  | Plain _ | Flags _ -> fail ~code:1 message

let input_of how tool =
  match how with
  | Plain (command, values) -> Commands.input command values
  | Call args -> called args
  | Flags args -> parameters tool [] (without_first "--json" args)

let run_tool how options (tool : Tool.tool) =
  match input_of how tool with
  | exception Opening.Refused { message; _ } -> Exit (fail message)
  | exception error ->
      let message = match error with Bad_input text -> text | error -> Fault.message error in
      Exit (fail ~code:1 ("Invalid input: " ^ message))
  | input -> (
      match Json_schema.validate tool.schema input with
      | _ :: _ as problems -> Exit (refuse how options tool input problems)
      | [] -> (
          let render = render how options tool input in
          notice options;
          match Tool.checked tool with
          | Now run -> (
              let answer db = render db (run db input) in
              match
                let path = path_of options in
                if tool.read_only && path <> Opening.memory then
                  Opening.run path ~read_only:true answer
                else Opening.closing (connect options ~read_only:tool.read_only) answer
              with
              | shown -> Exit (finish how shown)
              | exception error -> Exit (failure error))
          | Later run ->
              let work () =
                let db = connect options ~read_only:false in
                Later.finally
                  (fun () -> Later.map (render db) (run db input))
                  (fun () -> Db.close db)
              in
              Wait
                (Later.guard
                   (fun () -> Later.map (finish how) (work ()))
                   (fun error -> Later.return (failure error)))))

(* {1 Commands of their own} *)

let migrate options args =
  if has_help args then (
    if not options.quiet then
      Host.out
        ("Usage: " ^ bin
       ^ " [--db path] migrate\n\
          Create or upgrade the database schema. Schema upgrades are reported on stderr.\n");
    0)
  else if List.exists (fun arg -> arg <> "--json" && arg <> "-j") args then
    fail "migrate accepts no arguments"
  else (
    notice options;
    let db, { Opening.before; after } = Opening.open_write (path_of options) in
    Db.close db;
    if (not (List.is_empty args)) && not options.quiet then
      Host.out
        (Json.print
           (Json.record
              [ ("ok", Json.boolean true); ("before", Json.int before); ("after", Json.int after) ])
        ^ "\n");
    0)

(** [show d_...] tells what became of a delivery. *)
let show_delivery options id args =
  if has_help args then (
    Host.out "questlog show <delivery-id> [--json]\n";
    0)
  else (
    notice options;
    let found =
      Opening.run (path_of options) ~read_only:true (fun db ->
          Option.map
            (fun (((delivery : Delivery.t), _) as found) ->
              let target =
                List.find_opt (fun (hook : Hook.t) -> hook.id = delivery.target_id) (Hook.list db)
              in
              let shown = Encode.delivery found in
              let ids =
                List.map (fun event -> Json.get event "id") (Json.items (Json.get shown "events"))
              in
              Json.record
                (Json.fields shown
                @ [
                    ("target", Encode.nullable Encode.hook target);
                    ("eventIds", Json.list Fun.id ids);
                  ]))
            (List.find_opt
               (fun ((delivery : Delivery.t), _) -> delivery.id = id)
               (Delivery.list db ~all:true ~quest_id:None)))
    in
    match found with
    | None -> fail ~code:3 ("Delivery " ^ id ^ " not found")
    | Some result ->
        Host.out
          ((if List.mem "--json" args then Json.print_pretty result else Readable.show result)
          ^ "\n");
        0)

(* {1 Finding the command} *)

(** The closest name, if it is close at all. *)
let suggest name =
  let known =
    List.map (fun (command : Commands.t) -> command.spec.command) Commands.all
    @ [ "hook"; "watch"; "help"; "tools"; "describe"; "call"; "mcp"; "skill"; "migrate" ]
    @ List.map (fun (tool : Tool.tool) -> tool.name) Tools.all
  in
  let closer (best, distance) candidate =
    let found = Distance.between name candidate in
    if found < distance then (Some candidate, found) else (best, distance)
  in
  fst (List.fold_left closer (None, 3) known)

let find_tool name =
  List.find_opt (fun (tool : Tool.tool) -> normalize tool.name = normalize name) Tools.all

let run_named options command args =
  match find_tool command with
  | None ->
      Exit
        (fail
           ("Unknown command: " ^ command ^ "."
           ^ match suggest command with Some known -> " Did you mean " ^ known ^ "?" | None -> ""))
  | Some tool when has_help args -> describe tool
  | Some tool -> run_tool (Flags args) options tool

let run_plain options (command : Commands.t) args =
  if has_help args then
    let more =
      [
        Args.argument "db" "";
        Args.argument "compact" "" ~kind:Boolean;
        Args.argument "quiet" "" ~short:"q" ~kind:Boolean;
      ]
    in
    let spec = command.spec in
    print (Args.help { spec with command = bin ^ " " ^ spec.command; flags = spec.flags @ more })
  else
    match Args.parse args command.spec with
    | values -> run_tool (Plain (command, values)) options command.tool
    | exception Opening.Refused { message; _ } -> Exit (fail ("Error: " ^ message))

let dispatch options command args =
  let is_help = match args with [ ("--help" | "-h") ] -> true | _ -> false in
  match (command, args) with
  | ("help" | "--help" | "-h"), _ -> print (overview options)
  | (("tools" | "call" | "describe") as command), _ when is_help ->
      print
        ("Usage: " ^ bin ^ " " ^ command
        ^ (if command = "tools" then " [--json]" else " <tool> [--help]")
        ^ "\n")
  | "tools", _ -> list_tools args
  | "skill", _ -> skill args
  | "mcp", _ when has_help args -> print (bin ^ " mcp [--db path]\n")
  | "mcp", _ ->
      notice options;
      Serve_mcp options.db
  | "migrate", _ -> Exit (migrate options args)
  | "quest", action :: _ when not (List.mem action [ ""; "revise"; "--help"; "-h" ]) ->
      Exit
        (fail
           ("Unknown quest action: " ^ action
          ^ ". Available quest actions: revise, abandon. Create with questlog add \"<title>\" \
             --tag x."))
  | "show", id :: _ when Text.starts_with id "d_" -> Exit (show_delivery options id args)
  | ("hook" | "watch"), _ ->
      Wait
        (Later.guard
           (fun () ->
             Webhooks.run command args ~path:(path_of options) ~opening:(fun () -> notice options))
           (fun error -> Later.return (failure error)))
  | ("call" | "describe"), _ -> (
      let name, args = match args with name :: rest -> (name, rest) | [] -> ("", []) in
      match find_tool name with
      | None -> Exit (fail ("Unknown tool: " ^ name))
      | Some tool when command = "describe" || has_help args -> describe tool
      | Some tool -> run_tool (Call (without_first "--json" args)) options tool)
  | _ -> (
      match Commands.find command with
      | Some command -> run_plain options command args
      | None -> run_named options command args)

(** Takes the options that every command has out of the arguments. *)
let rec global options kept = function
  | "--db" :: path :: rest when path <> "" && not (Text.starts_with path "--") ->
      global { options with db = Some path } kept rest
  | "--db" :: _ -> Args.usage_error "--db requires a path"
  | ("--quiet" | "-q") :: rest -> global { options with quiet = true } kept rest
  | "--compact" :: rest -> global { options with compact = true } kept rest
  | token :: rest -> global options (token :: kept) rest
  | [] -> (options, List.rev kept)

let rec with_json = function
  | ([] | "--" :: _) as rest -> "--json" :: rest
  | token :: rest -> token :: with_json rest

let run argv =
  let argv =
    if Host.env "GHOSTPAW_OUTPUT" = Some "json" && not (List.mem "--json" argv) then with_json argv
    else argv
  in
  let options = { db = None; compact = false; quiet = Host.env "GHOSTPAW_QUIET" = Some "1" } in
  match global options [] argv with
  | exception Opening.Refused { message; _ } -> Exit (fail message)
  | options, args -> (
      let is_format arg = arg = "--short" || arg = "--json" in
      match (List.filter (fun arg -> not (is_format arg)) args, args) with
      | ("--version" | "-v") :: _, _ -> print (version args ^ "\n")
      | _, "quest" :: "abandon" :: args -> dispatch options "drop" args
      | _, command :: args -> (
          match dispatch options command args with
          | outcome -> outcome
          | exception error -> Exit (failure error))
      | _, [] -> dispatch options "help" [])
