(** Runs tools for a long-lived server.

    Every call opens the database file afresh, so other processes never wait for an idle server;
    only an in-memory database lives as long as the session. *)

type t = { path : string; mutable memory : Db.t option }

let open_ path = { path = Opening.resolve path; memory = None }

let memory session =
  match session.memory with
  | Some db -> db
  | None ->
      let db, _ = Opening.open_write session.path in
      session.memory <- Some db;
      db

(** Runs a tool on an open database. *)
let run_on db tool input =
  match Tool.checked tool with
  | Now run -> Later.return (run db input)
  | Later run -> run db input

let run session (tool : Tool.tool) input =
  let answer () =
    match Tool.checked tool with
    | _ when session.path = Opening.memory -> run_on (memory session) tool input
    | Now run ->
        Later.return
          (Opening.run session.path ~read_only:tool.read_only (fun db -> run db input))
    | Later run ->
        let db = Opening.connect session.path ~read_only:false in
        Later.finally (fun () -> run db input) (fun () -> Db.close db)
  in
  Later.guard answer (function
    | Opening.Refused { message; _ } -> Fault.other message
    | error -> Fault.rethrow error)

(** Runs a tool by name; the flag tells whether its result is an error. *)
let call_by run name input =
  let tool = Option.get (Tools.find name) in
  Later.map (fun answer -> (Tool.to_json answer, not (Tool.is_ok answer))) (run tool input)

let call session name input = call_by (run session) name input
let call_on db name input = call_by (run_on db) name input

let close session =
  Option.iter Db.close session.memory;
  session.memory <- None
