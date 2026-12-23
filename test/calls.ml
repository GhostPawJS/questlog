(** Runs the tool calls on standard input, one [name<TAB>json] a line, on the database file that is
    given, and prints their results. *)

open Questlog_engine

let () =
  let db = Db.open_write Sys.argv.(1) in
  Schema.ensure db;
  try
    while true do
      let line = input_line stdin in
      (* What happens in one millisecond may be told apart by nothing but the order. *)
      Clock.pause ();
      let tab = String.index line '\t' in
      let name = String.sub line 0 tab in
      let input = Json.parse (String.sub line (tab + 1) (String.length line - tab - 1)) in
      let tool = Tool.checked (Option.get (Tools.find name)) in
      let answer =
        match (match tool with Now run -> run db input | Later run -> run db input) with
        | answer -> Json.print (Tool.to_json answer)
        | exception error -> "!" ^ Fault.message error
      in
      print_endline answer
    done
  with End_of_file -> Db.close db
