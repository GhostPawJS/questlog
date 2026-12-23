(** String operations used by the core. *)

type pattern

external length : string -> int = "length" [@@mel.get]
external code : string -> int -> int = "charCodeAt" [@@mel.send]
external slice : string -> int -> int -> string = "slice" [@@mel.send]
external trim : string -> string = "trim" [@@mel.send]
external trim_start : string -> string = "trimStart" [@@mel.send]
external lowercase : string -> string = "toLowerCase" [@@mel.send]
external uppercase : string -> string = "toUpperCase" [@@mel.send]
external starts_with : string -> string -> bool = "startsWith" [@@mel.send]
external ends_with : string -> string -> bool = "endsWith" [@@mel.send]
external contains : string -> string -> bool = "includes" [@@mel.send]
external index_of : string -> string -> int = "indexOf" [@@mel.send]
external pad_end : string -> int -> string = "padEnd" [@@mel.send]
external replace_literal : string -> string -> (unit -> string) -> string = "replaceAll" [@@mel.send]
external replace : string -> pattern -> string -> string = "replace" [@@mel.send]
external split_at : string -> pattern -> string array = "split" [@@mel.send]
external split_text : string -> string -> string array = "split" [@@mel.send]
external matches : pattern -> string -> bool = "test" [@@mel.send]

(** What names are sorted by, in the order of the process locale. *)
let compare : string -> string -> int = [%mel.raw "(a, b) => (a < b ? -1 : a > b ? 1 : 0)"]

type sort_key

external sort_key : string -> sort_key = "%identity"
external compare_keys : sort_key -> sort_key -> int = "localeCompare" [@@mel.send]
external well_formed : string -> string = "toWellFormed" [@@mel.send]

let concat separator list =
  match list with
  | [] -> ""
  | first :: rest -> List.fold_left (fun text part -> text ^ separator ^ part) first rest

let sub text start length = slice text start (start + length)
let first count text = slice text 0 count
let capitalize text = uppercase (first 1 text) ^ slice text 1 (length text)
let replace_all text pattern replacement = replace_literal text pattern (fun () -> replacement)
let is_blank text = trim text = ""
let index text pattern = match index_of text pattern with -1 -> None | at -> Some at
let digits : pattern = [%mel.raw "/^\\d+$/"]
let is_digits text = matches digits text
let pad_number number = if number < 10 then "0" ^ string_of_int number else string_of_int number
let spaces : pattern = [%mel.raw "/\\s+/g"]
let breaks : pattern = [%mel.raw "/\\r?\\n/"]

(** The parts between occurrences of [separator], at least one. *)
let split text separator = Array.to_list (split_text text separator)

let words text = match trim text with "" -> [] | inner -> Array.to_list (split_at inner spaces)
let replace_spaces text = replace text spaces " "
let collapse_spaces text = trim (replace_spaces text)
let lines text = Array.to_list (split_at text breaks)

(* JavaScript callers may pass a number for a text, which a TEXT column takes as a real. *)
let as_column : string -> string =
  [%mel.raw "text => (Number.isInteger(text) ? text.toFixed(1) : String(text))"]

(** The text as it reads back from the database: well formed and ending at the first NUL. *)
let stored text =
  let text = well_formed (as_column text) in
  match index_of text "\000" with -1 -> text | at -> slice text 0 at

(** UTF-16 code units. *)
let units text = Array.init (length text) (code text)

(** The words of a text in lower case: every maximal run of letters and numbers. *)
let tokens : string -> string list =
  let find : string -> string array =
    [%mel.raw "text => text.toLowerCase().match(/[\\p{L}\\p{N}]+/gu) ?? []"]
  in
  fun text -> Array.to_list (find text)
