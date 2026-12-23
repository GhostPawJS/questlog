(** The order of ids and dates as [localeCompare] has it: punctuation before digits before letters. *)

(* Capitals never meet small letters at the same place of ids and dates. *)
let weight code =
  if code >= 97 && code <= 122 then code + 100
  else if code >= 65 && code <= 90 then code + 132
  else if code >= 48 && code <= 57 then code + 100
  else
    match code with
    | 95 (* _ *) -> 1
    | 45 (* - *) -> 2
    | 58 (* : *) -> 3
    | 46 (* . *) -> 4
    | 43 (* + *) -> 5
    | code -> code + 300

let compare a b =
  let rec go index =
    if index = Text.length a then if index = Text.length b then 0 else -1
    else if index = Text.length b then 1
    else
      match Int.compare (weight (Text.code a index)) (weight (Text.code b index)) with
      | 0 -> go (index + 1)
      | order -> order
  in
  go 0
