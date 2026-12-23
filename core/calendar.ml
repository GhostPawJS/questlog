(** Proleptic Gregorian calendar arithmetic on milliseconds since 1970; only the zone rules come from
    the platform. *)

type t = { year : int; month : int; day : int; hour : int; minute : int }

let day_ms = 86_400_000.
let floor_div a b = if a >= 0 then a / b else ((a + 1) / b) - 1

(* Years start in March, so leap days fall at the end (Hinnant's days-from-civil). *)
let days_before ~year ~month ~day =
  let year = if month <= 2 then year - 1 else year in
  let era = floor_div year 400 in
  let of_era = year - (era * 400) in
  let of_year = (((153 * if month > 2 then month - 3 else month + 9) + 2) / 5) + day - 1 in
  (era * 146097) + (of_era * 365) + (of_era / 4) - (of_era / 100) + of_year - 719468

(** The year, month and day of a number of days since 1970. *)
let date days =
  let shifted = days + 719468 in
  let era = floor_div shifted 146097 in
  let of_era = shifted - (era * 146097) in
  let year = (of_era - (of_era / 1460) + (of_era / 36524) - (of_era / 146096)) / 365 in
  let of_year = of_era - ((365 * year) + (year / 4) - (year / 100)) in
  let month = ((5 * of_year) + 2) / 153 in
  ( year + (era * 400) + (if month >= 10 then 1 else 0),
    (if month < 10 then month + 3 else month - 9),
    of_year - (((153 * month) + 2) / 5) + 1 )

(** Whole days since 1970. *)
let day_of time = int_of_float (floor (time /. day_ms))

(** Milliseconds since midnight. *)
let clock_of time = time -. (floor (time /. day_ms) *. day_ms)

(** 0 for Sunday; 1970 began on a Thursday. *)
let weekday days = days + 4 - (floor_div (days + 4) 7 * 7)

(** Milliseconds since the epoch; [day], [hour] and [minute] may overflow their usual range. *)
let of_utc ~year ~month ~day ~hour ~minute ~second =
  (float_of_int (days_before ~year ~month ~day) *. day_ms)
  +. (float_of_int ((((hour * 60) + minute) * 60) + second) *. 1000.)

(** Local wall time to an instant: the first of two repeated times, the later side of a gap. *)
let of_local ~year ~month ~day ~hour ~minute ~second =
  let wall = of_utc ~year ~month ~day ~hour ~minute ~second in
  let before = Zone.offset (wall -. day_ms) and after = Zone.offset (wall +. day_ms) in
  if Zone.offset (wall -. before) <> before && Zone.offset (wall -. after) = after then
    wall -. after
  else wall -. before

let to_local time =
  let wall = time +. Zone.offset time in
  let year, month, day = date (day_of wall) in
  let minutes = int_of_float (clock_of wall /. 60_000.) in
  { year; month; day; hour = minutes / 60; minute = minutes mod 60 }

(** [2026-01-31T09:05:00.000Z], as [toISOString] prints it. *)
let iso time =
  if not (Num.is_finite time && Num.max time (-.time) <= 8.64e15) then
    Fault.other "Invalid time value";
  let time = Num.trunc time in
  let year, month, day = date (day_of time) in
  let clock = int_of_float (clock_of time) in
  let digits width number =
    let text = string_of_int number in
    Text.sub "000000" 0 (max 0 (width - Text.length text)) ^ text
  in
  (if year < 0 then "-" ^ digits 6 (-year)
   else if year > 9999 then "+" ^ digits 6 year
   else digits 4 year)
  ^ "-" ^ digits 2 month ^ "-" ^ digits 2 day ^ "T"
  ^ digits 2 (clock / 3_600_000)
  ^ ":"
  ^ digits 2 (clock / 60_000 mod 60)
  ^ ":"
  ^ digits 2 (clock / 1000 mod 60)
  ^ "." ^ digits 3 (clock mod 1000) ^ "Z"
