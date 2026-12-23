(* Evaluates parts of the native engine for the differential tests: one request per line, [op hex...],
   one hex answer per line. *)
open Questlog_engine

let of_hex hex =
  String.init (String.length hex / 2) (fun i -> Char.chr (int_of_string ("0x" ^ String.sub hex (2 * i) 2)))

let to_hex text =
  String.concat "" (List.map (fun c -> Printf.sprintf "%02x" (Char.code c)) (List.of_seq (String.to_seq text)))

let bits hex = Int64.float_of_bits (Int64.of_string ("0x" ^ hex))
let guard run = match run () with text -> text | exception error -> "! " ^ Fault.message error

let answer = function
  | [ "parse"; text ] ->
      guard (fun () ->
          let json = Json.parse (of_hex text) in
          Json.print json ^ Json.print_pretty json ^ Json.display json)
      |> Unicode.well_formed
  | [ "text"; text ] ->
      let text = of_hex text in
      Json.print
        (Json.list Json.text
           [
             Text.lowercase text; Text.trim text; Text.trim_start text; Text.collapse_spaces text;
             Text.replace_spaces text; Text.first 5 text; string_of_bool (Text.is_blank text);
             Num.to_string (Num.of_text text); string_of_int (Array.length (Text.units text));
             String.concat "|" (Text.split text "a"); Tag.normalize text;
           ])
  | [ "number"; value ] ->
      let value = bits value in
      String.concat " "
        [ Num.to_string value; (if Float.abs value < 1e15 then Num.fixed2 value else "-"); Num.to_string (Num.round value) ]
  | [ "collate"; a; b ] ->
      string_of_int (compare (Text.compare_keys (Text.sort_key (of_hex a)) (Text.sort_key (of_hex b))) 0)
  | [ "order"; a; b ] -> string_of_int (compare (Order.compare (of_hex a) (of_hex b)) 0)
  | [ "date"; text ] -> Num.to_string (Clock.parse (of_hex text))
  | [ "iso"; time ] -> guard (fun () -> Calendar.iso (bits time))
  | [ "rule"; rule; tz; start; until ] ->
      guard (fun () ->
          let times = ref [] in
          let tz = if tz = "" then None else Some (of_hex tz) in
          Recurrence.iter
            (Recurrence.parse (of_hex rule))
            ~tz ~start:(bits start) ~until:(bits until)
            (fun time ->
              times := Num.to_string time :: !times;
              true);
          String.concat "," (List.rev !times))
  | "zone" :: name :: times -> (
      match Zones.find (of_hex name) with
      | None -> "none"
      | Some zone ->
          let show time =
            let time = float_of_string time in
            Printf.sprintf "%.0f %s" (Zones.offset zone time) (Zones.label zone time)
          in
          String.concat "," (List.map show times))
  | [ "url"; text ] -> (
      match Url.parse (of_hex text) with
      | None -> "none"
      | Some url -> (
          match Url.scheme url with
          | ("http:" | "https:") as scheme ->
              scheme ^ " " ^ string_of_bool (Url.has_credentials url) ^ " "
              ^ (if Url.has_credentials url then "" else Url.href url)
              ^ " " ^ Url.bare url
          | scheme -> scheme))
  | [ "sign"; key; text ] -> Crypto.hmac_sha256 ~key:(of_hex key) (of_hex text)
  | _ -> "?"

let () =
  try
    while true do
      print_endline (to_hex (answer (String.split_on_char ' ' (input_line stdin))))
    done
  with End_of_file -> ()
