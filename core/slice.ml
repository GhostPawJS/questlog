(** Parts of lists. *)

let[@tail_mod_cons] rec take n = function x :: rest when n > 0 -> x :: take (n - 1) rest | _ -> []
