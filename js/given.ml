(** Arguments as JavaScript callers pass them. 0.15.0 told [undefined] from [null] in some places
    and not in others, which matters: what is nothing here must not become the current time there.
*)

let mistake : string -> Json.t -> 'a =
  [%mel.raw
    {|(what, value) => { throw new TypeError(`expected ${what}; received ${typeof value === 'string' ? JSON.stringify(value) : String(value)}`); }|}]

(* {1 Records} *)

(** Options that have to be there. *)
let input value = if Json.is_nullish value then mistake "an object" value else value

(** Options that may be left out, but are not [null]. *)
let options value = if Json.is_null value then mistake "an object" value else value

(** For the records that 0.15.0 copied before it read them. *)
let own read value = read (Json.own value)

(* {1 Times} *)

(** The moment of a change: now if it is [undefined] or [null]. *)
let time value =
  if Json.is_nullish value then Clock.now ()
  else
    let plain = Json.plain value in
    if Json.is_number plain then Json.to_number plain else mistake "a time in milliseconds" value

(** As JavaScript compares it: [null] is 0, and [undefined], which is not a number, is neither
    before nor after anything. *)
let compared value =
  if Json.is_undefined value then Num.nan
  else if Json.is_null value then 0.
  else if Json.is_number value then Json.to_number value
  else mistake "a time in milliseconds" value

(** The moment of a look: now only if it is [undefined]. *)
let moment value = if Json.is_undefined value then Clock.now () else compared value

(* {1 Others} *)

(** A number where 0.15.0 could not calculate with a big integer. *)
let plain_number name value =
  if Json.is_number value then Json.to_number value else mistake (name ^ " to be a number") value

(** [value ?? fallback] for a default parameter, which only [undefined] triggers. *)
let default fallback value = if Json.is_undefined value then fallback else value

let nullable encode = function Some value -> encode value | None -> Json.null
let spread : Json.t -> Json.t = [%mel.raw "value => [...value]"]

(** Everything an iterable has, taken once. Only some lists may be one: the others are arrays. A
    text is none, although it can be spread: the empty one would replace everything with nothing. *)
let each value = if Json.is_text value then mistake "a list" value else spread value

let tags value = Decode.to_list (Decode.to_text "tag") "tags" value

(** The input of a tool, which has to have a JSON form. Tools that read calendar times get a copy of
    what it holds itself. *)
let data : is_copied:bool -> Json.t -> Json.t =
  [%mel.raw
    {|(isCopied, input) => {
	const data = isCopied ? structuredClone(input) : input;
	JSON.stringify(data);
	return data;
}|}]
