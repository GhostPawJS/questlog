(** Command-line grammar: typed flags and positionals. *)

type kind = String | Number | Integer | Boolean

type argument = {
  name : string;  (** kebab-case for flags *)
  short : string option;
  kind : kind;
  repeated : bool;  (** a flag that may come again, or a positional that takes all that is left *)
  required : bool;
  description : string;
  enum : string list;
  file : bool;  (** accepts [@path], [@-] and [@@literal] *)
}

type spec = {
  command : string;
  about : string;
  flags : argument list;
  positionals : argument list;
}

let argument ?(kind = String) ?(repeated = false) ?(required = false) ?(enum = []) ?(file = false)
    ?short name description =
  { name; short; kind; repeated; required; description; enum; file }

let usage_error message = Opening.refuse 2 message

(** The property a value is stored under: [min-gap] becomes [minGap]. *)
let key name =
  match Text.split name "-" with
  | first :: rest -> first ^ Text.concat "" (List.map Text.capitalize rest)
  | [] -> name

(** Such a token is never taken as the value of the flag before it. *)
let looks_like_flag token =
  Text.length token > 2
  && Text.starts_with token "--"
  &&
  let code = Text.code token 2 lor 32 in
  code >= 97 && code <= 122

let read_file raw name =
  if not (Text.starts_with raw "@") then raw
  else
    let path = Text.sub raw 1 (Text.length raw - 1) in
    if Text.starts_with path "@" then path
    else if path = "" then
      usage_error ("Empty file path for " ^ name ^ "; use @@ for a literal leading @")
    else
      match if path = "-" then Some (Host.read_stdin ()) else Host.read_file path with
      | Some text -> text
      | None ->
          usage_error
            ("Cannot read value file for " ^ name ^ ": " ^ path
           ^ " (use @@ for a literal leading @)")

let kind_name = function
  | String -> "string"
  | Number -> "number"
  | Integer -> "integer"
  | Boolean -> "boolean"

let convert argument raw =
  let value = if argument.file then read_file raw argument.name else raw in
  let refuse () =
    usage_error ("Expected " ^ kind_name argument.kind ^ " for " ^ argument.name ^ ": " ^ value)
  in
  if not (List.is_empty argument.enum || List.mem value argument.enum) then
    usage_error
      (argument.name ^ " "
      ^ Json.print (Json.text value)
      ^ " must be one of: "
      ^ Text.concat ", " argument.enum);
  match argument.kind with
  | String -> Json.text value
  | Boolean -> (
      match value with
      | "true" -> Json.boolean true
      | "false" -> Json.boolean false
      | _ -> refuse ())
  | Number | Integer ->
      let number = Num.of_text value in
      if
        Text.is_blank value
        || (not (Num.is_finite number))
        || (argument.kind = Integer && not (Num.is_integer number))
      then refuse ()
      else Json.number number

let unknown_flag flag name flags =
  let prefix = Text.sub name 0 (min 3 (Text.length name)) in
  let alike argument = prefix <> "" && Text.starts_with argument.name prefix in
  usage_error
    ("Unknown flag: " ^ flag
    ^
    match List.find_opt alike flags with
    | Some argument -> "; did you mean --" ^ argument.name ^ "?"
    | None -> "")

let split_flag token =
  match Text.index token "=" with
  | Some at -> (Text.sub token 0 at, Some (Text.sub token (at + 1) (Text.length token - at - 1)))
  | None -> (token, None)

let strip prefix text =
  if Text.starts_with text prefix then
    Text.sub text (Text.length prefix) (Text.length text - Text.length prefix)
  else text

let bare_name flag =
  strip "no-" (if Text.starts_with flag "--" then strip "--" flag else strip "-" flag)

(** The values by property, in the order in which they were first given. *)
let parse argv spec =
  let values = ref [] in
  let set argument value = values := Json.assign !values (key argument.name) value in
  let assign argument raw =
    let value = convert argument raw in
    if argument.repeated then
      let prior =
        match List.assoc_opt (key argument.name) !values with
        | Some list -> Json.items list
        | None -> []
      in
      set argument (Json.list Fun.id (prior @ [ value ]))
    else set argument value
  in
  let rec scan positions = function
    | [] -> List.rev positions
    | "--" :: rest -> List.rev_append positions rest
    | token :: rest when token = "-" || not (Text.starts_with token "-") ->
        scan (token :: positions) rest
    | token :: rest -> (
        let flag, inline = split_flag token in
        let negative = Text.starts_with flag "--no-" in
        let name = bare_name flag in
        match
          List.find_opt
            (fun a -> a.name = name || key a.name = name || a.short = Some name)
            spec.flags
        with
        | None -> unknown_flag flag name spec.flags
        | Some argument -> (
            if negative && argument.kind <> Boolean then
              usage_error ("--no-" ^ argument.name ^ " requires a boolean flag");
            match (inline, rest) with
            | Some raw, _ ->
                assign argument raw;
                scan positions rest
            | None, _ when argument.kind = Boolean ->
                assign argument (if negative then "false" else "true");
                scan positions rest
            | None, next :: rest when not (looks_like_flag next) ->
                assign argument next;
                scan positions rest
            | None, _ -> usage_error ("Missing value: --" ^ argument.name)))
  in
  let rec place positions = function
    | _ when List.is_empty positions -> ()
    | [] -> usage_error ("Unexpected positional: " ^ List.hd positions)
    | argument :: _ when argument.repeated -> set argument (Json.list (convert argument) positions)
    | argument :: rest ->
        set argument (convert argument (List.hd positions));
        place (List.tl positions) rest
  in
  place (scan [] argv) spec.positionals;
  List.iter
    (fun argument ->
      if argument.required && not (List.mem_assoc (key argument.name) !values) then
        usage_error ("Missing required argument: " ^ argument.name))
    (spec.flags @ spec.positionals);
  !values

let help spec =
  let describe ~kind a =
    kind
    ^ (if List.is_empty a.enum then "" else " (" ^ Text.concat "|" a.enum ^ ")")
    ^ (if a.required then " required" else "")
    ^ (if a.file then " (@file, @- stdin, @@ literal @)" else "")
    ^ "  " ^ a.description
  in
  let name a = "<" ^ a.name ^ (if a.repeated then "..." else "") ^ ">" in
  let positional a = "  " ^ a.name ^ "  " ^ describe ~kind:(kind_name a.kind) a in
  let flag a =
    "  "
    ^ (match a.short with Some short -> "-" ^ short ^ ", " | None -> "")
    ^ "--" ^ a.name ^ "  "
    ^ describe ~kind:(if a.repeated then "array" else kind_name a.kind) a
  in
  "Usage: " ^ spec.command ^ " "
  ^ Text.concat " " (List.map name spec.positionals)
  ^ " [flags]\n" ^ spec.about ^ "\n\nPositionals:\n"
  ^ Text.concat "\n" (List.map positional spec.positionals)
  ^ "\nFlags:\n"
  ^ Text.concat "\n" (List.map flag spec.flags)
  ^ "\n"
