(* The standalone ghostpaw-questlog executable. *)

let () =
  Questlog_engine.Host.fill_streams ();
  (* A reader that has gone away, or a file at its size limit, is an error to report, not a reason
     to die in the middle: the work may matter even when nobody listens. *)
  Sys.set_signal Sys.sigpipe Signal_ignore;
  Sys.set_signal Sys.sigxfsz Signal_ignore;
  let code =
    match Questlog_engine.Cli.run (Questlog_engine.Host.argv ()) with
    | Exit code | Wait code -> code
    | Serve_mcp path ->
        Questlog_engine.Stdio.serve path;
        0
  in
  exit (Questlog_engine.Host.finish code)
