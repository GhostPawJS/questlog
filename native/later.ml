(** What comes later in JavaScript is simply waited for here. *)

type 'a t = 'a

let return value = value
let map change value = change value
