(** Conditions on many rows at once, without SQLite's limit on the number of parameters. *)

(** [condition column ids]: SQL that picks these ids, and its parameters. *)
let condition column = function
  | [ id ] -> (column ^ " = ?", [ Db.of_int id ])
  | ids ->
      ( column ^ " IN (SELECT value FROM json_each(?))",
        [ Db.of_text ("[" ^ Text.concat "," (List.map Num.show ids) ^ "]") ] )

(** Runs a query and collects its values into one list for each id in the column [key]. *)
let group db sql params key read =
  let groups = Tbl.create () in
  List.iter
    (fun (id, value) ->
      Tbl.set groups id (value :: Option.value (Tbl.find groups id) ~default:[]))
    (List.rev (Db.all db sql params (fun row -> (Db.int row key, read row))));
  fun id -> Option.value (Tbl.find groups id) ~default:[]
