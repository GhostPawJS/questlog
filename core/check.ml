(** What callers must respect, and how they are told. *)

let not_empty value label =
  match Text.trim value with "" -> Fault.other (label ^ " must not be empty.") | trimmed -> trimmed

let not_negative value label =
  match value with
  | Some number when number < 0. -> Fault.other (label ^ " must not be negative.")
  | _ -> value

(** An optional text, where blank means none. *)
let optional value = match Option.map Text.trim value with Some "" -> None | trimmed -> trimmed

let missing label id = Fault.other (label ^ " " ^ Num.show id ^ " was not found.")

(** Insists on a row that is not deleted. *)
let row table label db id =
  let sql = "SELECT 1 AS found FROM " ^ table ^ " WHERE id = ? AND deleted_at IS NULL" in
  if Option.is_none (Db.one db sql [ Db.of_int id ] (fun _ -> true)) then missing label id

let quest = row "quests" "Quest"
let questline = row "questlines" "Questline"
let rumor = row "rumors" "Rumor"
let repeatable = row "repeatable_quests" "Repeatable quest"
