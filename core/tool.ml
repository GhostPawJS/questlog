(** What tools answer: a summary for people, references and hints for models, data for programs. *)

type failure = { kind : string; code : string; message : string; recovery : string option }

type body =
  | Success of Json.t
  | No_op of Json.t  (** all was as asked for already *)
  | Clarify of { code : string; missing : string list; options : Json.t option }
  | Failure of failure

type t = {
  summary : string;
  entities : Json.t list;
  body : body;
  next : Json.t list;
  warnings : (string * string) list;
}

let make body ?(entities = []) ?(next = []) ?(warnings = []) summary =
  { summary; entities; body; next; warnings }

let success ?entities ?next ?warnings summary data =
  make (Success (Json.record data)) ?entities ?next ?warnings summary

let no_op ?entities ?warnings summary data =
  make (No_op (Json.record data)) ?entities ?warnings summary

let clarify ?entities ?options ?(code = "missing_required_choice") question missing =
  make (Clarify { code; missing; options }) ?entities question

let failure ?entities ?next ?recovery ~kind ~code summary message =
  make (Failure { kind; code; message; recovery }) ?entities ?next summary

(** A complaint about the input. *)
let refuse ?entities ?recovery summary message =
  failure ?entities ?recovery ~kind:"protocol" ~code:"invalid_input" summary message

let is_ok t = match t.body with Success _ | No_op _ -> true | Clarify _ | Failure _ -> false

let outcome t =
  match t.body with
  | Success _ -> "success"
  | No_op _ -> "no_op"
  | Clarify _ -> "needs_clarification"
  | Failure _ -> "error"

let to_json t =
  let body =
    match t.body with
    | Success data | No_op data -> ("data", data)
    | Clarify { code; missing; options } ->
        ( "clarification",
          Json.record
            [
              ("code", Json.text code);
              ("question", Json.text t.summary);
              ("missing", Json.list Json.text missing);
              ("options", Option.value options ~default:Json.undefined);
            ] )
    | Failure { kind; code; message; recovery } ->
        ( "error",
          Json.record
            ([ ("kind", Json.text kind); ("code", Json.text code); ("message", Json.text message) ]
            @ Encode.optional "recovery" Json.text recovery) )
  in
  let warning (code, message) =
    Json.record [ ("code", Json.text code); ("message", Json.text message) ]
  in
  let unless_empty name encode = function [] -> [] | list -> [ (name, Json.list encode list) ] in
  Json.record
    ([
       ("ok", Json.boolean (is_ok t));
       ("outcome", Json.text (outcome t));
       ("summary", Json.text t.summary);
       ("entities", Json.list Fun.id t.entities);
       body;
     ]
    @ unless_empty "next" Fun.id t.next
    @ unless_empty "warnings" warning t.warnings)

(* {1 References} *)

let id_fields kind id = [ ("kind", Json.text kind); ("id", Json.int id) ]
let id_ref kind id = Json.record (id_fields kind id)
let titled kind id title = id_fields kind id @ [ ("title", Json.text title) ]

let quest_fields (detail : Detail.t) =
  titled "quest" detail.quest.id detail.quest.title
  @ [
      ("markerId", Encode.marker detail.marker); ("state", Json.text (State.quest_name detail.state));
    ]

let quest_ref detail = Json.record (quest_fields detail)

let life archived_at =
  ("state", Json.text (if Option.is_none archived_at then "active" else "archived"))

let questline_fields (questline : Questline.t) =
  titled "questline" questline.id questline.title @ [ life questline.archived_at ]

let questline_ref questline = Json.record (questline_fields questline)

let repeatable_ref (repeatable : Repeatable.t) =
  Json.record
    (titled "repeatable_quest" repeatable.id repeatable.title @ [ life repeatable.archived_at ])

let rumor_fields (rumor : Rumor.t) =
  titled "rumor" rumor.id rumor.title
  @ [
      ("markerId", Encode.marker (Rumor.marker rumor));
      ("state", Json.text (State.rumor_name (Rumor.state rumor)));
    ]

let rumor_ref rumor = Json.record (rumor_fields rumor)

let reward_ref (reward : Reward.t) =
  Json.record
    (titled "reward" reward.id reward.name
    @ [ ("state", Json.text (if Option.is_none reward.claimed_at then "unclaimed" else "claimed")) ]
    )

(* {1 Items of lists} *)

(** How a quest ended, if it did. *)
let resolution (quest : Quest.t) =
  Encode.optional "outcome" Json.text quest.outcome
  @ Encode.optional "resolvedAt" Json.number quest.resolved_at

let or_undefined = function Some text -> Json.text text | None -> Json.undefined

let quest_item (detail : Detail.t) =
  Json.record
    (resolution detail.quest @ quest_fields detail
    @ [
        ("subtitle", Json.text detail.quest.objective);
        ("dueAt", Encode.number detail.effective_due_at);
        ("available", Json.boolean detail.available);
      ])

let questline_item ((questline : Questline.t), (stats : Questline.stats)) =
  Json.record
    (questline_fields questline
    @ [
        ("subtitle", or_undefined questline.description);
        ("dueAt", Encode.number questline.due_at);
        ("available", Json.boolean (stats.available > 0));
      ])

let anchor_item ((repeatable : Repeatable.t), at) =
  Json.record
    (titled "repeatable_quest" repeatable.id repeatable.title
    @ [
        ("markerId", Json.text (Marker.id Repeatable));
        life repeatable.archived_at;
        ("dueAt", Json.number at);
        ("subtitle", Json.text repeatable.objective);
      ])

let rumor_item (rumor : Rumor.t) =
  Json.record (rumor_fields rumor @ [ ("subtitle", or_undefined rumor.details) ])

let hit_kind (hit : Search.hit) = match hit.kind with Quest -> "quest" | Rumor -> "rumor"

let hit_item (hit : Search.hit) =
  Json.record
    (titled (hit_kind hit) hit.id hit.title
    @ [ ("markerId", Encode.marker hit.marker); ("snippet", Json.text hit.snippet) ])

(** The reference in an item. *)
let item_ref item =
  Json.record
    (List.map
       (fun name -> (name, Json.get item name))
       [ "kind"; "id"; "title"; "markerId"; "state" ])

(* {1 Hints} *)

let hint kind message tool suggested =
  Json.record
    [
      ("kind", Json.text kind);
      ("message", Json.text message);
      ("tool", Json.text tool);
      ("suggestedInput", suggested);
    ]

let inspect_next ?message kind id =
  hint "inspect_item"
    (Option.value message ~default:("Inspect " ^ kind ^ " " ^ Num.show id ^ " for full detail."))
    "inspect_questlog_item"
    (Json.record [ ("target", id_ref kind id) ])

let review_next view =
  hint "review_view"
    ("Review the `" ^ view ^ "` operational view next.")
    "review_questlog"
    (Json.record [ ("view", Json.text view) ])

let use_next tool message suggested = hint "use_tool" message tool (Json.record suggested)

(* {1 Failures} *)

let search_next =
  Json.record
    [
      ("kind", Json.text "use_tool");
      ("message", Json.text "Search for the correct item first if the id may be wrong.");
      ("tool", Json.text "search_questlog");
    ]

let mistakes =
  [
    ": expected";
    "epoch milliseconds (>= 1e12) expected";
    "Invalid time zone";
    "must not be empty";
    "must not be negative";
    "must be greater than zero";
    "must be parseable";
    "must be a positive integer";
    "must be an integer in epoch milliseconds";
    "Unsupported RRULE";
  ]

let bad_moments =
  [
    "cannot change after";
    "cannot be started";
    "cannot be resolved again";
    "already been claimed";
    "can only be claimed";
    "cannot be updated";
    "cannot be removed";
  ]

(** Explains a complaint of the domain; [summary] replaces the usual headline. *)
let complain ?entities ?summary message =
  let message = match Text.trim message with "" -> "Unexpected system error." | text -> text in
  let has = List.exists (Text.contains message) in
  let failure ?next ~recovery ~kind ~code usual =
    failure ?entities ?next ~recovery ~kind ~code (Option.value summary ~default:usual) message
  in
  if Text.ends_with message "was not found." then
    failure ~kind:"domain" ~code:"not_found" "The requested item was not found."
      ~next:[ search_next ]
      ~recovery:"Use search when the exact id is unknown, then retry with the correct target."
  else if has mistakes then
    failure ~kind:"protocol" ~code:"invalid_input" "The tool input was invalid."
      ~recovery:"Fix the invalid field values and retry."
  else if has bad_moments then
    failure ~kind:"domain" ~code:"invalid_state" "The request is not valid in the current state."
      ~recovery:
        "Inspect the target item and choose a lifecycle step that matches its current state."
  else if List.mem message [ "A quest cannot unlock itself."; "Unlock would create a cycle." ] then
    failure ~kind:"domain" ~code:"constraint_violation"
      "The requested dependency change violates unlock rules."
      ~recovery:"Remove the invalid dependency or choose a different prerequisite structure."
  else
    failure ~kind:"system" ~code:"system_error" "The tool failed unexpectedly."
      ~recovery:"Inspect the target and retry with a narrower action if the problem persists."

(** Runs a tool; whatever goes wrong becomes its answer. *)
let guard ?entities ~summary run =
  try run ()
  with error when Fault.is_own error -> complain ?entities ~summary (Fault.message error)

(* {1 Definitions} *)

(** Only webhooks take their time; everything else answers at once. *)
type run = Now of (Db.t -> Json.t -> t) | Later of (Db.t -> Json.t -> t Later.t)

type tool = {
  name : string;
  description : string;
  when_to_use : string;
  when_not_to_use : string;
  read_only : bool;
  clarifies : bool;
  targets : string list;
  inputs : (string * string) list;  (** what the fields mean, at more length than in the schema *)
  output : string;
  schema : Json_schema.t;
  calendar : bool;  (** whether times may be given as text *)
  run : run;
}

let side_effects tool = if tool.read_only then "none" else "writes_state"

(** What each field of a new quest takes, as the schema alone reads poorly. *)
let quest_shape (schema : Json_schema.t) =
  match List.assoc_opt "quest" schema.properties with
  | None -> ""
  | Some quest ->
      let field (name, (property : Json_schema.t)) =
        let expected =
          if Option.is_some property.one_of then
            "epoch ms >= 1e12 | ISO datetime | YYYY-MM-DD | today | tomorrow | +Nd/+Nh (optional)"
          else
            Text.concat "," (Json_schema.kinds property)
            ^ if List.mem name quest.required then "" else " (optional)"
        in
        (name, Json.text expected)
      in
      "; field types: "
      ^ Json.print
          (Json.record
             [
               ("action", Json.text "create_quest");
               ("tz", Json.text "IANA zone (optional)");
               ("quest", Json.record (List.map field quest.properties));
             ])

let refuse_input tool input problems =
  let action = Json.get input "action" in
  let example =
    Json.print
      (if Json.is_nullish action then Json_schema.example tool.schema
       else Json_schema.example ~action tool.schema)
  in
  let message =
    Text.concat "; " problems
    ^ (if tool.name = "shape_work" && Json_schema.action_of input = "create_quest" then
         quest_shape tool.schema
       else "")
    ^
    if List.mem tool.name [ "shape_work"; "tag_work" ] then
      "; expected nested input shape: " ^ example
    else ""
  in
  refuse message message ~recovery:(message ^ "; pass " ^ example)

(** The input ready for the tool, or what is wrong with it. *)
let check tool input =
  match Json_schema.validate tool.schema input with
  | [] when tool.calendar -> (
      match Moment.normalize input ~now:(Clock.now ()) with
      | input -> Ok input
      | exception error when Fault.is_own error ->
          Error (refuse_input tool input [ Fault.message error ]))
  | [] -> Ok input
  | problems -> Error (refuse_input tool input problems)

(** A tool that checks its input before it runs. *)
let checked tool =
  let run return run db input =
    match check tool input with Ok input -> run db input | Error answer -> return answer
  in
  match tool.run with
  | Now now -> Now (run Fun.id now)
  | Later later -> Later (run Later.return later)
