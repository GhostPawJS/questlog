(** The JSON Schema subset spoken by every tool: construction, validation and examples. *)

type t = {
  types : string list option;  (** like {!enum} and {!one_of}, an empty list allows nothing *)
  description : string option;
  properties : (string * t) list;
  required : string list;
  required_for : (string * string list) list;  (** what else each action of a tool needs *)
  enum : Json.t list option;
  const : Json.t option;
  items : t option;
  one_of : t list option;
  json : Json.t;  (** the schema exactly as published *)
}

let any =
  {
    types = None;
    description = None;
    properties = [];
    required = [];
    required_for = [];
    enum = None;
    const = None;
    items = None;
    one_of = None;
    json = Json.record [];
  }

let typed kind = { any with types = Some [ kind ]; json = Json.record [ ("type", Json.text kind) ] }

let scalar kind description =
  {
    any with
    types = Some [ kind ];
    description = Some description;
    json = Json.record [ ("type", Json.text kind); ("description", Json.text description) ];
  }

let string = scalar "string"
let integer = scalar "integer"
let boolean = scalar "boolean"

let enum values description =
  let values = List.map Json.text values in
  {
    (string description) with
    enum = Some values;
    json =
      Json.record
        [
          ("description", Json.text description);
          ("enum", Json.list Fun.id values);
          ("type", Json.text "string");
        ];
  }

let one_of kinds description fields =
  let branches = List.map typed kinds in
  {
    any with
    one_of = Some branches;
    description = Some description;
    json =
      Json.record
        (fields
        @ [
            ("description", Json.text description);
            ("oneOf", Json.list (fun branch -> branch.json) branches);
          ]);
  }

let nullable_string description = one_of [ "string"; "null" ] description []

let array items description =
  {
    any with
    types = Some [ "array" ];
    description = Some description;
    items = Some items;
    json =
      Json.record
        [
          ("type", Json.text "array"); ("description", Json.text description); ("items", items.json);
        ];
  }

(* {1 Times} *)

let is_calendar_time name = List.mem name [ "dueAt"; "scheduledStartAt"; "scheduledEndAt" ]
let is_time name = name = "now" || Text.ends_with name "At"
let in_milliseconds = " Unit: epoch milliseconds."

(** Times say in which unit they are; calendar times are welcome as text as well. *)
let describe_time (name, schema) =
  let description = Option.value schema.description ~default:"" in
  let schema =
    if is_calendar_time name then
      one_of [ "integer"; "string" ]
        (description
       ^ " Accepts epoch ms (>= 1e12), ISO datetime, YYYY-MM-DD, today, tomorrow, +Nd/+Nh. \
          Calendar days use UTC boundaries (dueAt: end of day); tz selects the local day for \
          relative dates.")
        [ ("type", Json.undefined) ]
    else if is_time name then integer (description ^ in_milliseconds)
    else schema
  in
  (name, schema)

let object_ properties ~required ?about ?(required_for = []) () =
  let properties = List.map describe_time properties in
  {
    any with
    types = Some [ "object" ];
    description = about;
    properties;
    required;
    required_for;
    json =
      Json.record
        ([
           ("type", Json.text "object");
           ( "properties",
             Json.record (List.map (fun (name, schema) -> (name, schema.json)) properties) );
           ("required", Json.list Json.text required);
           ("additionalProperties", Json.boolean false);
         ]
        @ match about with None -> [] | Some about -> [ ("description", Json.text about) ]);
  }

let kinds schema = Option.value schema.types ~default:[]
let kind_name schema = match kinds schema with kind :: _ -> kind | [] -> ""
let choices schema = Option.value schema.enum ~default:[]
let branches schema = Option.value schema.one_of ~default:[]

(** Reads a schema made elsewhere. *)
let rec of_json json =
  let field name = Json.get json name in
  let one name = if Json.is_object (field name) then Some (of_json (field name)) else None in
  let given name = if Json.is_truthy (field name) then Some (Json.items (field name)) else None in
  let kind = field "type" and const = field "const" in
  {
    types =
      (if Json.is_text kind && Json.to_text kind <> "" then Some [ Json.to_text kind ]
       else Option.map (List.map Json.to_text) (given "type"));
    description =
      (match field "description" with
      | description when Json.is_text description -> Some (Json.to_text description)
      | _ -> None);
    properties =
      List.map (fun (name, value) -> (name, of_json value)) (Json.fields (field "properties"));
    required = List.map Json.to_text (Json.items (field "required"));
    required_for = [];
    enum = given "enum";
    const = (if Json.is_undefined const then None else Some const);
    items = one "items";
    one_of = Option.map (List.map of_json) (given "oneOf");
    json;
  }

(* {1 Validation} *)

let matches input = function
  | "object" -> Json.is_object input
  | "array" -> Json.is_array input
  | "integer" -> Json.is_number input && Num.is_integer (Json.to_number input)
  | "number" -> Json.is_number input && Num.is_finite (Json.to_number input)
  | "null" -> Json.is_null input
  | "string" -> Json.is_text input
  | "boolean" -> Json.is_boolean input
  | _ -> false

let action_of input =
  match Json.get input "action" with
  | action when Json.is_text action -> Json.to_text action
  | _ -> ""

let needed schema action = Option.value (List.assoc_opt action schema.required_for) ~default:[]

(** Problems in document order; the empty list means valid. *)
let rec validate ?(path = "$") schema input =
  let expected what =
    path ^ ": expected " ^ what ^ "; received "
    ^ if Json.is_undefined input then "undefined" else Json.print input
  in
  let is_not value = Json.print value <> Json.print input in
  let fails holds = function None -> false | Some choices -> not (List.exists holds choices) in
  if fails (matches input) schema.types then [ expected (Text.concat "," (kinds schema)) ]
  else
    let enum =
      if fails (fun value -> not (is_not value)) schema.enum then
        [ expected ("one of " ^ Json.print (Json.list Fun.id (choices schema))) ]
      else []
    in
    let const =
      match schema.const with
      | Some value when is_not value -> [ expected (Json.print value) ]
      | _ -> []
    in
    let branches =
      (* The branch that comes closest explains best what is missing. *)
      let closer best problems =
        if List.compare_lengths problems best < 0 then problems else best
      in
      match Option.map (List.map (fun branch -> validate ~path branch input)) schema.one_of with
      | None -> []
      | Some [] -> [ path ^ ": must match at least one schema branch" ]
      | Some (first :: rest) -> List.fold_left closer first rest
    in
    let fields =
      if not (Json.is_object input) then []
      else
        let missing name =
          if Json.has input name then None else Some (path ^ "." ^ name ^ ": required")
        in
        let check (name, property) =
          if Json.has input name then
            validate ~path:(path ^ "." ^ name) property (Json.get input name)
          else []
        in
        List.filter_map missing (schema.required @ needed schema (action_of input))
        @ Slice.concat_map check schema.properties
    in
    let items =
      match schema.items with
      | Some items when Json.is_array input ->
          Slice.concat
            (List.mapi
               (fun index value -> validate ~path:(path ^ "[" ^ Num.show index ^ "]") items value)
               (Json.items input))
      | _ -> []
    in
    Slice.concat [ enum; const; branches; fields; items ]

(** Problems with the choices alone, such as an action that does not exist. *)
let rec validate_choices ?(path = "$") schema input =
  let check (name, property) =
    let value = Json.get input name and path = path ^ "." ^ name in
    if Option.is_some property.enum then
      if Json.has input name || List.mem name schema.required then validate ~path property value
      else []
    else if Json.is_object value then validate_choices ~path property value
    else []
  in
  Slice.concat_map check schema.properties

(* {1 Examples} *)

let unique names =
  List.rev
    (List.fold_left (fun seen name -> if List.mem name seen then seen else name :: seen) [] names)

(** The shortest valid input, for the given action if there are several. *)
let rec example ?action ?(name = "") schema =
  match (schema.const, choices schema, branches schema) with
  | Some value, _, _ -> value
  | _, (first :: _ as values), _ -> (
      match action with Some action when List.mem action values -> action | _ -> first)
  | _, _, branches -> (
      let branch = match branches with first :: _ -> Some first | [] -> None in
      let kind = kind_name schema in
      match (kind, branch) with
      | kind, _ when kind = "object" || not (List.is_empty schema.properties) ->
          example_object ?action schema (Option.value branch ~default:any)
      | _, Some branch -> example ?action ~name branch
      | "array", _ -> Json.list (example ~name) [ Option.value schema.items ~default:any ]
      | ("integer" | "number"), _ ->
          Json.number (match name with "anchorAt" -> 1.8e12 | "toQuestId" -> 2. | _ -> 1.)
      | "boolean", _ -> Json.boolean false
      | "null", _ -> Json.null
      | _ ->
          Json.text
            (match name with
            | "rrule" -> "FREQ=WEEKLY"
            | "title" -> "Review release notes"
            | "objective" -> "Check changes against the release"
            | _ -> "release"))

and example_object ?action schema branch =
  let action =
    match action with
    | Some _ -> action
    | None -> (
        match List.assoc_opt "action" schema.properties with
        | Some { enum = Some (first :: _); _ } -> Some first
        | _ -> None)
  in
  let named =
    match action with Some action when Json.is_text action -> Json.to_text action | _ -> ""
  in
  let outcome =
    if
      List.mem_assoc "outcome" schema.properties
      && List.mem named [ "finish"; "abandon"; "abandon_and_spawn_followups" ]
    then [ "outcome" ]
    else []
  in
  let property name =
    match List.assoc_opt name branch.properties with
    | Some property -> property
    | None -> Option.value (List.assoc_opt name schema.properties) ~default:any
  in
  let field name =
    let action = if name = "action" then action else None in
    (name, example ?action ~name (property name))
  in
  Json.record
    (List.map field (unique (schema.required @ needed schema named @ outcome @ branch.required)))
