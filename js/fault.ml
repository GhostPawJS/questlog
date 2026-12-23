(** Errors: plain JavaScript ones. *)

let throw : 'a -> 'b = [%mel.raw "error => { throw error; }"]
let other : string -> 'a = [%mel.raw "message => { throw new Error(message); }"]

(** Raises a caught error again as the very same JavaScript value.

    What no case of a [match] or [try] handles is raised again too, but wrapped in an OCaml
    exception. Where callers of the npm package can see it, the last case has to be this one. *)
let rethrow = function Js.Exn.Error error -> throw error | error -> raise error

external display : 'a -> string = "String"

(* The low byte is the primary code: 1 a refused statement, 5 busy, 6 locked, 19 a constraint. *)
let storage_of : Js.Exn.t -> int = [%mel.raw "error => error?.errcode & 255"]
let storage = function Js.Exn.Error error -> storage_of error | _ -> 0
let is_busy error = match storage error with 5 | 6 -> true | _ -> false

(** Whether the database itself failed (full, unreadable, locked), not just one statement. *)
let is_storage error = match storage error with 0 | 1 | 19 -> false | _ -> true

let message_of : Js.Exn.t -> string =
  [%mel.raw "error => (error instanceof Error ? error.message : String(error))"]

let message = function Js.Exn.Error error -> message_of error | error -> display error

(** Natively, there are errors that only pass through. *)
let is_own _ = true

(** Whether a transaction could not begin because the caller has one open already. *)
let is_nested error = Text.contains (message error) "within a transaction"

let describe = function Js.Exn.Error error -> display error | error -> display error
