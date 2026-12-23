(** The JSON Schema subset spoken by every tool: construction, validation and examples. *)

type t = {
  types : string list;
  description : string option;
  properties : (string * t) list;
  required : string list;
  required_for : (string * string list) list;  (** what else each action of a tool needs *)
  enum : Json.t list;
  const : Json.t option;
  items : t option;
  one_of : t list;
  json : Json.t;  (** the schema exactly as published *)
}

let any =
  {
    types = [];
    description = None;
    properties = [];
    required = [];
    required_for = [];
    enum = [];
    const = None;
    items = None;
    one_of = [];
    json = Json.record [];
  }

let typed kind = { any with types = [ kind ]; json = Json.record [ ("type", Json.text kind) ] }

let scalar kind description =
  {
    any with
    types = [ kind ];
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
    enum = values;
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
    one_of = branches;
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
    types = [ "array" ];
    description = Some description;
    items = Some items;
    json =
      Json.record
        [
          ("type", Json.text "array");
          ("description", Json.text description);
          ("items", items.json);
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
    types = [ "object" ];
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

(** Reads a schema made elsewhere. *)
let rec of_json json =
  let field name = Json.get json name in
  let one name = if Json.is_object (field name) then Some (of_json (field name)) else None in
  let kind = field "type" and const = field "const" in
  {
    types =
      (if Json.is_text kind then [ Json.to_text kind ] else List.map Json.to_text (Json.items kind));
    description =
      (match field "description" with
      | description when Json.is_text description -> Some (Json.to_text description)
      | _ -> None);
    properties =
      List.map (fun (name, value) -> (name, of_json value)) (Json.fields (field "properties"));
    required = List.map Json.to_text (Json.items (field "required"));
    required_for = [];
    enum = Json.items (field "enum");
    const = (if Json.is_undefined const then None else Some const);
    items = one "items";
    one_of = List.map of_json (Json.items (field "oneOf"));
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

let action_of input = match Json.get input "action" with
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
  if not (List.is_empty schema.types || List.exists (matches input) schema.types) then
    [ expected (Text.concat "," schema.types) ]
  else
    let enum =
      if List.is_empty schema.enum || not (List.for_all is_not schema.enum) then []
      else [ expected ("one of " ^ Json.print (Json.list Fun.id schema.enum)) ]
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
      match List.map (fun branch -> validate ~path branch input) schema.one_of with
      | [] -> []
      | first :: rest -> List.fold_left closer first rest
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
        @ List.concat_map check schema.properties
    in
    let items =
      match schema.items with
      | Some items when Json.is_array input ->
          List.concat
            (List.mapi
               (fun index value -> validate ~path:(path ^ "[" ^ Num.show index ^ "]") items value)
               (Json.items input))
      | _ -> []
    in
    List.concat [ enum; const; branches; fields; items ]

(* {1 Examples} *)

let unique names =
  List.rev (List.fold_left (fun seen name -> if List.mem name seen then seen else name :: seen) [] names)

(** The shortest valid input, for the given action if there are several. *)
let rec example ?action ?(name = "") schema =
  match (schema.const, schema.enum, schema.one_of) with
  | Some value, _, _ -> value
  | _, (first :: _ as values), _ -> (
      match action with Some action when List.mem action values -> action | _ -> first)
  | _, _, branches -> (
      let branch = match branches with first :: _ -> Some first | [] -> None in
      let kind = match schema.types with kind :: _ -> kind | [] -> "" in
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
        | Some { enum = first :: _; _ } -> Some first
        | _ -> None)
  in
  let named = match action with Some action when Json.is_text action -> Json.to_text action | _ -> "" in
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
    (List.map field
       (unique (schema.required @ needed schema named @ outcome @ branch.required)))
