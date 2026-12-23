(** Times in tool input: a number of milliseconds, a date, a day like [tomorrow]. *)

let is_digit text index =
  index < Text.length text
  &&
  let code = Text.code text index in
  code >= 48 && code <= 57

(** [matches "dddd-dd-dd" text]: [d] stands for a digit, everything else for itself. *)
let matches pattern text =
  let rec check index =
    index = Text.length text
    || (if Text.code pattern index = 100 then is_digit text index
        else Text.code pattern index = Text.code text index)
       && check (index + 1)
  in
  Text.length pattern = Text.length text && check 0

let starts pattern text =
  Text.length text >= Text.length pattern && matches pattern (Text.sub text 0 (Text.length pattern))

let from text start = Text.sub text start (Text.length text - start)
let is_time time = Num.is_finite time && Num.max time (-.time) <= 8.64e15

(* {1 Zones} *)

let zone name =
  match Zones.find name with
  | Some zone -> zone
  | None -> Fault.other ("Invalid time zone specified: " ^ name)

(** Days since 1970 on the calendar of a zone, or of this process. *)
let local_day time tz =
  let ahead =
    match tz with
    | None -> Zone.offset time
    | Some name ->
        let zone = zone name in
        if not (is_time time) then Fault.other "Invalid time value";
        Zones.offset zone time
  in
  Calendar.day_of (time +. ahead)

(* {1 Text} *)

(** Milliseconds have three digits; what follows them is dropped. *)
let shorten_fraction text =
  let rec digits_end index = if is_digit text index then digits_end (index + 1) else index in
  match Text.index text "." with
  | Some dot ->
      let stop = digits_end (dot + 1) in
      let rest = from text stop in
      if
        stop > dot + 4
        && (Text.starts_with rest "Z" || matches "+dd:dd" rest || matches "-dd:dd" rest)
      then Text.sub text 0 (dot + 4) ^ rest
      else text
  | None -> text

let zone_size text =
  let size = Text.length text in
  let ending = if size > 6 then from text (size - 6) else "" in
  if Text.ends_with text "Z" then 1
  else if matches "+dd:dd" ending || matches "-dd:dd" ending then 6
  else 0

(** [2026-01-31T09:05:00.000Z], where seconds and their fraction may be missing. *)
let is_instant text =
  let ending = zone_size text in
  let body = Text.sub text 0 (Text.length text - ending) in
  let rec digits text index =
    index = Text.length text || (is_digit text index && digits text (index + 1))
  in
  ending > 0
  && (matches "dddd-dd-ddTdd:dd" body
     || matches "dddd-dd-ddTdd:dd:dd" body
     || (starts "dddd-dd-ddTdd:dd:dd.d" body && digits body 20))

(** The number in [+3d] and [-12h]. *)
let shift text unit =
  let size = Text.length text in
  if size < 3 || not (Text.ends_with text unit) then None
  else
    let count = Text.sub text 0 (size - 1) in
    let signed = Text.starts_with count "+" || Text.starts_with count "-" in
    if signed && Text.is_digits (from count 1) then Some (Num.of_text count) else None

let day_shift = function
  | "today" -> Some 0.
  | "tomorrow" -> Some 1.
  | "yesterday" -> Some (-1.)
  | text -> shift text "d"

(** [2026-01-31], if there is such a day. *)
let day_of_text text =
  let number start size = int_of_float (Num.of_text (Text.sub text start size)) in
  let year = number 0 4 and month = number 5 2 and day = number 8 2 in
  let days = Calendar.days_before ~year ~month ~day in
  if month >= 1 && Calendar.date days = (year, month, day) then Some days else None

(* {1 Reading} *)

(** Milliseconds since 1970. Days begin at midnight UTC; a day that something is due counts as a
    whole. *)
let read value ~field ~now ~tz =
  let fail () =
    Fault.other
      (field
     ^ ": expected epoch milliseconds integer (>= 1e12), ISO datetime with Z/offset, YYYY-MM-DD, \
        DD.MM.YYYY, today, tomorrow, yesterday, +Nd or +Nh")
  in
  let checked time = if Num.is_safe time && is_time time then time else fail () in
  let tz =
    match tz with
    | Some _ -> tz
    | None -> ( match Host.env "TZ" with Some "" -> None | name -> name)
  in
  let today = local_day now tz in
  let is_text = Json.is_text value in
  let text = if is_text then Text.trim (Json.to_text value) else "" in
  let of_day days =
    let midnight = float_of_int days *. Calendar.day_ms in
    if Text.ends_with field ".dueAt" then midnight +. Calendar.day_ms -. 1. else midnight
  in
  let of_text text = match day_of_text text with Some days -> of_day days | None -> fail () in
  let is_number =
    Json.is_number value || Text.is_digits (if Text.starts_with text "-" then from text 1 else text)
  in
  if is_number then
    let time = if is_text then Num.of_text text else Json.to_number value in
    if time < 1e12 then
      Fault.other
        (field
       ^ ": epoch milliseconds (>= 1e12) expected, not seconds; use ISO for historical dates.")
    else checked time
  else
    match (shift text "h", day_shift text) with
    | Some hours, _ -> checked (now +. (hours *. 3_600_000.))
    | _, Some days ->
        let first, _, _ = Calendar.date today in
        let days = float_of_int today +. days in
        if first < 1000 || first > 9999 || not (is_time (days *. Calendar.day_ms)) then fail ()
        else
          let year, _, _ = Calendar.date (int_of_float days) in
          if year < 0 || year > 9999 then fail () else of_day (int_of_float days)
    | None, None ->
        if matches "dddd-dd-dd" text then of_text text
        else if matches "dd.dd.dddd" text then
          of_text (Text.sub text 6 4 ^ "-" ^ Text.sub text 3 2 ^ "-" ^ Text.sub text 0 2)
        else
          let text =
            if not (starts "dddd-dd-dd dd:dd" text) then text
            else
              let text = Text.sub text 0 10 ^ "T" ^ from text 11 in
              if zone_size text > 0 then text else text ^ "Z"
          in
          let text = shorten_fraction text in
          if is_instant text && Option.is_some (day_of_text (Text.sub text 0 10)) then
            match Clock.parse text with time when Num.is_finite time -> time | _ -> fail ()
          else fail ()

(** The input with every calendar time read. Relative ones count from the closest [now]. *)
let normalize input ~now =
  let tz =
    match Json.get input "tz" with
    | tz when Json.is_undefined tz -> None
    | tz when Json.is_text tz -> Some (Json.to_text tz)
    | _ -> Fault.other "tz: expected IANA time zone string"
  in
  Option.iter (fun name -> ignore (zone name)) tz;
  let rec visit value ~path ~now =
    if Json.is_array value then
      Json.list Fun.id
        (List.mapi
           (fun index item -> visit item ~path:(path ^ "[" ^ Num.show index ^ "]") ~now)
           (Json.items value))
    else if Json.is_object value then
      let own = Json.get value "now" in
      let now = if Json.is_number own then Json.to_number own else now in
      let field (name, item) =
        let path = path ^ "." ^ name in
        if Json_schema.is_calendar_time name && not (Json.is_nullish item) then
          (name, Json.number (read item ~field:path ~now ~tz))
        else (name, visit item ~path ~now)
      in
      Json.record (List.map field (Json.fields value))
    else value
  in
  visit input ~path:"input" ~now
