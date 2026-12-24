(** Finding quests and rumors by their words. *)

module S = Json_schema

let schema =
  S.object_
    [
      ("fts", S.boolean "Use raw FTS5 syntax. Defaults to false.");
      ("query", S.string "Text to search for in rumor and quest titles and body text.");
      ("limit", S.integer "Maximum number of matches to return.");
      ( "kinds",
        S.array
          (S.enum [ "quest"; "rumor" ] "Optional kinds to restrict the search to.")
          "Optional entity kinds to search." );
      ( "mode",
        S.enum [ "browse"; "identify_one" ]
          "Whether to browse results normally or ask for clarification when several matches are \
           found." );
    ]
    ~required:[ "query" ] ~about:"Search quests and rumors by text." ()

let is_syntax_error message =
  List.exists
    (Text.contains (Text.lowercase message))
    [ "fts5"; "syntax error"; "unterminated string"; "no such column"; "unknown special query" ]

let answer input query (hits : Search.hit list) =
  let kinds = Decode.texts input "kinds" in
  let hits =
    if List.is_empty kinds then hits
    else List.filter (fun hit -> List.mem (Tool.hit_kind hit) kinds) hits
  in
  let total = List.length hits in
  let shown =
    match Decode.number input "limit" with
    | Some limit when limit < float_of_int total -> Slice.take (int_of_float limit) hits
    | _ -> hits
  in
  let items = List.map Tool.hit_item shown in
  let mode = Option.value (Decode.text input "mode") ~default:"browse" in
  if mode = "identify_one" && total > 1 then
    let option (hit : Search.hit) =
      Json.record
        [ ("label", Json.text (Tool.hit_kind hit ^ ": " ^ hit.title)); ("value", Json.int hit.id) ]
    in
    Tool.clarify ~code:"ambiguous_target"
      ("More than one item matches `" ^ query ^ "`. Which one did you mean?")
      [ "query" ]
      ~entities:(List.map Tool.item_ref (Slice.take 5 items))
      ~options:(Json.list option (Slice.take 5 shown))
  else
    let count = List.length items in
    Tool.success
      (match count with
      | 0 -> "No matching questlog items were found."
      | 1 -> "Found 1 match."
      | _ -> "Found " ^ Num.show count ^ " matchs.")
      ([
         ("items", Json.list Fun.id items);
         ("returnedCount", Json.int count);
         ("totalCount", Json.int total);
         ("mode", Json.text mode);
       ]
      @ if List.is_empty kinds then [] else [ ("appliedKinds", Json.get input "kinds") ])
      ~entities:(List.map Tool.item_ref items)
      ~next:
        (match shown with [ hit ] -> [ Tool.inspect_next (Tool.hit_kind hit) hit.id ] | _ -> [])
      ~warnings:
        (if count = 0 then [ ("empty_result", "No items matched the search query.") ] else [])

let run db input =
  let query = Text.trim (Json.to_text (Json.get input "query")) in
  let raw = Decode.flag input "fts" in
  let limit = Decode.time input "limit" ~default:1. in
  if query = "" then Tool.refuse "Search query is required." "Provide a non-empty search query."
  else if limit < 1. then
    Tool.refuse "Search limit must be at least 1."
      "Provide a positive limit when you want to cap returned matches."
  else
    match Search.run db query ~raw ~now:(Clock.now ()) with
    | hits -> answer input query hits
    (* Not [when]: Melange would hand on what it does not cover in a wrapper of its own. *)
    | exception error ->
        if raw && is_syntax_error (Fault.message error) then
          Tool.refuse
            ("Invalid FTS query: " ^ Json.print (Json.text query) ^ ".")
            "Use valid FTS5 syntax or omit fts to search literal text."
        else Fault.rethrow error

let tool : Tool.tool =
  {
    name = "search_questlog";
    description =
      "Search quests and rumors by text when you need to find an existing item before inspecting \
       or changing it.";
    when_to_use = "Use this first when the exact quest, rumor, or id is not already known.";
    when_not_to_use =
      "Do not use this when you already know the exact item id and want its full detail.";
    read_only = true;
    clarifies = true;
    targets = [ "quest"; "rumor" ];
    inputs =
      [
        ("fts", "Use raw FTS5 syntax instead of literal text. Defaults to false.");
        ("query", "Text to search for in rumor and quest titles and body text.");
        ("limit", "Maximum number of matches to return. Leave unset to return all matches.");
        ("kinds", "Optional entity kinds to restrict the search to quests, rumors, or both.");
        ( "mode",
          "Use `browse` to return matches normally, or `identify_one` to ask for clarification \
           when several matches are plausible." );
      ];
    output =
      "Returns compact matching items with ids, titles, snippets, and markers, plus returned and \
       total counts. In identify-one mode, the tool can return structured clarification instead of \
       guessing.";
    schema;
    calendar = false;
    run = Now run;
  }
