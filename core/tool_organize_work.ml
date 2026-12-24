(** Questlines, and which quest waits for which. *)

module S = Json_schema

let schema =
  S.object_
    [
      ( "action",
        S.enum
          [
            "add_unlock";
            "archive_questline";
            "remove_unlock";
            "replace_unlocks";
            "set_questline_fields";
          ]
          "Action to perform." );
      ("questlineId", S.integer "Questline to update or archive.");
      ("title", S.string "Optional new questline title.");
      ("description", S.string "Optional new questline description.");
      ("startsAt", S.integer "Optional questline start timestamp.");
      ("dueAt", S.integer "Optional questline due timestamp.");
      ("archivedAt", S.integer "Optional archive timestamp.");
      ("toQuestId", S.integer "Quest whose blockers should change.");
      ("fromQuestId", S.integer "Prerequisite quest id.");
      ("fromQuestIds", S.array (S.integer "Quest id.") "Full prerequisite quest id set.");
      ("now", S.integer "Optional timestamp.");
      ( "tz",
        S.string "IANA time zone for relative calendar days; defaults to TZ or process local zone."
      );
    ]
    ~required:[ "action" ] ~about:"Organize questline fields and unlock dependencies."
    ~required_for:
      [
        ("add_unlock", [ "fromQuestId"; "toQuestId" ]);
        ("remove_unlock", [ "fromQuestId"; "toQuestId" ]);
        ("replace_unlocks", [ "fromQuestIds"; "toQuestId" ]);
        ("archive_questline", [ "questlineId" ]);
        ("set_questline_fields", [ "questlineId" ]);
      ]
    ()

let of_questline make action (((questline : Questline.t), _) as progress) before after =
  make
    (before ^ "`" ^ questline.title ^ "`" ^ after)
    [ ("action", Json.text action); ("questline", Encode.progress progress) ]
    ~entities:[ Tool.questline_ref questline ]

let of_quest make action (detail : Detail.t) others before after =
  make
    (before ^ "`" ^ detail.quest.title ^ "`" ^ after)
    [ ("action", Json.text action); ("quest", Encode.detail detail) ]
    ~entities:(Tool.quest_ref detail :: List.map (Tool.id_ref "quest") others)

let success summary data ~entities = Tool.success summary data ~entities
let no_op summary data ~entities = Tool.no_op summary data ~entities

let revise db input ~action ~now id =
  let (((current : Questline.t), _) as progress) = Questline.detail db id ~now in
  let revision = Decode.questline_revision input in
  let same change current = match change with None -> true | Some value -> value = current in
  if
    same revision.title current.title
    && same revision.description current.description
    && same revision.starts_at current.starts_at
    && same revision.due_at current.due_at
    && same revision.archived_at current.archived_at
  then of_questline no_op action progress "Questline " " already has those fields."
  else (
    ignore (Questline.update db id revision ~now:(Decode.time input "now" ~default:now));
    of_questline success action (Questline.detail db id ~now) "Updated questline " ".")

let archive db input ~action ~now id =
  let (((current : Questline.t), _) as progress) = Questline.detail db id ~now in
  if Option.is_some current.archived_at then
    of_questline no_op action progress "Questline " " is already archived."
  else (
    ignore (Questline.archive db id ~at:(Decode.time input "archivedAt" ~default:now) ~now);
    of_questline success action (Questline.detail db id ~now) "Archived questline " ".")

let run db input =
  let action = Json_schema.action_of input in
  Tool.guard
    ~summary:("Could not complete organize-work action `" ^ action ^ "`.")
    (fun () ->
      let now = Clock.now () in
      let at = Decode.time input "now" ~default:now in
      let questline () = Decode.needed_id input "questlineId" in
      let from_quest () = Decode.needed_id input "fromQuestId" in
      let to_quest = Option.value (Decode.id input "toQuestId") ~default:0 in
      let quest () = Detail.get db to_quest ~now in
      match action with
      | "set_questline_fields" -> revise db input ~action ~now (questline ())
      | "archive_questline" -> archive db input ~action ~now (questline ())
      | "add_unlock" ->
          let from_quest = from_quest () and current = quest () in
          if List.mem from_quest current.unlocked_by then
            of_quest no_op action current [] "Quest " " is already blocked by that prerequisite."
          else (
            Unlock.add db ~from_quest ~to_quest ~now:at;
            of_quest success action (quest ()) [ from_quest ]
              "Added an unlock prerequisite to quest " ".")
      | "remove_unlock" ->
          let from_quest = from_quest () and current = quest () in
          if not (List.mem from_quest current.unlocked_by) then
            of_quest no_op action current [] "Quest " " is not blocked by that prerequisite."
          else (
            Unlock.remove db ~from_quest ~to_quest ~now:at;
            of_quest success action (quest ()) [ from_quest ]
              "Removed an unlock prerequisite from quest " ".")
      | _ ->
          let current = quest () in
          let wanted =
            Decode.(whole_list (to_id "id") "fromQuestIds" (Json.get input "fromQuestIds"))
          in
          let next = List.sort_uniq Int.compare wanted in
          if List.sort Int.compare current.unlocked_by = next then
            of_quest no_op action current [] "Quest " " already has that blocker set."
          else (
            Unlock.replace db ~to_quest wanted ~now:at;
            of_quest success action (quest ()) next "Replaced the blocker set for quest " "."))

let tool : Tool.tool =
  {
    name = "organize_work";
    description =
      "Organize grouping and dependency structure by updating questlines or changing hard unlock \
       prerequisites between concrete quests.";
    when_to_use =
      "Use this when work structure or gating logic should change without changing quest execution \
       state.";
    when_not_to_use =
      "Do not use this for quest execution, planning-only edits, intake capture, or tag-like \
       classification.";
    read_only = false;
    clarifies = false;
    targets = [ "quest"; "questline" ];
    inputs =
      [
        ("action", "Which structural organization action to perform.");
        ("questlineId", "The questline to update or archive.");
        ("title", "Optional new questline title for field updates.");
        ("description", "Optional new questline description for field updates.");
        ("startsAt", "Optional questline start timestamp for field updates.");
        ("dueAt", "Optional questline due timestamp for field updates.");
        ("archivedAt", "Optional archive timestamp for archiving a questline.");
        ("toQuestId", "The quest whose incoming blocker set should change.");
        ("fromQuestId", "The prerequisite quest for add-unlock or remove-unlock actions.");
        ("fromQuestIds", "The full prerequisite quest id set for the replace-unlocks action.");
        ("now", "Optional timestamp for unlock changes.");
        ("tz", "IANA time zone for relative calendar days.");
      ];
    output =
      "Returns the updated questline detail or target quest detail after grouping or dependency \
       changes. Repeated equivalent changes return structured no-op results.";
    schema;
    calendar = true;
    run = Now run;
  }
