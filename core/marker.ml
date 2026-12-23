(** The marks of a quest giver: what deserves attention, and what is under way. *)

type t = Available | Repeatable | Future | Incomplete | Complete

let id = function
  | Available -> "attention.available"
  | Repeatable -> "attention.available.repeatable"
  | Future -> "attention.available.future"
  | Incomplete -> "progress.incomplete"
  | Complete -> "progress.complete"

let all = [ Available; Repeatable; Future; Incomplete; Complete ]
let family = function Available | Repeatable | Future -> "attention" | _ -> "progress"
let symbol marker = if family marker = "attention" then "!" else "?"

let color = function
  | Available | Complete -> "yellow"
  | Repeatable -> "blue"
  | Future | Incomplete -> "gray"

let label = function
  | Available -> "Available"
  | Repeatable -> "Repeatable available"
  | Future -> "Future available"
  | Incomplete -> "Incomplete"
  | Complete -> "Turn-in pending"

let plain marker =
  symbol marker ^ " "
  ^
  match marker with
  | Available -> "available"
  | Repeatable -> "repeatable"
  | Future -> "future"
  | Incomplete -> "incomplete"
  | Complete -> "turn-in pending"

let terminal marker =
  let code = match color marker with "yellow" -> "33" | "blue" -> "34" | _ -> "90" in
  "\027[" ^ code ^ "m" ^ symbol marker ^ "\027[39m"

let css_class marker = "questlog-marker--" ^ Text.replace_all (id marker) "." "-"

(** The mark of a quest in this state. *)
let of_quest state ~available ~unclaimed ~deferred ~blocked =
  match state with
  | State.Done -> if unclaimed then Some Complete else None
  | Abandoned -> None
  | In_progress -> Some Incomplete
  | Open ->
      if available then Some Available
      else if deferred then Some Future
      else if blocked then Some Incomplete
      else None

let of_rumor = function State.Unsettled -> Some Available | _ -> None
