(* Dates, zones and rules, against definitions that count days one by one. *)

open Questlog_engine
open Hunt.Prop

let day = Sample.day
let hour = Sample.hour

(* {1 Days} *)

let is_leap year = year mod 4 = 0 && (year mod 100 <> 0 || year mod 400 = 0)

let days_in_month year = function
  | 2 -> if is_leap year then 29 else 28
  | 4 | 6 | 9 | 11 -> 30
  | _ -> 31

let next (year, month, day) =
  if day < days_in_month year month then (year, month, day + 1)
  else if month < 12 then (year, month + 1, 1)
  else (year + 1, 1, 1)

let%test "a day after a date is the next date, for 1,000 years" =
  let rec go days date =
    days = 365_000
    || Calendar.date days = date
       && Calendar.days_before
            ~year:
              (let y, _, _ = date in
               y)
            ~month:
              (let _, m, _ = date in
               m)
            ~day:
              (let _, _, d = date in
               d)
          = days
       && Calendar.weekday days = (((days + 4) mod 7) + 7) mod 7
       && go (days + 1) (next date)
  in
  go 0 (1970, 1, 1)

let instant = Gen.(map float_of_int (int_range (-4_000_000_000_000) 8_000_000_000_000))

let%prop "an instant written down is read again" =
  forall ~count:2000 ~print:Print.float instant (fun time -> Clock.parse (Calendar.iso time) = time)

let%prop "the calendar undoes itself" =
  forall ~count:2000 ~print:Print.float
    Gen.(
      map
        (fun minutes -> float_of_int minutes *. 60_000.)
        (int_range (-2_000_000_000) 2_000_000_000))
    (fun time ->
      let { Calendar.year; month; day; hour; minute } = Calendar.to_local time in
      let again = Calendar.of_local ~year ~month ~day ~hour ~minute ~second:0 in
      (* A repeated hour is taken for its first pass. *)
      again = time || (again < time && Calendar.to_local again = Calendar.to_local time))

(* {1 Zones} *)

let gen_zone = Gen.oneof_list Sample.zones
let zone name = Option.get (Zones.find name)

let%prop
    "a time of day is found where the clocks show it, the first time they do [budget 2s: 5,000 \
     days, minute by minute]" =
  forall ~count:5000
    ~print:Print.(pair string float)
    Gen.(
      pair gen_zone
        (map (fun minutes -> 1.4e12 +. (float_of_int minutes *. 60_000.)) (int_range 0 20_000_000)))
    (fun (name, wall) ->
      let zone = zone name in
      let shown time = time +. Zones.offset zone time in
      let found = Recurrence.of_wall zone wall in
      if shown found = wall then
        (* No earlier instant within a day shows the same. *)
        not
          (List.exists
             (fun back -> shown (found -. (float_of_int back *. 900_000.)) = wall)
             (List.init 96 succ))
      else
        (* Skipped by the clocks: just before and after, they show less and more. *)
        shown found > wall && shown (found -. (shown found -. wall) -. 1.) < wall)

let%test "a zone has one name in any case, and offsets are zones" =
  let same a b =
    List.for_all
      (fun t -> Zones.offset (zone a) t = Zones.offset (zone b) t)
      [ 0.; 1.7e12; 1.72e12 ]
  in
  same "europe/BERLIN" "Europe/Berlin"
  && same "US/Pacific" "America/Los_Angeles"
  && Zones.offset (zone "+05:30") 0. = 5.5 *. hour
  && List.for_all
       (fun name -> Zones.find name = None)
       [ "GMT+5"; "Mars/Base"; ""; " UTC"; "+24"; "+5" ]

(* {1 Rules} *)

type rule = {
  frequency : string;
  every : int;
  count : int option;
  until : int option;
  days : int list;
}

let names = [| "SU"; "MO"; "TU"; "WE"; "TH"; "FR"; "SA" |]

let text { frequency; every; count; until; days } =
  String.concat ";"
    ([ "FREQ=" ^ frequency; Printf.sprintf "INTERVAL=%d" every ]
    @ Option.fold count ~none:[] ~some:(fun count -> [ Printf.sprintf "COUNT=%d" count ])
    @ Option.fold until ~none:[] ~some:(fun days ->
        [ "UNTIL=" ^ Calendar.iso (Sample.start +. (float_of_int days *. day)) ])
    @ if days = [] then [] else [ "BYDAY=" ^ String.concat "," (List.map (Array.get names) days) ])

let gen_rule =
  Gen.(
    map3
      (fun (frequency, every) (count, until) days ->
        { frequency; every; count; until; days = (if frequency = "WEEKLY" then days else []) })
      (pair (oneof_list [ "DAILY"; "WEEKLY"; "MONTHLY"; "YEARLY" ]) (int_range 1 4))
      (pair (option (int_range 1 12)) (option (int_range 0 200)))
      (list_size (int_range 0 4) (int_range 0 6)))

let moments rule ~tz ~start ~until =
  let found = ref [] in
  Recurrence.iter
    (Recurrence.parse (text rule))
    ~tz ~start ~until
    (fun time ->
      found := time :: !found;
      true);
  List.rev !found

(** Looks at every day from the start on and asks whether the rule means it. Months whose days run
    over are left out: the start is not later than the 28th. *)
let day_by_day rule ~start ~until =
  let first = Calendar.day_of start in
  let y0, m0, d0 = Calendar.date first in
  let sunday = first - Calendar.weekday first in
  let is_meant days =
    let y, m, d = Calendar.date days in
    match rule.frequency with
    | "DAILY" -> (days - first) mod rule.every = 0
    | "WEEKLY" when rule.days = [] -> (days - first) mod (7 * rule.every) = 0
    | "WEEKLY" ->
        (days - sunday) / 7 mod rule.every = 0 && List.mem (Calendar.weekday days) rule.days
    | "MONTHLY" -> d = d0 && (((y - y0) * 12) + m - m0) mod rule.every = 0
    | _ -> d = d0 && m = m0 && (y - y0) mod rule.every = 0
  in
  let last =
    match rule.until with
    | None -> until
    | Some days -> Float.min until (Sample.start +. (float_of_int days *. day))
  in
  let rec go days left =
    let time = start +. (float_of_int (days - first) *. day) in
    if time > last || left = Some 0 then []
    else if is_meant days then time :: go (days + 1) (Option.map pred left)
    else go (days + 1) left
  in
  go first rule.count

let gen_start = Gen.(map2 (fun day minute -> (day, minute)) (int_range 0 27) (int_range 0 1439))

let start_of (at, minute) =
  Sample.start +. ((float_of_int at -. 27.) *. day) +. (float_of_int minute *. 60_000.)

let print_case = Print.(pair text (pair int int))

let%prop "rules mean the days they say [budget 2s: 3,000 rules over 1,500 days]" =
  agree ~count:3000 ~print:print_case
    ~show:Print.(list float)
    Gen.(pair gen_rule gen_start)
    (fun (rule, at) ->
      let start = start_of at in
      let _, _, d = Calendar.date (Calendar.day_of start) in
      if d > 28 then [] else day_by_day rule ~start ~until:(start +. (1500. *. day)))
    (fun (rule, at) ->
      let start = start_of at in
      let _, _, d = Calendar.date (Calendar.day_of start) in
      if d > 28 then [] else moments rule ~tz:None ~start ~until:(start +. (1500. *. day)))

let%prop
    "in a zone, moments ascend and keep their time of day [budget 2s: 2,000 rules over 900 days]" =
  forall ~count:2000
    ~print:Print.(pair string (pair text (pair int int)))
    Gen.(pair gen_zone (pair gen_rule gen_start))
    (fun (name, (rule, at)) ->
      let zone = zone name and start = start_of at in
      let found = moments rule ~tz:(Some name) ~start ~until:(start +. (900. *. day)) in
      let clock time = Calendar.clock_of (time +. Zones.offset zone time) in
      let usual = clock start in
      let rec ascends = function a :: (b :: _ as rest) -> a < b && ascends rest | _ -> true in
      ascends found
      && List.for_all
           (fun time ->
             let off = Float.abs (clock time -. usual) in
             (* Only where the clocks skip that time, it is shown up to an hour later. *)
             time >= start && (off = 0. || off <= hour || off >= 23. *. hour))
           found
      (* And as many as without a zone, but for the days of the last week that counts. *)
      && abs
           (List.length found
           - List.length (moments rule ~tz:None ~start ~until:(start +. (900. *. day))))
         <= Int.max 1 (List.length (List.sort_uniq Int.compare rule.days)))

let%prop "going on later finds the rest" =
  forall ~count:500 ~print:print_case
    Gen.(pair gen_rule gen_start)
    (fun (rule, at) ->
      let start = start_of at in
      let until = start +. (300. *. day) in
      let all = moments rule ~tz:(Some "Europe/Berlin") ~start ~until in
      let half = moments rule ~tz:(Some "Europe/Berlin") ~start ~until:(start +. (150. *. day)) in
      List.filteri (fun index _ -> index < List.length half) all = half)

let%prop "a rule is understood or refused" =
  forall ~count:3000 ~print:Print.string
    Gen.(
      map (String.concat "")
        (list_size (int_range 0 8)
           (oneof
              [
                oneof_list
                  [
                    "FREQ=";
                    "DAILY";
                    "WEEKLY";
                    ";";
                    "INTERVAL=";
                    "BYDAY=";
                    "MO";
                    ",";
                    "COUNT=";
                    "0";
                    "2";
                    "1e9";
                    "UNTIL=";
                    "2026-01-01";
                    "=";
                  ];
                string;
              ])))
    (fun text ->
      match Recurrence.parse text with
      | rule ->
          let seen = ref 0 in
          Recurrence.iter rule ~tz:None ~start:Sample.start
            ~until:(Sample.start +. (1000. *. day))
            (fun _ ->
              incr seen;
              !seen < 5000);
          !seen <= 1001
      | exception Fault.Other message -> message <> "")

(* {1 Dates that people type} *)

let%prop "a deadline is a time or refused by name" =
  forall ~count:3000 ~print:Print.string
    Gen.(
      oneof
        [
          string;
          map (String.concat "")
            (list_size (int_range 1 6)
               (oneof_list
                  [
                    "2026"; "-"; "02"; "30"; "T"; ":"; "Z"; "+"; "."; "9"; "d"; "h"; "today"; "0000";
                  ]));
        ])
    (fun text ->
      match Dates.read text ~now:Sample.start with
      | time -> Num.is_finite time && Text.length (Dates.show time ~now:Sample.start) > 0
      | exception Opening.Refused { message; _ } -> message <> "")
