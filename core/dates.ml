(** Days and times as people type and read them, in the zone of this process. *)

let invalid text =
  Opening.refuse 2
    ("Invalid --due \"" ^ text
   ^ {js|". Use YYYY-MM-DD, DD.MM.YYYY, today, tomorrow, +Nd (for example +3d), integer epoch milliseconds, or YYYY-MM-DDTHH:mm[:ss[.fraction]][Z|±HH:mm] (no zone means local time).|js})

(** The last millisecond of a day, counted from 1970, on the local calendar. *)
let end_of_day day =
  let year, month, day = Calendar.date day in
  Calendar.of_local ~year ~month ~day ~hour:23 ~minute:59 ~second:59 +. 999.

(** The end of a day that exists here. *)
let whole_day text iso =
  match Moment.day_of_text iso with
  | None -> invalid text
  | Some day ->
      let time = end_of_day day in
      (* Samoa once skipped a day. *)
      if Moment.local_day time None = day then time else invalid text

let has_time text =
  let body = Text.sub text 0 (Text.length text - Moment.zone_size text) in
  Moment.matches "dddd-dd-ddTdd:dd" body
  || Moment.matches "dddd-dd-ddTdd:dd:dd" body
  || Text.length body > 20
     && Moment.matches "dddd-dd-ddTdd:dd:dd." (Text.sub body 0 20)
     && Text.is_digits (Moment.from body 20)

let read text ~now =
  let size = Text.length text in
  let in_days count =
    let time = end_of_day (Moment.local_day now None + count) in
    if Moment.is_time time then time else invalid text
  in
  if Moment.matches "dddd-dd-dd" text then whole_day text text
  else if Moment.matches "dd.dd.dddd" text then
    whole_day text (Text.sub text 6 4 ^ "-" ^ Text.sub text 3 2 ^ "-" ^ Text.sub text 0 2)
  else if text = "today" then in_days 0
  else if text = "tomorrow" then in_days 1
  else if size > 2 && Text.starts_with text "+" && Text.ends_with text "d"
          && Text.is_digits (Text.sub text 1 (size - 2))
  then
    let count = Num.of_text (Text.sub text 1 (size - 2)) in
    if count > 2e8 then invalid text else in_days (int_of_float count)
  else if has_time text then (
    ignore (whole_day (Text.sub text 0 10) (Text.sub text 0 10));
    let time = Clock.parse text in
    if Num.is_finite time then time else invalid text)
  else invalid text

let months = [ "Jan"; "Feb"; "Mar"; "Apr"; "May"; "Jun"; "Jul"; "Aug"; "Sep"; "Oct"; "Nov"; "Dec" ]

(** [3 Jul 14:05]; the year only if it is another one or with [full], the time only if it is not the
    end of the day. *)
let show ?(full = false) time ~now =
  let local = Calendar.to_local time in
  Num.show local.day ^ " "
  ^ List.nth months (local.month - 1)
  ^ (if full || local.year <> (Calendar.to_local now).year then " " ^ Num.show local.year else "")
  ^
  if Calendar.clock_of (time +. Zone.offset time) = Calendar.day_ms -. 1. then ""
  else " " ^ Text.pad_number local.hour ^ ":" ^ Text.pad_number local.minute

(** [03/07/2026, 14:05:09 CEST] *)
let show_exactly time =
  let local = Calendar.to_local time in
  let seconds = int_of_float (Calendar.clock_of (time +. Zone.offset time) /. 1000.) mod 60 in
  Text.pad_number local.day ^ "/" ^ Text.pad_number local.month ^ "/" ^ Num.show local.year ^ ", "
  ^ Num.show local.hour ^ ":" ^ Text.pad_number local.minute ^ ":" ^ Text.pad_number seconds ^ " "
  ^ Zone.label time
