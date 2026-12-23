(** The short commands: their grammar, the tool behind each, and how its answer reads. *)

type values = (string * Json.t) list

type t = {
  spec : Args.spec;
  tool : Tool.tool;
  input : values -> (string * Json.t) list;  (** what the tool gets *)
  adapt : values -> Json.t -> Json.t;  (** changes the answer before it is shown *)
  show : values -> Db.t -> Json.t -> string;
}

let argument = Args.argument
let value values name = Option.value (List.assoc_opt name values) ~default:Json.undefined
let has values name = List.mem_assoc name values
let text values name = Json.display (value values name)
let is_on values name = Json.is_true (value values name)

(** Fields that are passed on if they are given, maybe under another name. *)
let pass values names =
  List.filter_map
    (fun (name, field) -> Option.map (fun value -> (field, value)) (List.assoc_opt name values))
    names

let same names = List.map (fun name -> (name, name)) names

(** Digits, maybe after a minus. *)
let is_number text = Text.is_digits (Args.strip "-" text)

let moment text = if is_number text then Num.of_text text else Clock.parse text

(** When something really happened. *)
let past text =
  let time = moment text in
  if Num.is_safe time && time >= 1e12 then Json.number time
  else
    Args.usage_error
      "Pass an ISO timestamp or integer epoch milliseconds (at least 1e12), not seconds."

(* {1 Arguments that several commands take} *)

let id = argument "id" "" ~kind:Integer ~required:true
let limit = argument "limit" "Maximum displayed items or search matches." ~kind:Integer
let at = argument "at" "Actual event time: ISO or epoch milliseconds."
let json = argument "json" "Print the full tool result as JSON." ~kind:Boolean

let command name about ?(positionals = []) ?(flags = []) ?(adapt = fun _ result -> result)
    ?(show = fun _ db result -> Plain.result db result) tool input =
  {
    spec = { command = name; about; positionals; flags = flags @ [ json ] };
    tool;
    input;
    adapt;
    show;
  }

let due =
  command "due" "Select due work; optionally claim per consumer or release a claim." Tool_due.tool
    ~flags:
      [
        argument "within" "Duration (15m, 2h, 1d, 7d); default 0m.";
        argument "tag" "Require every tag." ~repeated:true;
        limit;
        argument "claim" "Consumer name for idempotent claims.";
        argument "release"
          "Quest id or occurrence:<repeatableId>:<epoch milliseconds>; requires --claim.";
      ]
    ~show:(fun _ _ result -> Plain.due result)
    (fun values ->
      pass values (("within", "within") :: ("tag", "tags") :: same [ "limit"; "claim"; "release" ]))

let repeatable =
  command "repeatable" "Create a repeatable or revise its IANA time zone (--tz none clears)."
    Tool_manage_repeatable.tool
    ~positionals:
      [
        argument "action" "" ~required:true ~enum:[ "create"; "revise" ];
        argument "id" "" ~kind:Integer;
      ]
    ~flags:
      [
        argument "tz" "IANA time zone; none clears.";
        argument "title" "";
        argument "objective" "";
        argument "rrule" "";
        argument "anchor-at" "ISO date or epoch milliseconds.";
      ]
    ~show:(fun _ _ result -> Plain.repeatable result)
    (fun values ->
      let zone = if has values "tz" then Some (text values "tz") else None in
      let zone = if zone = Some "none" then None else zone in
      (try Repeatable.check_zone zone with error -> Args.usage_error (Fault.describe error));
      let tz = if has values "tz" then [ ("tz", Encode.text zone) ] else [] in
      let is_filled name = has values name && text values name <> "" in
      if text values "action" = "revise" then
        if has values "id" && has values "tz" then
          (("action", Json.text "revise") :: pass values [ ("id", "repeatableQuestId") ]) @ tz
        else Args.usage_error "repeatable revise requires <id> and --tz"
      else if not (List.for_all is_filled [ "title"; "objective"; "rrule"; "anchorAt" ]) then
        Args.usage_error "repeatable create requires --title, --objective, --rrule and --anchor-at"
      else
        let anchor = moment (text values "anchorAt") in
        if not (Num.is_finite anchor) then Args.usage_error "Invalid --anchor-at timestamp";
        let quest =
          pass values (same [ "title"; "objective"; "rrule" ])
          @ [ ("anchorAt", Json.number anchor) ]
          @ tz
        in
        [ ("action", Json.text "create"); ("repeatableQuest", Json.record quest) ])

let drop =
  command "drop" "Abandon a quest. Alias: quest abandon." Tool_run_quest.tool ~positionals:[ id ]
    ~flags:[ argument "reason" "Outcome; default: Abandoned via CLI." ]
    (fun values ->
      let reason =
        if has values "reason" then value values "reason" else Json.text "Abandoned via CLI."
      in
      (("action", Json.text "abandon") :: pass values [ ("id", "questId") ])
      @ [ ("outcome", reason) ])

let quest =
  command "quest"
    "Actions: revise <id> --title text; abandon <id> [--reason text] (alias: drop). Create with \
     questlog add \"<title>\" --tag x."
    Tool_plan_quest.tool
    ~positionals:[ argument "action" "" ~required:true ~enum:[ "revise" ]; id ]
    ~flags:[ argument "title" "" ~required:true ]
    (fun values ->
      if Text.is_blank (text values "title") then
        Args.usage_error
          ("Invalid title " ^ Json.print (value values "title") ^ ": must not be empty");
      ("action", Json.text "revise_title") :: pass values [ ("id", "questId"); ("title", "title") ])

let tick =
  command "tick" "Detect events and deliver outbound webhooks once." Tool_manage_hooks.tool
    ~flags:[ argument "dry-run" "" ~kind:Boolean; argument "claim" ""; argument "within" "" ]
    ~show:(fun values _ result -> Plain.tick result ~dry_run:(is_on values "dryRun"))
    (fun values ->
      ("action", Json.text "tick")
      :: ("dry_run", Json.boolean (is_on values "dryRun"))
      :: pass values (same [ "claim"; "within" ]))

let views = Skill.views

let review =
  command "review" "Review an operational view." Tool_review_questlog.tool
    ~positionals:[ argument "view" "" ~required:true ~enum:(views @ [ "duplicates" ]) ]
    (fun values ->
      match text values "view" with
      | "duplicates" -> [ ("view", Json.text "quests.duplicates") ]
      | view -> [ ("view", Json.text view) ])

let add =
  let due values =
    let raw = text values "due" and now = Clock.now () in
    let size = Text.length raw in
    let is_hours =
      size > 2
      && (Text.starts_with raw "+" || Text.starts_with raw "-")
      && Text.ends_with raw "h"
      && Text.is_digits (Text.sub raw 1 (size - 2))
    in
    let read tz = Moment.read (Json.text raw) ~field:"dueAt" ~now ~tz in
    try
      if is_number raw then Json.number (read None)
      else if has values "tz" || is_hours then (
        ignore (read (if has values "tz" then Some (text values "tz") else None));
        Json.text raw)
      else Json.text (Calendar.iso (Dates.read raw ~now))
    with
    | Opening.Refused _ as refused -> Fault.rethrow refused
    | error -> Args.usage_error (Fault.message error)
  in
  let tags values =
    Slice.concat_map
      (fun tag -> List.filter (( <> ) "") (List.map Text.trim (Text.split (Json.display tag) ",")))
      (Json.items (value values "tag"))
  in
  command "add"
    "Create a quest: add \"My title\" or add --title \"My title\". Objective defaults to the \
     title. Example: questlog add \"Review report\" --due tomorrow --tag work --tag review."
    Tool_shape_work.tool
    ~positionals:[ argument "positionalTitle" "" ]
    ~flags:
      [
        argument "tz" "IANA time zone for relative dates.";
        argument "title" "";
        argument "tag" "" ~repeated:true;
        argument "objective" "Quest objective text; defaults to the title." ~file:true;
        argument "due" "Local date, today, tomorrow, +3d, ISO date-time or epoch milliseconds.";
        argument "questline" "" ~kind:Integer;
        argument "created-at" "Historical creation time: ISO or epoch milliseconds.";
      ]
    (fun values ->
      let title =
        match (has values "positionalTitle", has values "title") with
        | true, true ->
            Args.usage_error "give the title once: either as the first argument or with --title"
        | true, false -> value values "positionalTitle"
        | false, true -> value values "title"
        | false, false ->
            Args.usage_error
              "Missing required argument: title. Example: questlog add \"Write the report\" --due \
               tomorrow"
      in
      let objective = if has values "objective" then value values "objective" else title in
      let created =
        if has values "createdAt" then [ ("createdAt", past (text values "createdAt")) ] else []
      in
      let due = if has values "due" then [ ("dueAt", due values) ] else [] in
      let tags = if has values "tag" then [ ("tags", Json.list Json.text (tags values)) ] else [] in
      let quest =
        Slice.concat
          [
            [ ("title", title); ("objective", objective) ];
            tags;
            created;
            pass values [ ("questline", "questlineId") ];
            due;
          ]
      in
      ("action", Json.text "create_quest")
      :: ("quest", Json.record quest)
      :: pass values (same [ "tz" ]))

(** The part of a list that was asked for, or how long it is. *)
let page values result =
  let data = Json.get result "data" in
  let is_list name = Json.is_array (Json.get data name) in
  match List.find_opt is_list [ "items"; "deliveries"; "groups"; "counts" ] with
  | None -> result
  | Some name ->
      let items = Json.items (Json.get data name) in
      let total = List.length items in
      let given name default = if has values name then value values name else Json.int default in
      (* Whatever is beyond the end does not matter, and sums of it would not fit. *)
      let within number = min total (Json.to_int number) in
      if is_on values "count" then Json.record [ ("total", Json.int total) ]
      else
        let offset = given "offset" 0 and limit = given "limit" total in
        let first = within offset and size = within limit in
        let chosen = Slice.take size (List.filteri (fun index _ -> index >= first) items) in
        let data =
          List.fold_left
            (fun fields (name, value) -> Json.assign fields name value)
            (Json.fields data)
            [
              (name, Json.list Fun.id chosen);
              ("total", Json.int total);
              ("offset", offset);
              ("limit", limit);
              ("hasMore", Json.boolean (first + size < total));
            ]
        in
        Json.record (Json.assign (Json.fields result) "data" (Json.record data))

let list =
  command "list" "Review quests and other work. Limit and offset apply to text and JSON."
    Tool_review_questlog.tool
    ~flags:
      [
        argument "view" "" ~enum:("available" :: "rumors.open" :: views);
        argument "count" "Print the filtered total before pagination; JSON: {total}." ~kind:Boolean;
        argument "count-by" "" ~enum:[ "tag"; "prefix" ];
        argument "tag" "Require every tag (repeatable; AND)." ~repeated:true;
        limit;
        argument "offset" "Skip this many items (default 0)." ~kind:Integer;
      ]
    ~adapt:(fun values result -> if Plain.is_ok result then page values result else result)
    ~show:(fun _ db result ->
      if Json.has result "total" then Plain.text result "total" ^ "\n" else Plain.result db result)
    (fun values ->
      let view =
        match if has values "view" then text values "view" else "" with
        | "" | "available" -> "quests.available"
        | "rumors.open" -> "rumors"
        | view -> view
      in
      if is_on values "count" && has values "countBy" then
        Args.usage_error "Use --count or --count-by separately";
      if has values "tag" && not (Text.starts_with view "quests.") then
        Args.usage_error "--tag requires a quest view";
      let filters =
        if has values "tag" then [ ("filters", Json.record [ ("tagNames", value values "tag") ]) ]
        else []
      in
      (("view", Json.text view) :: pass values (same [ "countBy" ])) @ filters)

let done_ =
  command "done" "Finish a quest with its outcome." Tool_run_quest.tool ~positionals:[ id ]
    ~flags:[ at; argument "outcome" "Required outcome. Example: --outcome 'Report sent'." ]
    (fun values ->
      let time = if has values "at" then [ ("resolvedAt", past (text values "at")) ] else [] in
      (("action", Json.text "finish") :: time)
      @ pass values [ ("id", "questId"); ("outcome", "outcome") ])

let search =
  command "search" "Search quests and rumors." Tool_search_questlog.tool
    ~positionals:[ argument "query" "" ~repeated:true ~required:true ]
    ~flags:[ limit; argument "fts" "Use raw FTS5 syntax." ~kind:Boolean ]
    (fun values ->
      let words = List.map Json.display (Json.items (value values "query")) in
      ("query", Json.text (Text.concat " " words)) :: pass values (same [ "fts"; "limit" ]))

let show =
  let kinds = Tool_inspect_questlog_item.tool.targets in
  command "show"
    "Inspect a quest id or kind:id using inspect_questlog_item. Kinds: quest, rumor, questline, \
     repeatable_quest (alias repeatable). Example: show rumor:1."
    Tool_inspect_questlog_item.tool
    ~positionals:[ { id with kind = String } ]
    (fun values ->
      let given = text values "id" in
      let kind, number =
        match Text.split given ":" with
        | [ number ] -> ("quest", Some number)
        | [ kind; number ] -> (kind, Some number)
        | kind :: _ -> (kind, None)
        | [] -> ("quest", None)
      in
      let kind = if kind = "repeatable" then "repeatable_quest" else kind in
      if not (List.mem kind kinds) then
        Args.usage_error
          ("Unknown kind " ^ kind ^ "; valid kinds: " ^ Text.concat ", " kinds
         ^ ", repeatable. Use inspect_questlog_item.");
      match number with
      | None -> Args.usage_error ("Expected integer for id: " ^ given)
      | Some number ->
          let parsed =
            Args.parse [ number ] { command = "show"; about = ""; flags = []; positionals = [ id ] }
          in
          [
            ("target", Json.record [ ("kind", Json.text kind); ("id", value parsed "id") ]);
            ("detailLevel", Json.text "full");
          ])

let start =
  command "start" "Start a quest." Tool_run_quest.tool ~positionals:[ id ]
    ~flags:[ at; argument "force" "Start despite unmet prerequisites." ~kind:Boolean ]
    (fun values ->
      let time = if has values "at" then [ ("startedAt", past (text values "at")) ] else [] in
      (("action", Json.text "start") :: pass values [ ("id", "questId") ])
      @ time
      @ pass values (same [ "force" ]))

let all = [ due; repeatable; drop; quest; tick; review; add; list; done_; search; show; start ]
let find name = List.find_opt (fun command -> command.spec.command = name) all

exception Bad_input of string

let input command values =
  let below name least = has values name && Json.to_number (value values name) < least in
  if below "limit" 1. then
    raise (Bad_input ("Limit " ^ text values "limit" ^ " must be at least 1"));
  if below "offset" 0. then Args.usage_error "Offset must be at least 0";
  Json.record (command.input values)
