(** Dates as text, read exactly as V8's [Date.parse] reads them: ISO 8601 first, and then nearly
    anything with a day, a month and a year in it. *)

type keyword = Month of int | Half of int | Offset of int | Separator | Word

type token =
  | Number of int * int  (** value of the first nine digits that count, and length *)
  | Symbol of char
  | Keyword of keyword * int  (** with the length of the word *)
  | Space
  | Unknown
  | End

(* {1 Tokens} *)

type scanner = { text : string; mutable at : int; mutable next : token }

let keyword word =
  let letters = String.lowercase_ascii (String.sub word 0 (min 3 (String.length word))) in
  let short found = if String.length word <= 3 then found else Word in
  match letters with
  | "jan" -> Month 1
  | "feb" -> Month 2
  | "mar" -> Month 3
  | "apr" -> Month 4
  | "may" -> Month 5
  | "jun" -> Month 6
  | "jul" -> Month 7
  | "aug" -> Month 8
  | "sep" -> Month 9
  | "oct" -> Month 10
  | "nov" -> Month 11
  | "dec" -> Month 12
  | "am" -> Half 0
  | "pm" -> Half 12
  | "ut" | "utc" | "z" | "gmt" -> short (Offset 0)
  | "cdt" | "est" -> short (Offset (-5))
  | "cst" | "mdt" -> short (Offset (-6))
  | "edt" -> short (Offset (-4))
  | "mst" | "pdt" -> short (Offset (-7))
  | "pst" -> short (Offset (-8))
  | "t" -> Separator
  | _ -> Word

let is_digit c = c >= '0' && c <= '9'

let rec skip_parentheses text at depth =
  if at >= String.length text || text.[at] = '\000' then at
  else
    let depth = match text.[at] with '(' -> depth + 1 | ')' -> depth - 1 | _ -> depth in
    if depth = 0 then at + 1 else skip_parentheses text (at + 1) depth

let scan scanner =
  let text = scanner.text and start = scanner.at in
  let size = String.length text in
  if start >= size then End
  else
    match text.[start] with
    | '\000' -> End
    | '0' .. '9' ->
        let rec digits at value count =
          if at < size && is_digit text.[at] then
            let digit = Char.code text.[at] - 48 in
            if count = 0 && digit = 0 then digits (at + 1) 0 0
            else digits (at + 1) (if count < 9 then (value * 10) + digit else value) (count + 1)
          else (
            scanner.at <- at;
            Number (value, at - start))
        in
        digits start 0 0
    | (':' | '-' | '+' | '.' | ')') as symbol ->
        scanner.at <- start + 1;
        Symbol symbol
    | '(' ->
        scanner.at <- skip_parentheses text start 0;
        Unknown
    | _ -> (
        let rec word at =
          if at >= size || text.[at] < 'A' then at
          else
            let code, width = Unicode.decode text at in
            if Unicode.is_space code then at else word (at + width)
        in
        match word start with
        | stop when stop > start ->
            scanner.at <- stop;
            let word = String.sub text start (stop - start) in
            Keyword (keyword word, String.length word)
        | _ ->
            let code, width = Unicode.decode text start in
            scanner.at <- start + width;
            if Unicode.is_space code then Space else Unknown)

let take scanner =
  let token = scanner.next in
  scanner.next <- scan scanner;
  token

let skip scanner symbol =
  let found = scanner.next = Symbol symbol in
  if found then ignore (take scanner);
  found

(* {1 Parts} *)

type parts = {
  mutable day : int list;  (** the last one first *)
  mutable month : int option;  (** if named *)
  mutable is_iso : bool;
  mutable time : int list;  (** the last one first *)
  mutable half : int option;
  mutable sign : int option;
  mutable hour : int option;  (** of the offset from UTC *)
  mutable minute : int option;
}

let is_between low high value = value >= low && value <= high
let is_month = is_between 1 12
let is_day = is_between 1 31
let is_hour = is_between 0 23
let is_sixtieth = is_between 0 59

let add_time parts value =
  let fits = List.compare_length_with parts.time 4 < 0 in
  if fits then parts.time <- value :: parts.time;
  fits

let rec pad size filler list =
  if List.compare_length_with list size < 0 then pad size filler (filler :: list) else list

let add_last_time parts value =
  ignore (add_time parts value);
  parts.time <- pad 4 0 parts.time

let expects_time parts value =
  match List.length parts.time with
  | 1 | 2 -> is_sixtieth value
  | 3 -> is_between 0 999 value
  | _ -> false

let expects_offset_minute parts value =
  Option.is_some parts.hour && Option.is_none parts.minute && is_sixtieth value

let set_offset parts hours =
  parts.sign <- Some (if hours < 0 then -1 else 1);
  parts.hour <- Some (abs hours);
  parts.minute <- Some 0

let milliseconds value length =
  let rec shorten value length = if length > 3 then shorten (value / 10) (length - 1) else value in
  match length with 1 -> value * 100 | 2 -> value * 10 | _ -> shorten value (min length 9)

exception No_date

let demand condition = if not condition then raise No_date

(** Milliseconds since the epoch. *)
let finish parts =
  let year, month, day =
    match (List.rev (pad 3 1 parts.day), parts.month) with
    | [ a; b; c ], None -> if parts.is_iso || not (is_day a) then (a, b, c) else (c, a, b)
    | a :: b :: _, Some month -> if is_day a then (b, month, a) else (a, month, b)
    | _ -> raise No_date
  in
  demand (not (List.is_empty parts.day));
  let year =
    if parts.is_iso then year
    else if is_between 0 49 year then year + 2000
    else if is_between 50 99 year then year + 1900
    else year
  in
  demand (is_month month && is_day day);
  let hour, minute, second, rest =
    match List.rev (pad 4 0 parts.time) with
    | [ hour; minute; second; rest ] -> (hour, minute, second, rest)
    | _ -> raise No_date
  in
  let hour =
    match parts.half with
    | None -> hour
    | Some half ->
        demand (is_between 0 12 hour);
        (hour mod 12) + half
  in
  demand
    ((is_hour hour && is_sixtieth minute && is_sixtieth second && is_between 0 999 rest)
    || (hour = 24 && minute = 0 && second = 0 && rest = 0));
  let place = float_of_int rest in
  let time =
    match parts.sign with
    | None -> Calendar.of_local ~year ~month ~day ~hour ~minute ~second +. place
    | Some sign ->
        let offset =
          (Option.value parts.hour ~default:0 * 3600) + (Option.value parts.minute ~default:0 * 60)
        in
        Calendar.of_utc ~year ~month ~day ~hour ~minute ~second
        +. place
        -. (float_of_int (sign * offset) *. 1000.)
  in
  demand (Float.abs time <= 8.64e15);
  time

(* {1 Grammar} *)

(** A number of exactly this many digits. *)
let fixed scanner digits is_valid =
  match scanner.next with
  | Number (value, length) when length = digits && is_valid value ->
      ignore (take scanner);
      Some value
  | _ -> None

let demand_fixed scanner digits is_valid =
  match fixed scanner digits is_valid with Some value -> value | None -> raise No_date

let iso_time scanner parts =
  let hour = demand_fixed scanner 2 (is_between 0 24) in
  let last = if hour = 24 then 0 else 59 in
  let add value = ignore (add_time parts value) in
  add hour;
  demand (skip scanner ':');
  add (demand_fixed scanner 2 (is_between 0 last));
  if skip scanner ':' then (
    add (demand_fixed scanner 2 (is_between 0 last));
    if skip scanner '.' then
      match take scanner with
      | Number (value, length) when hour < 24 || value = 0 -> add (milliseconds value length)
      | _ -> raise No_date);
  (match scanner.next with
  | Keyword (Offset 0, 1) ->
      ignore (take scanner);
      set_offset parts 0
  | Symbol (('+' | '-') as sign) ->
      ignore (take scanner);
      parts.sign <- Some (if sign = '-' then -1 else 1);
      let hour, minute =
        match fixed scanner 4 (fun _ -> true) with
        | Some both -> (both / 100, both mod 100)
        | None ->
            let hour = demand_fixed scanner 2 is_hour in
            demand (skip scanner ':');
            (hour, demand_fixed scanner 2 is_sixtieth)
      in
      demand (is_hour hour && is_sixtieth minute);
      parts.hour <- Some hour;
      parts.minute <- Some minute
  | _ -> ());
  demand (scanner.next = End)

(** Reads as much as follows ISO 8601; answers the token to go on with. *)
let iso scanner parts =
  let add value = parts.day <- value :: parts.day in
  let year () =
    match scanner.next with
    | Symbol (('+' | '-') as sign) as token -> (
        ignore (take scanner);
        match scanner.next with
        | Number (year, 6) ->
            ignore (take scanner);
            if sign = '-' && year = 0 then Some token
            else (
              add (if sign = '-' then -year else year);
              None)
        | _ -> Some token)
    | Number (year, 4) ->
        ignore (take scanner);
        add year;
        None
    | _ -> Some (take scanner)
  in
  let part is_valid next =
    if skip scanner '-' then
      match fixed scanner 2 is_valid with
      | None -> Some (take scanner)
      | Some value ->
          add value;
          next ()
    else None
  in
  let rest () = part is_month (fun () -> part is_day (fun () -> None)) in
  match match year () with None -> rest () | token -> token with
  | Some token -> token
  | None -> (
      let complete () =
        parts.is_iso <- true;
        End
      in
      match scanner.next with
      | End ->
          set_offset parts 0;
          complete ()
      | Keyword (Separator, _) ->
          ignore (take scanner);
          iso_time scanner parts;
          complete ()
      | _ -> take scanner)

let legacy scanner parts first =
  let has_number = ref (not (List.is_empty parts.day)) in
  let has_time () = not (List.is_empty parts.time) in
  let number value =
    has_number := true;
    match scanner.next with
    | Symbol ':' ->
        ignore (take scanner);
        if skip scanner ':' then (
          demand (not (has_time ()));
          ignore (add_time parts value);
          ignore (add_time parts 0))
        else (
          demand (add_time parts value);
          ignore (skip scanner '.'))
    | Symbol '.' when expects_time parts value -> (
        ignore (take scanner);
        ignore (add_time parts value);
        match take scanner with
        | Number (value, length) -> add_last_time parts (milliseconds value length)
        | _ -> raise No_date)
    | next ->
        if expects_offset_minute parts value then parts.minute <- Some value
        else if expects_time parts value then (
          add_last_time parts value;
          match next with
          | End | Space | Keyword (Offset 0, 1) | Symbol ('+' | '-') -> ()
          | _ -> raise No_date)
        else (
          demand (List.compare_length_with parts.day 3 < 0);
          parts.day <- value :: parts.day;
          ignore (skip scanner '.');
          ignore (skip scanner '-'))
  in
  let offset sign =
    parts.sign <- Some (if sign = '-' then -1 else 1);
    let value, length =
      match scanner.next with
      | Number (value, length) ->
          ignore (take scanner);
          (value, length)
      | _ -> (0, 0)
    in
    has_number := true;
    if scanner.next = Symbol ':' then (
      parts.hour <- Some value;
      parts.minute <- None)
    else
      match length with
      | 1 | 2 ->
          parts.hour <- Some value;
          parts.minute <- Some 0
      | 3 | 4 ->
          parts.hour <- Some (value / 100);
          parts.minute <- Some (value mod 100)
      | _ -> raise No_date
  in
  let rec go = function
    | End -> ()
    | token ->
        (match token with
        | Number (value, _) -> number value
        | Keyword (Half half, _) when has_time () -> parts.half <- Some half
        | Keyword (Month month, _) ->
            parts.month <- Some month;
            ignore (skip scanner '-')
        | Keyword (Offset hours, _) when !has_number -> set_offset parts hours
        | Keyword _ -> (
            demand (not !has_number);
            match scanner.next with Number _ -> raise No_date | _ -> ())
        | Symbol (('+' | '-') as sign)
          when has_time () || (parts.hour = Some 0 && parts.minute = Some 0) ->
            offset sign
        | Symbol ('+' | '-' | ')') -> demand (not !has_number)
        | _ -> ());
        go (take scanner)
  in
  go first

let parse text =
  let scanner = { text; at = 0; next = End } in
  scanner.next <- scan scanner;
  let parts =
    {
      day = [];
      month = None;
      is_iso = false;
      time = [];
      half = None;
      sign = None;
      hour = None;
      minute = None;
    }
  in
  match
    legacy scanner parts (iso scanner parts);
    finish parts
  with
  | time -> time
  | exception No_date -> Float.nan
