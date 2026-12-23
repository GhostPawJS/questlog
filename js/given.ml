(** Optional arguments as JavaScript callers pass them: absent, [undefined] or [null]. *)

let time value = if Json.is_nullish value then Clock.now () else Json.to_number value

(** The first of these times that is given, or else the current one. *)
let first values =
  match List.find_opt (fun value -> not (Json.is_nullish value)) values with
  | Some value -> Json.to_number value
  | None -> Clock.now ()

(** [value ?? fallback] for a default parameter, which only [undefined] triggers. *)
let default fallback value = if Json.is_undefined value then fallback else value

let nullable encode = function Some value -> encode value | None -> Json.null

(** Texts and ids that come as an array. *)
let texts value = List.map (Decode.to_text "tag") (Json.items value)

let ids value = List.map (Decode.to_id "id") (Json.items value)
