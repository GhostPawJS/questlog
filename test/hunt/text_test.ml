(* Text, numbers, JSON and dates: what every other module takes for granted. *)

open Questlog_engine
open Hunt.Prop

(* {1 Words} *)

(** Letters and digits of any script in lower case, everything else a gap, letter by letter. *)
let plain_tokens text =
  let words, last =
    Unicode.fold
      (fun (words, word) code ->
        if Unicode.is_word code then (
          let letter = Buffer.create 4 in
          Unicode.add letter code;
          (words, word ^ Buffer.contents letter))
        else (word :: words, ""))
      ([], "") (Unicode.lowercase text)
  in
  List.rev (last :: words) |> List.filter (( <> ) "")

let mixed = Gen.(oneof [ string; Sample.title; map (String.concat "") (list Sample.word) ])

let%prop "tokens follow their definition [budget 500ms: 2,000 texts]" =
  agree ~count:2000 ~print:Print.string
    ~show:Print.(list string)
    mixed
    (fun text -> plain_tokens (Unicode.well_formed text))
    (fun text -> Text.tokens (Unicode.well_formed text))

let%prop "a normalized tag stays as it is" =
 fun (text : string) ->
  let once = Tag.normalize (Unicode.well_formed text) in
  Tag.normalize once = once

let%prop "lowercase is idempotent" =
 fun (text : string) -> Unicode.lowercase (Unicode.lowercase text) = Unicode.lowercase text

let%prop "well formed text stays as it is" =
 fun (text : string) ->
  let text = Unicode.well_formed text in
  String.is_valid_utf_8 text && Unicode.well_formed text = text

let%prop "trimming both sides at once or one by one" =
 fun (text : string) -> Text.trim text = Unicode.trim_end (Text.trim_start text)

let%prop "words are what lies between spaces" =
  agree ~print:Print.string
    ~show:Print.(list string)
    Gen.(map (String.concat "") (list (oneof_list [ "a"; "b"; " "; "\n"; "\t"; "é" ])))
    (fun text ->
      String.map (function '\n' | '\t' -> ' ' | c -> c) text
      |> String.split_on_char ' '
      |> List.filter (( <> ) ""))
    Text.words

let small = Gen.(string_size ~gen:(oneof_list [ 'a'; 'b' ]) (int_range 0 8))

let%prop "replacing is splitting and joining" =
  forall ~count:1000
    ~print:Print.(triple string string string)
    Gen.(triple small (string_size ~gen:(oneof_list [ 'a'; 'b' ]) (int_range 1 3)) small)
    (fun (text, pattern, by) ->
      let size = String.length pattern in
      let rec naive at =
        if at >= String.length text then ""
        else if at + size <= String.length text && String.sub text at size = pattern then
          by ^ naive (at + size)
        else String.make 1 text.[at] ^ naive (at + 1)
      in
      Text.replace_all text pattern by = naive 0)

let%prop "collation is a total order [budget 400ms: long strings, six comparisons each]" =
  forall ~count:500
    ~print:Print.(triple string string string)
    Gen.(triple mixed mixed mixed)
    (fun (a, b, c) ->
      let sign x = compare x 0 in
      let ( <=? ) x y = Sample.collate x y <= 0 in
      Sample.collate a a = 0
      && sign (Sample.collate a b) = -sign (Sample.collate b a)
      && ((not (a <=? b && b <=? c)) || a <=? c))

(* {1 Numbers} *)

let%prop "a number reads back as itself" =
 fun (value : float) ->
  let text = Num.to_string value in
  value <> value || Float.equal (Num.of_text text) (value +. 0.)

let%prop "no shorter decimal reads back" =
  forall ~count:2000 ~print:Print.float Gen.float (fun value ->
      assume (Num.is_finite value && Float.abs value >= 1e-300);
      let digits text =
        let mantissa = List.hd (String.split_on_char 'e' text) in
        String.to_seq mantissa |> Seq.filter (fun c -> c >= '0' && c <= '9') |> String.of_seq
      in
      let significant text =
        let text = digits text in
        let rec first at =
          if at < String.length text && text.[at] = '0' then first (at + 1) else at
        in
        let rec last at = if at > 0 && text.[at - 1] = '0' then last (at - 1) else at in
        max 1 (last (String.length text) - first 0)
      in
      let size = significant (Num.to_string value) in
      size <= 1 || float_of_string (Printf.sprintf "%.*e" (size - 2) value) <> value)

let%prop "rounding to hundredths" =
  forall ~print:Print.float
    Gen.(float_range 0. 1.)
    (fun value -> Float.abs (float_of_string (Num.fixed2 value) -. value) <= 0.005 +. 1e-12)

(* {1 JSON} *)

type json = Json.t =
  | Undefined
  | Null
  | Boolean of bool
  | Number of float
  | Text of string
  | List of json list
  | Record of (string * json) list

let gen_json =
  Gen.(
    sized_size (int_range 0 20)
    @@ fix (fun self size ->
        let leaf =
          oneof
            [
              return Null;
              map (fun b -> Boolean b) bool;
              map (fun f -> Number f) (oneof [ map float_of_int int; float ]);
              map (fun s -> Text (Unicode.well_formed s)) string;
            ]
        in
        if size = 0 then leaf
        else
          let key = oneof [ map string_of_int (int_range 0 12); map Unicode.well_formed string ] in
          oneof
            [
              leaf;
              map (fun items -> List items) (list_size (int_range 0 5) (self (size / 3)));
              map
                (fun fields -> Record fields)
                (list_size (int_range 0 5) (pair key (self (size / 3))));
            ]))

(** What survives a round trip: numbers JSON can write, and fields in JavaScript's order. *)
let rec canonical = function
  | Number value when not (Num.is_finite value) -> Null
  | Number value -> Number (value +. 0.)
  | List items -> List (List.map canonical items)
  | Record fields ->
      let fields = List.map (fun (key, value) -> (key, canonical value)) fields in
      let last = List.fold_left (fun known (key, value) -> Json.assign known key value) [] fields in
      let index (key, _) =
        if Text.is_digits key && string_of_int (int_of_string key) = key then int_of_string key
        else -1
      in
      let numbered, named =
        List.partition (fun field -> Text.is_digits (fst field) && index field >= 0) last
      in
      Record (List.sort (fun a b -> compare (index a) (index b)) numbered @ named)
  | value -> value

let%prop "JSON reads back" =
 fun (value : json) ->
  Json.parse (Json.print value) = canonical value
  && Json.parse (Json.print_pretty value) = canonical value

let%prop "damaged JSON is read or refused, never anything else [budget 300ms: 3,000 documents]" =
  forall ~count:3000
    ~print:Print.(triple Json.print int char)
    Gen.(triple gen_json nat char)
    (fun (value, at, by) ->
      let text = Bytes.of_string (Json.print value) in
      Bytes.set text (at mod Bytes.length text) by;
      match Json.parse (Unicode.well_formed (Bytes.to_string text)) with
      | read -> Json.parse (Json.print read) = canonical read
      | exception error -> Text.length (Fault.message error) > 0)

let%prop "any text is read or refused" =
 fun (text : string) ->
  match Json.parse text with
  | _ -> true
  | exception Json.Syntax _ -> true
  | exception Fault.Other _ -> true

let%test "deep nesting does not end the program [budget 1s: 200,000 levels]" =
  let depth = 200_000 in
  let text = String.make depth '[' ^ String.make depth ']' in
  Json.print (Json.parse text) = text

let%test "huge numbers become the largest integer, not a small one" =
  Json.to_int (Json.number 1e30) = max_int && Json.to_int (Json.number (-1e30)) = min_int
