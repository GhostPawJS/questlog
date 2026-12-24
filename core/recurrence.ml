(** Recurrence rules: the part of RRULE that questlog knows, and the moments it stands for. *)

type frequency = Daily | Weekly | Monthly | Yearly

type t = {
  frequency : frequency;
  interval : float;
  count : float option;
  until : float option;
  days : int list;  (** weekdays of a weekly rule, 0 for Sunday; none means that of the start *)
}

let weekday = function
  | "SU" -> 0
  | "MO" -> 1
  | "TU" -> 2
  | "WE" -> 3
  | "TH" -> 4
  | "FR" -> 5
  | "SA" -> 6
  | token -> Fault.other ("Unsupported RRULE BYDAY token: " ^ token)

let parse text =
  let parts =
    List.rev_map
      (fun part ->
        match Text.split (Text.trim part) "=" with
        | key :: value :: _ -> (key, Some value)
        | key :: _ -> (key, None)
        | [] -> ("", None))
      (Text.split text ";")
  in
  (* The last part of a name counts, even if it has no value. *)
  let part name = Option.join (List.assoc_opt name parts) in
  let frequency =
    match part "FREQ" with
    | Some "DAILY" -> Daily
    | Some "WEEKLY" -> Weekly
    | Some "MONTHLY" -> Monthly
    | Some "YEARLY" -> Yearly
    | other -> Fault.other ("Unsupported RRULE FREQ: " ^ Option.value other ~default:"missing")
  in
  let positive name =
    Option.map
      (fun value ->
        let number = Num.of_text value in
        if Num.is_finite number && number >= 1. then number
        else Fault.other ("RRULE " ^ name ^ " must be a positive integer."))
      (part name)
  in
  let interval = Option.value (positive "INTERVAL") ~default:1. in
  let count = positive "COUNT" in
  let until =
    Option.map
      (fun value ->
        let time = Clock.parse value in
        if Num.is_finite time then time else Fault.other "RRULE UNTIL must be parseable as a date.")
      (part "UNTIL")
  in
  let days =
    match part "BYDAY" with
    | None -> []
    | Some value -> List.sort_uniq Int.compare (List.map weekday (Text.split value ","))
  in
  { frequency; interval; count; until; days }

(* {1 Without a zone} *)

let week_ms = 7. *. Calendar.day_ms

(** The same day and time some months later, in whole milliseconds. Days that a month lacks run over
    into the next one. *)
let add_months time months =
  let time = Num.trunc time in
  let year, month, day = Calendar.date (Calendar.day_of time) in
  let months = Num.trunc (float_of_int (month - 1) +. months) in
  (* No month beyond is a valid date. *)
  if months > 4e6 then Num.nan
  else
    let months = int_of_float months in
    let days =
      Calendar.days_before ~year:(year + (months / 12)) ~month:((months mod 12) + 1) ~day
    in
    let later = (float_of_int days *. Calendar.day_ms) +. Calendar.clock_of time in
    if later <= 8.64e15 then later else Num.nan

(* Each [visit] answers whether to go on. [number] counts the moments, from 1. *)
let is_within rule number = match rule.count with None -> true | Some count -> number <= count

let steps rule ~start ~until visit =
  let next =
    match rule.frequency with
    | Daily -> fun time -> time +. (rule.interval *. Calendar.day_ms)
    | Weekly -> fun time -> time +. (rule.interval *. week_ms)
    | Monthly -> fun time -> add_months time rule.interval
    | Yearly -> fun time -> add_months time (12. *. Num.trunc rule.interval)
  in
  let rec go time number =
    if time <= until && is_within rule number && visit time then go (next time) (number +. 1.)
  in
  go start 1.

let weekdays rule ~start ~until visit =
  let first = Calendar.day_of start in
  let sunday = float_of_int (first - Calendar.weekday first) *. Calendar.day_ms in
  let clock = Calendar.clock_of start in
  let rest = if Num.is_integer rule.interval then rule.interval -. 1. else 0. in
  (* [index] is that of the next week. One function rather than two: only calls of itself are free
     in JavaScript. *)
  let rec go index week number = function
    | day :: days ->
        let time = week +. (float_of_int day *. Calendar.day_ms) in
        if time < start then go index week number days
        else if time <= until && is_within rule number && visit time then
          go index week (number +. 1.) days
    | [] ->
        let week = sunday +. (index *. week_ms) +. clock in
        if week <= until then
          if Float.rem index rule.interval = 0. then go (index +. 1. +. rest) week number rule.days
          else go (index +. 1.) week number []
  in
  go 0. 0. 1. []

let walk rule =
  if rule.frequency = Weekly && not (List.is_empty rule.days) then weekdays rule else steps rule

(* {1 In a zone} *)

(** The instant when clocks in a zone show a time: the earlier one if they do so twice, and as much
    later as the clocks jump if they never do. *)
let of_wall zone wall =
  let ahead days = Zones.offset zone (wall +. (days *. Calendar.day_ms)) in
  let usual = ahead 0. in
  if
    ahead (-2.) = usual
    && ahead (-1.) = usual
    && ahead 1. = usual
    && ahead 2. = usual
    && Zones.offset zone (wall -. usual) = usual
  then wall -. usual
  else
    let candidates =
      List.sort_uniq Float.compare
        (List.map (fun days -> wall -. ahead days) [ -2.; -1.; 0.; 1.; 2. ])
    in
    let shown instant = instant +. Zones.offset zone instant in
    match List.find_opt (fun instant -> shown instant = wall) candidates with
    | Some instant -> instant
    | None ->
        Option.value (List.find_opt (fun instant -> shown instant > wall) candidates) ~default:wall

(** Calls [visit] with the moments of a rule from [start] to [until] in ascending order, for as long
    as it answers [true]. With a zone, they keep their time of day there. *)
let iter rule ~tz ~start ~until visit =
  let until = match rule.until with None -> until | Some last -> Num.min until last in
  if start <= until then
    match tz with
    | None | Some "" -> walk rule ~start ~until visit
    | Some name ->
        let zone =
          match Zones.find name with
          | Some zone -> zone
          | None -> Fault.other ("Invalid time zone specified: " ^ name)
        in
        let wall_of time = time +. Zones.offset zone time in
        let first = wall_of start in
        let last = ref Num.nan in
        walk rule ~start:first
          ~until:(wall_of until +. (2. *. Calendar.day_ms))
          (fun wall ->
            let time = if wall = first then start else of_wall zone wall in
            (* Where a zone skipped a whole day, two of them fall on the same instant. *)
            if time > until then false
            else if time < start || time = !last then true
            else (
              last := time;
              visit time))
