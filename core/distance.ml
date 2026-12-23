(** How far two words are apart. *)

(** Letters to add, remove or replace (Levenshtein). *)
let between a b =
  let a = Text.units a and b = Text.units b in
  let columns = Array.length b in
  let row = ref (Array.init (columns + 1) Fun.id) in
  for i = 0 to Array.length a - 1 do
    let above = !row in
    let next = Array.make (columns + 1) (i + 1) in
    for j = 0 to columns - 1 do
      let cost = if a.(i) = b.(j) then 0 else 1 in
      next.(j + 1) <- min (min (next.(j) + 1) (above.(j + 1) + 1)) (above.(j) + cost)
    done;
    row := next
  done;
  !row.(columns)
