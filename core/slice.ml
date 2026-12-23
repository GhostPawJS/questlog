(** Parts of lists. *)

let[@tail_mod_cons] rec take n = function x :: rest when n > 0 -> x :: take (n - 1) rest | _ -> []

(** Like [List.concat_map], whose JavaScript overflows the stack on long lists. *)
let concat_map make list =
  List.rev (List.fold_left (fun result item -> List.rev_append (make item) result) [] list)

let concat lists = concat_map Fun.id lists
