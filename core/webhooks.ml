(** The commands [hook] and [watch]. *)

let usage =
  "questlog hook add <url> [--tag name] [--events types] [--min-gap seconds] [--secret-stdin] \
   [--header \"Name: value\"] [--header-stdin] [--json]\n\
   questlog hook list|remove <id>|test <id>|label [name]\n\
   questlog watch [--interval seconds] [--json]\n"

type action = Add | List | Remove | Test | Label | Watch

let action_of = function
  | "add" -> Add
  | "list" -> List
  | "remove" -> Remove
  | "test" -> Test
  | "label" -> Label
  | _ -> Fault.other "Expected hook add, list, remove, test, or label"

let spec action : Args.spec =
  let argument = Args.argument in
  let flags =
    match action with
    | Add ->
        [
          argument "tag" "";
          argument "events" "";
          argument "min-gap" "" ~kind:Integer;
          argument "secret-stdin" "" ~kind:Boolean;
          argument "header" "" ~repeated:true;
          argument "header-stdin" "" ~kind:Boolean;
        ]
    | Watch -> [ argument "interval" "" ~kind:Number ]
    | List | Remove | Test | Label -> []
  in
  let positionals =
    match action with
    | Add -> [ argument "url" "" ~required:true ]
    | Remove | Test -> [ argument "id" "" ~kind:Integer ~required:true ]
    | Label -> [ argument "name" "" ]
    | List | Watch -> []
  in
  { command = "hook"; about = ""; flags = argument "json" "" ~kind:Boolean :: flags; positionals }

(* {1 What may be shown}

   Complaints about input and transport must never repeat a secret or the credentials in a URL. *)

let harmless =
  [
    "unsupported scheme ";
    "URL userinfo ";
    "unknown event ";
    "--interval ";
    "Invalid header ";
    "Reserved header ";
    "Use --secret-stdin";
    "Expected ";
    "Min gap ";
    "Unknown event ";
    "Hook ";
  ]

let complain error =
  let message = Fault.message error in
  Host.err
    ((if List.exists (Text.starts_with message) harmless then message
      else "Invalid webhook command or unavailable target. Run questlog hook --help.")
    ^ "\n");
  2

(* {1 Actions} *)

let without_break text =
  let cut size = Text.sub text 0 (Text.length text - size) in
  if Text.ends_with text "\r\n" then cut 2 else if Text.ends_with text "\n" then cut 1 else text

let add db values =
  let has = Commands.has values and text = Commands.text values in
  let is_on = Commands.is_on values in
  let given name = if has name then Some (text name) else None in
  if is_on "secretStdin" && is_on "headerStdin" then
    Fault.other "Use --secret-stdin and --header-stdin separately";
  let typed = List.map Json.display (Json.items (Commands.value values "header")) in
  let piped =
    if is_on "headerStdin" then
      List.filter (( <> ) "")
        (Text.split (Text.replace_all (Host.read_stdin ()) "\r\n" "\n") "\n")
    else []
  in
  let headers = Hook.parse_headers (typed @ piped) in
  let secret = if is_on "secretStdin" then Some (without_break (Host.read_stdin ())) else None in
  Db.transaction db (fun () ->
      let id, secret =
        Hook.add db ~now:(Clock.now ())
          {
            url = text "url";
            tag = given "tag";
            events = Option.map (fun events -> Text.split events ",") (given "events");
            min_gap =
              (if has "minGap" then Some (Json.to_number (Commands.value values "minGap"))
               else None);
            secret;
          }
      in
      Hook.set_headers db id headers;
      (id, secret))

let print ~json value text =
  Host.out ((if json then Json.print_pretty value else text value) ^ "\n");
  0

let label db path values =
  let name = if Commands.has values "name" then Some (Commands.text values "name") else None in
  let source = if path = Opening.memory then "" else Host.real_path path in
  Json.record [ ("label", Json.text (Hook.label ~source db name)) ]

let round ~json report =
  Host.out
    (if json then Json.print (Tick.to_json report) ^ "\n"
     else
       let { Tick.round; sent; totals } = report in
       Num.show (List.length round.events)
       ^ " events; " ^ Num.show sent ^ " sent, " ^ Num.show totals.queued ^ " queued, "
       ^ Num.show totals.retrying ^ " retrying, " ^ Num.show totals.failed ^ " failed\n");
  Host.flush ()

(** For the actions that change something, on an open database. *)
let change action db path values =
  let json = Commands.is_on values "json" in
  let id () = Json.to_int (Commands.value values "id") in
  let known run =
    if Hook.exists db (id ()) then run (id ())
    else (
      Host.err ("Hook " ^ Commands.text values "id" ^ " not found\n");
      Later.return 3)
  in
  match action with
  | Add ->
      let id, secret = add db values in
      Later.return
        (print ~json
           (Json.record [ ("id", Json.int id); ("secret", Json.text secret) ])
           (fun _ -> "Created hook " ^ Num.show id ^ "\nSecret (shown once): " ^ secret))
  | Remove ->
      known (fun id ->
          Hook.remove db id;
          Later.return (print ~json (Json.record [ ("removed", Json.int id) ]) Readable.show))
  | Test ->
      known (fun id ->
          Later.map
            (fun (delivery, arrived) ->
              print ~json
                (Json.record
                   [ ("id", Json.text delivery); ("delivered", Json.boolean arrived) ])
                Readable.show)
            (Http.test db id))
  | Watch ->
      let interval =
        if Commands.has values "interval" then
          Json.to_number (Commands.value values "interval")
        else 60.
      in
      Later.map (fun () -> 0) (Http.watch db ~interval ~each:(round ~json))
  | List | Label -> Later.return (print ~json (label db path values) Readable.show)

let list db ~json =
  print ~json (Json.list Encode.hook (Hook.list db)) (fun hooks ->
      if List.is_empty (Json.items hooks) then "No hooks" else Readable.show hooks)

(** Runs a command; [opening] is called just before the database at [path] is opened. *)
let run command args ~path ~opening =
  if List.mem "--help" args || List.mem "-h" args then (
    Host.out usage;
    Later.return 0)
  else
    let action, args =
      match args with
      | args when command = "watch" -> (Watch, args)
      | action :: args -> (action_of action, args)
      | [] -> (action_of "", [])
    in
    let values = Args.parse args (spec action) in
    let json = Commands.is_on values "json" in
    let interval = Commands.value values "interval" in
    if action = Watch && Json.is_number interval && Json.to_number interval < 5. then
      Fault.other ("--interval " ^ Json.display interval ^ " is below the minimum of 5 seconds");
    opening ();
    match action with
    | List -> Later.return (Opening.run path ~read_only:true (list ~json))
    | Label when not (Commands.has values "name") ->
        Later.return
          (print ~json
             (Opening.run path ~read_only:true (fun db -> label db path values))
             Readable.show)
    | _ ->
        let db = Opening.connect path ~read_only:false in
        Later.finally (fun () -> change action db path values) (fun () -> Db.close db)

(** Like {!run}; all that goes wrong is told, except why a database cannot be opened. *)
let run command args ~path ~opening =
  Later.guard
    (fun () -> run command args ~path ~opening)
    (function
      | Opening.Refused _ as refused -> Fault.rethrow refused
      | error -> Later.return (complain error))
