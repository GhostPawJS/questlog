(** The generated agent skill document. *)

(* {1 Parameters of tools} *)

let merge fields more =
  List.fold_left (fun all (name, value) -> Json.assign all name value) fields more

(** What an object takes, whichever branch of it is meant. *)
let properties (schema : Json_schema.t) =
  List.fold_left
    (fun all (branch : Json_schema.t) -> merge all branch.properties)
    schema.properties (Json_schema.branches schema)

let type_name (schema : Json_schema.t) =
  match Json_schema.kinds schema with [] -> "oneOf" | types -> Text.concat "," types

let describe name (property : Json_schema.t) (nested : Json_schema.t) =
  match property.description with
  | Some text when text <> "" -> text
  | _ -> (
      let fields =
        match nested.properties with [] -> properties nested | properties -> properties
      in
      let field (name, _) = name ^ if List.mem name nested.required then " (required)" else "" in
      match (fields, property.items) with
      | _ :: _, _ -> "Object: " ^ Text.concat ", " (List.map field fields)
      | [], Some items ->
          "Array of "
          ^ if List.is_empty (Json_schema.kinds items) then "values" else type_name items
      | [], None -> "Value for " ^ name)

(** One row for each parameter, and for each one within it. *)
let rec rows ?(prefix = "") (schema : Json_schema.t) =
  let required =
    schema.required
    @ Slice.concat_map
        (fun (branch : Json_schema.t) -> branch.required)
        (Json_schema.branches schema)
  in
  let row (name, (property : Json_schema.t)) =
    let nested = Option.value property.items ~default:property in
    let values =
      if List.is_empty (Json_schema.choices property) then ""
      else Text.concat ", " (List.map Json.display (Json_schema.choices property)) ^ ". "
    in
    let description = Text.replace_all (describe name property nested) "|" "\\|" in
    (prefix ^ name ^ " | " ^ type_name property ^ " | "
    ^ (if List.mem name required then "yes" else "no")
    ^ " | " ^ values
    ^ Text.replace_all description "\n" " ")
    :: rows nested
         ~prefix:(prefix ^ name ^ (if Option.is_some property.items then "[]" else "") ^ ".")
  in
  Slice.concat_map row (properties schema)

(* {1 The document} *)

let quoted text = Json.print (Json.text text)

let actions (schema : Json_schema.t) =
  match List.assoc_opt "action" schema.properties with
  | Some { enum = Some (_ :: _ as actions); _ } -> List.map Option.some (Slice.take 3 actions)
  | _ -> [ None ]

let tool_section (tool : Tool.tool) =
  let example action =
    "ghostpaw-questlog call " ^ tool.name ^ " '"
    ^ Json.print (Json_schema.example ?action tool.schema)
    ^ "'"
  in
  [
    "### " ^ tool.name;
    "";
    tool.description;
    "";
    "Use when: " ^ tool.when_to_use;
    "";
    "Not for: " ^ tool.when_not_to_use;
    "";
    (if tool.read_only then "Read-only." else "Writes: " ^ Tool.side_effects tool ^ ".");
    "";
    "| Parameter | Type | Required | Values / description |";
    "| --- | --- | --- | --- |";
  ]
  @ List.map (fun row -> "| " ^ row ^ " |") (rows tool.schema)
  @ [ ""; "```sh" ]
  @ List.map example (actions tool.schema)
  @ [ "```"; "" ]

let views =
  match List.assoc_opt "view" Tool_review_questlog.schema.properties with
  | Some view -> List.map Json.display (Json_schema.choices view)
  | None -> []

let heading = "# " ^ Manual.name ^ "\n\n"

(** What fits on a page; the rest of the document is an appendix. *)
let short () = heading ^ Manual.cheat_sheet (Text.concat ", " views) ^ "\n\n"

let front_matter =
  Text.concat "\n"
    [
      "---";
      "name: " ^ Manual.name;
      "description: " ^ quoted Manual.description;
      "license: " ^ quoted Manual.license;
      "compatibility: " ^ quoted Manual.compatibility;
      "---";
      "";
      "";
    ]

let appendix () =
  Text.concat "\n"
    ([
       "## Appendix: MCP and tool calls";
       "";
       Text.replace_all Manual.about "\n## " "\n### ";
       "";
       "### Calling tools";
       "";
       "MCP: connect to ghostpaw-questlog, then call a tool by name with its JSON arguments.";
       "";
       "CLI: `ghostpaw-questlog call <tool> '<JSON object>'` or `ghostpaw-questlog <tool> \
        --parameter value`.";
       "";
       "Inspect schemas with `ghostpaw-questlog describe <tool>`. Use `--db <path>` to select a \
        database.";
       "";
     ]
    @ Slice.concat_map tool_section Tools.all
    @ [ "### Workflow guides"; "" ]
    @ List.map
        (fun (guide : Guides.t) ->
          "- `ghostpaw-questlog skill " ^ guide.name ^ "`: " ^ guide.description)
        Guides.all
    @ [ ""; "### Principles"; "" ]
    @ List.map (fun (trait : Soul.trait) -> "- " ^ trait.principle) Soul.traits
    @ [
        "";
        "## Without the binary";
        "";
        "Use `npx -y @ghostpaw/questlog ...` in npm-based environments (Node 24+). Harnesses that \
         embed it in code can import `@ghostpaw/questlog` as a library.";
        "";
      ])

(** [SKILL.md], byte for byte. *)
let markdown () = front_matter ^ short () ^ appendix ()
