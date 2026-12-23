(** Errors. *)

exception Other of string
exception Storage of int * string  (** SQLite: extended result code and message *)

let other message = raise (Other message)
let rethrow = raise

let () =
  Callback.register_exception "questlog.other" (Other "");
  Callback.register_exception "questlog.storage" (Storage (0, ""))

(* The low byte is the primary code: 1 a refused statement, 5 busy, 6 locked, 19 a constraint. *)
let storage = function Storage (code, _) -> code land 255 | _ -> 0
let is_busy error = match storage error with 5 | 6 -> true | _ -> false

(** Whether the database itself failed (full, unreadable, locked), not just one statement. *)
let is_storage error = match storage error with 0 | 1 | 19 -> false | _ -> true

let message = function
  | Other message | Storage (_, message) | Sys_error message -> message
  | Stack_overflow -> "Maximum call stack size exceeded"
  | error -> Printexc.to_string error

(** Whether a transaction could not begin because the caller has one open already. *)
let is_nested error = Text.contains (message error) "within a transaction"

(** The error as shown for unexpected failures: class name and message. *)
let describe error = "Error: " ^ message error

let () =
  Printexc.register_printer (function
    | (Other _ | Storage _) as error -> Some (describe error)
    | _ -> None)
