(** What comes later in JavaScript is simply waited for here. *)

type 'a t = 'a

let return value = value
let map change value = change value

(** Runs [run]; what goes wrong, now or later, is up to [rescue]. *)
let guard run rescue = try run () with error when Fault.is_own error -> rescue error

(** Runs [run] and then [close], whatever happens. *)
let finally run close =
  match run () with
  | value ->
      close ();
      value
  | exception error ->
      close ();
      Fault.rethrow error
