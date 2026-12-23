(** Tool results as text for people. *)

let one_line = Readable.one_line
let lines show list = Text.concat "\n" (List.map show list)
let or_else fallback = function "" -> fallback | text -> text

(** What is there of a field: neither undefined nor null. *)
let given json name =
  let value = Json.get json name in
  if Json.is_nullish value then None else Some value

let text json name = Json.display (Json.get json name)
let tags names = List.map (fun name -> "#" ^ name) names

(* {1 Lists} *)

let quest_line (detail : Detail.t) ~now =
  let due =
    match detail.effective_due_at with
    | None -> []
    | Some at ->
        let late = Option.is_none detail.quest.resolved_at && at < now in
        [ (if late then "!overdue " else "") ^ "due " ^ Dates.show at ~now ]
  in
  let outcome =
    match detail.quest.outcome with Some outcome -> [ "-> " ^ outcome ] | None -> []
  in
  one_line
    (Text.concat " "
       ([ Num.show detail.quest.id; State.quest_name detail.state; detail.quest.title ]
       @ tags detail.tag_names @ due @ outcome))

let other_line item =
  let state =
    match given item "state" with Some state -> Some state | None -> given item "markerId"
  in
  one_line
    (Text.concat " "
       [
         text item "id";
         (match state with Some state -> Json.display state | None -> "-");
         text item "title";
       ])

let item_lines db items ~now =
  let quest_id item =
    if text item "kind" = "quest" then Some (Json.to_int (Json.get item "id")) else None
  in
  let quests = Tbl.create () in
  List.iter
    (fun (detail : Detail.t) -> Tbl.set quests detail.quest.id detail)
    (match List.filter_map quest_id items with [] -> [] | ids -> Detail.many db ids ~now);
  let show item =
    match quest_id item with
    | None -> other_line item
    | Some id -> (
        match Tbl.find quests id with
        | Some detail -> quest_line detail ~now
        | None -> Fault.other ("Quest " ^ Num.show id ^ " was not found."))
  in
  lines show items

let delivery_line ~now delivery =
  let events = List.map (fun event -> text event "id") (Json.items (Json.get delivery "events")) in
  let status =
    match given delivery "httpStatus" with Some status -> Json.display status | None -> "-"
  in
  text delivery "id" ^ " target " ^ text delivery "targetId" ^ " " ^ text delivery "status"
  ^ " attempts " ^ text delivery "attempts" ^ " HTTP " ^ status ^ " next "
  ^ Dates.show ~full:true (Json.to_number (Json.get delivery "nextAttemptAt")) ~now
  ^ " events " ^ Text.concat ", " events

let group_line group =
  Text.concat ", " (List.map Json.display (Json.items (Json.get group "ids")))
  ^ " "
  ^ one_line (text group "title")

(* {1 One item} *)

let table fields =
  let width = List.fold_left (fun width (label, _) -> max width (Text.length label)) 0 fields in
  lines (fun (label, value) -> Text.pad_end label width ^ ": " ^ one_line value) fields

let maybe label show = function Some value -> [ (label, show value) ] | None -> []

let quest_table db id ~now =
  let detail = Detail.get db id ~now in
  let quest = detail.quest in
  let date time = Dates.show ~full:true time ~now in
  let ended = if quest.success = Some true then "finished" else "abandoned" in
  let delivery ((delivery : Delivery.t), _) =
    ( "delivery",
      delivery.id ^ " target " ^ Num.show delivery.target_id ^ " " ^ delivery.status
      ^ " attempts " ^ Num.show delivery.attempts )
  in
  table
    ([
       ("id", Num.show quest.id);
       ("title", quest.title);
       ("objective", quest.objective);
       ("state", State.quest_name detail.state);
       ("tags", or_else "-" (Text.concat " " (tags detail.tag_names)));
       ("due", Option.fold detail.effective_due_at ~none:"-" ~some:date);
       ("created", date quest.created_at);
     ]
    @ maybe "started" date quest.started_at
    @ maybe ended date quest.resolved_at
    @ maybe "outcome" Fun.id quest.outcome
    @ maybe "questline" Num.show quest.questline_id
    @ List.map delivery (Delivery.list db ~all:false ~quest_id:(Some id)))

(** A rumor, a questline or a repeatable quest. *)
let other_table entity detail ~now =
  let date name label =
    match given detail name with
    | Some time -> [ (label, Dates.show ~full:true (Json.to_number time) ~now) ]
    | None -> []
  in
  let field name label = maybe label Json.display (given detail name) in
  table
    (List.concat
       [
         field "id" "id";
         field "title" "title";
         field "objective" "objective";
         field "description" "description";
         field "details" "details";
         maybe "state" Json.display (given entity "state");
         field "rrule" "rrule";
         field "tz" "tz";
         date "anchorAt" "anchor";
         date "dueAt" "due";
         date "createdAt" "created";
         field "questlineId" "questline";
       ])

(* {1 Whole results} *)

let failure result =
  match given result "clarification" with
  | Some clarification ->
      let missing = Json.items (Json.get clarification "missing") in
      text clarification "question" ^ "\nMissing: "
      ^ Text.concat ", " (List.map (fun name -> "--" ^ Json.display name) missing)
      ^ "\n"
  | None -> text result "summary" ^ "\n" ^ text (Json.get result "error") "message" ^ "\n"

let is_ok result = Json.is_true (Json.get result "ok")

let result db result =
  let now = Clock.now () and data = Json.get result "data" in
  let list name = Option.map Json.items (given data name) in
  let summary = text result "summary" in
  if not (is_ok result) then failure result
  else
    match (given data "item", list "deliveries", list "counts", list "groups", list "items") with
    | None, Some deliveries, _, _, _ ->
        or_else "No deliveries" (lines (delivery_line ~now) deliveries) ^ "\n"
    | _, _, Some counts, _, _ ->
        lines (fun count -> text count "count" ^ " " ^ text count "key") counts ^ "\n"
    | _, _, _, Some groups, _ -> or_else summary (lines group_line groups) ^ "\n"
    | _, _, _, _, Some items ->
        (if List.is_empty items then summary else item_lines db items ~now) ^ "\n"
    | Some item, _, _, _, _ ->
        let detail = Json.get item "detail" in
        (match Json.items (Json.get result "entities") with
        | entity :: _ when text item "kind" <> "quest" -> other_table entity detail ~now
        | _ -> quest_table db (Json.to_int (Json.get detail "id")) ~now)
        ^ "\n"
    | None, None, None, None, None ->
        one_line summary
        ^ (match given data "primary" with
          | Some primary -> " (id " ^ text primary "id" ^ ")"
          | None -> "")
        ^ "\n"

(** What is due, a line each. *)
let due result =
  let data = Json.get result "data" in
  if Json.is_nullish data || Json.has data "released" then text result "summary" ^ "\n"
  else
    let now = Clock.now () in
    let line item =
      Text.concat "  "
        [
          text item "key";
          (if Json.is_true (Json.get item "overdue") then "overdue" else "due");
          Dates.show ~full:true (Json.to_number (Json.get item "dueAt")) ~now;
          Text.concat " "
            (one_line (text item "title")
            :: tags (List.map Json.display (Json.items (Json.get item "tags"))));
        ]
      ^ "\n"
    in
    Text.concat "" (List.map line (Json.items (Json.get data "items")))

let repeatable result =
  match given result "error" with
  | Some error -> text error "message" ^ "\n"
  | None ->
      let quest = Json.get (Json.get result "data") "repeatableQuest" in
      let zone = match given quest "tz" with Some zone -> Json.display zone | None -> "none" in
      text result "summary" ^ "\ntz: " ^ zone ^ "\n"

let tick result ~dry_run =
  if not (is_ok result) then text result "summary" ^ "\n"
  else
    let data = Json.get result "data" in
    let claimed =
      match given data "dueClaimed" with
      | Some count -> Json.display count ^ " due items claimed; "
      | None -> ""
    in
    let preview () =
      Json.print_pretty
        (Json.record
           [ ("events", Json.get data "events"); ("batches", Json.get data "batches") ])
      ^ "\n"
    in
    claimed
    ^ Num.show (List.length (Json.items (Json.get data "events")))
    ^ " events found; " ^ text data "sent" ^ " deliveries sent, " ^ text data "queued"
    ^ " queued, " ^ text data "retrying" ^ " retrying, " ^ text data "failed" ^ " failed.\n"
    ^ if dry_run then preview () else ""

(** The answer with each time in readable form next to its number. *)
let rec with_dates value =
  if Json.is_array value then Json.list with_dates (Json.items value)
  else if not (Json.is_object value) then value
  else
    Json.record
      (List.concat_map
         (fun (name, item) ->
           let field = (name, with_dates item) in
           if
             Text.ends_with name "At" && Json.is_number item
             && Moment.is_time (Json.to_number item)
           then [ field; (name ^ "Iso", Json.text (Calendar.iso (Json.to_number item))) ]
           else [ field ])
         (Json.fields value))
