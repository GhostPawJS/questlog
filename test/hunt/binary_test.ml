(* The compiled program, started, interrupted and crowded as users do. *)

open Hunt.System

let cli = "../../bin/main.exe"
let questlog ?(db = "questlog.db") arguments = (cli :: arguments) @ [ "--db"; db ]
let add ?db title = questlog ?db [ "add"; title; "-q" ]

let quests sb =
  let open Questlog_engine in
  let db = Db.open_read (Filename.concat (dir sb) "questlog.db") in
  let ids =
    Db.all db "SELECT id FROM quests WHERE deleted_at IS NULL ORDER BY id" [] (fun row ->
        Db.int row (Db.col 0 "id"))
  in
  let sound =
    Db.one db "PRAGMA integrity_check" [] (fun row -> Db.text row (Db.col 0 "integrity_check"))
  in
  Db.close db;
  check "the file is sound" (sound = Some "ok");
  ids

let%system "killed in the middle of writes, the file stays whole and every answer was true" =
 fun sb ->
  ignore (succeed sb (questlog [ "migrate" ]));
  let writer = spawn sb ~input:Pipe (questlog [ "mcp" ]) in
  let call id method_ params =
    send writer
      (Printf.sprintf {|{"jsonrpc":"2.0","id":%d,"method":"%s","params":%s}|} id method_ params
      ^ "\n")
  in
  call 0 "initialize" "{}";
  for i = 1 to 400 do
    call i "tools/call"
      (Printf.sprintf
         {|{"name":"shape_work","arguments":{"action":"create_quest","quest":{"title":"quest number %d","objective":"Do it"}}}|}
         i)
  done;
  wait_output writer ~timeout:60. {|"id":60,|};
  signal writer Sys.sigkill;
  ignore (wait_exit writer ~timeout:60. ());
  let confirmed = List.length (String.split_on_char '\n' (output writer)) - 2 in
  let kept = List.length (quests sb) in
  check
    (Printf.sprintf "%d were confirmed, %d are there" confirmed kept)
    (kept >= confirmed && kept <= confirmed + 1);
  ignore (succeed sb (add "afterwards"))

let%system "a crowd of writers and readers on a new file" =
 fun sb ->
  let programs =
    List.init 24 (fun i ->
        spawn sb
          (if i mod 4 = 3 then questlog [ "search"; "quest"; "-q" ]
           else add (Printf.sprintf "quest %d" i)))
  in
  let codes = List.map (fun p -> (p, wait_exit p ~timeout:60. ())) programs in
  List.iteri
    (fun i (p, status) ->
      let reader = i mod 4 = 3 in
      (* A reader may come before there is anything to read. *)
      check (output p)
        (status = Unix.WEXITED 0
        || (reader && status = Unix.WEXITED 3 && contains (output p) "not found")
        || (reader && contains (output p) "migrate")))
    codes;
  check "all quests are there" (List.length (quests sb) = 18)

let%system "a crowd that looks for what is due brings it forth once" =
 fun sb ->
  let define =
    {|{"action":"create","repeatableQuest":{"title":"Water","objective":"All plants","rrule":"FREQ=DAILY;COUNT=5","anchorAt":1700000000000}}|}
  in
  ignore (succeed sb (questlog [ "call"; "manage_repeatable"; define ]));
  let programs =
    List.init 12 (fun _ ->
        spawn sb (questlog [ "call"; "manage_repeatable"; {|{"action":"spawn_due"}|} ]))
  in
  List.iter (fun p -> check (output p) (wait_exit p ~timeout:60. () = Unix.WEXITED 0)) programs;
  check "five" (List.length (quests sb) = 5)

let%system "each consumer takes an item once, however many ask" =
 fun sb ->
  for i = 1 to 6 do
    ignore
      (succeed sb (questlog [ "add"; Printf.sprintf "late %d" i; "--due"; "2020-01-01"; "-q" ]))
  done;
  let programs =
    List.init 8 (fun _ -> spawn sb (questlog [ "due"; "--claim"; "bot"; "--limit"; "2"; "--json" ]))
  in
  let taken =
    List.map
      (fun p ->
        check (output p) (wait_exit p ~timeout:60. () = Unix.WEXITED 0);
        List.length
          (List.filter
             (fun i -> contains (output p) (Printf.sprintf "late %d" i))
             [ 1; 2; 3; 4; 5; 6 ]))
      programs
  in
  check "all six, once" (List.fold_left ( + ) 0 taken = 6)

let%system "a read changes nothing, not even in a folder that forbids it" =
 fun sb ->
  let db = "folder/questlog.db" and folder = Filename.concat (dir sb) "folder" in
  ignore (succeed sb (add ~db "make tea"));
  let before = (Sys.readdir folder, Digest.file (Filename.concat folder "questlog.db")) in
  Unix.chmod folder 0o555;
  Fun.protect
    ~finally:(fun () -> Unix.chmod folder 0o755)
    (fun () -> check "found" (contains (succeed sb (questlog ~db [ "search"; "tea" ])) "tea"));
  check "unchanged"
    ((Sys.readdir folder, Digest.file (Filename.concat folder "questlog.db")) = before)

let%system "what is no database is refused and left alone" =
 fun sb ->
  let text = String.concat "" (List.init 300 (fun _ -> "not a database. ")) in
  write sb "questlog.db" text;
  check "read" (contains (refuse sb (questlog [ "search"; "tea" ])) "not a database");
  check "write" (contains (refuse sb (add "tea")) "not a database");
  check "untouched" (read sb "questlog.db" = text)

let%system "a full reader that goes away does not matter" =
 fun sb ->
  for i = 1 to 3 do
    ignore (succeed sb (add (Printf.sprintf "quest %d" i)))
  done;
  let result =
    run_cmd sb
      [ "sh"; "-c"; Filename.concat (Sys.getcwd ()) cli ^ " tools --json 2>&1 | head -c 10" ]
  in
  check result.output (result.status = Unix.WEXITED 0 && String.length result.output = 10)

let%system "days pass" =
 fun sb ->
  let at day arguments =
    let result = run_cmd sb ~at_time:day (questlog arguments) in
    check result.output (result.status = Unix.WEXITED 0);
    result.output
  in
  ignore (at "2026-01-01" [ "add"; "Pay rent"; "--due"; "+3d" ]);
  let list view day = at day [ "list"; "--view"; view ] in
  check "not late" (not (contains (list "quests.overdue" "2026-01-03") "Pay rent"));
  check "soon" (contains (at "2026-01-03" [ "due"; "--within"; "2d" ]) "Pay rent");
  check "late" (contains (list "quests.overdue" "2026-01-06") "Pay rent");
  ignore (at "2026-01-06" [ "done"; "1"; "--outcome"; "Paid" ]);
  check "done" (not (contains (list "quests.overdue" "2026-01-07") "Pay rent"));
  let define =
    {|{"action":"create","repeatableQuest":{"title":"Water","objective":"All plants","tz":"Europe/Berlin","rrule":"FREQ=WEEKLY","anchorAt":1767600000000}}|}
  in
  ignore (at "2026-01-05" [ "call"; "manage_repeatable"; define ]);
  ignore (at "2026-01-20" [ "call"; "manage_repeatable"; {|{"action":"spawn_due"}|} ]);
  check "three weeks" (List.length (quests sb) = 4);
  ignore (at "2026-01-21" [ "tick" ]);
  check "nothing twice" (List.length (quests sb) = 4)

(** The fastest of some runs, as other programs slow this one down but never speed it up. *)
let fastest run =
  let time () =
    let start = Unix.gettimeofday () in
    ignore (run ());
    (Unix.gettimeofday () -. start) *. 1000.
  in
  List.fold_left min infinity (List.init 15 (fun _ -> time ()))

let%system "it starts at once" =
 fun sb ->
  ignore (succeed sb (add "make tea"));
  let version = fastest (fun () -> succeed sb [ cli; "--version" ]) in
  let search = fastest (fun () -> succeed sb (questlog [ "search"; "tea" ])) in
  check (Printf.sprintf "%.1f ms, %.1f ms" version search) (version < 60. && search < 80.)

(* Hunt's own pipes block, so these tests bring theirs. *)
let nonblocking_run sb arguments ~use =
  let input, feed = Unix.pipe ~cloexec:true () and drain, output = Unix.pipe ~cloexec:true () in
  Unix.set_nonblock input;
  Unix.set_nonblock output;
  let errors =
    Unix.openfile (Filename.concat (dir sb) "errors") [ O_WRONLY; O_CREAT; O_TRUNC ] 0o600
  in
  let db = Filename.concat (dir sb) "questlog.db" in
  let command = Array.of_list (questlog ~db arguments) in
  let pid = Unix.create_process command.(0) command input output errors in
  List.iter Unix.close [ input; output; errors ];
  let text = use feed (Unix.in_channel_of_descr drain) in
  let rec wait () =
    match Unix.waitpid [] pid with
    | _, status -> status
    | exception Unix.Unix_error (EINTR, _, _) -> wait ()
  in
  let status = wait () in
  check (read sb "errors") (status = Unix.WEXITED 0);
  text

let write_all fd text = ignore (Unix.write_substring fd text 0 (String.length text))

let%system "streams that do not block are waited for" =
 fun sb ->
  let initialize = {|{"jsonrpc":"2.0","id":1,"method":"initialize"}|} ^ "\n" in
  let reply =
    nonblocking_run sb [ "mcp" ] ~use:(fun feed drain ->
        Unix.sleepf 0.2;
        write_all feed (String.sub initialize 0 10);
        Unix.sleepf 0.1;
        write_all feed (String.sub initialize 10 (String.length initialize - 10));
        let line = input_line drain in
        Unix.close feed;
        line)
  in
  check reply (contains reply {|"id":1|});
  let added =
    nonblocking_run sb [ "call"; "capture_rumor"; "-" ] ~use:(fun feed drain ->
        Unix.sleepf 0.2;
        write_all feed {|{"title":"the tea is out"}|};
        Unix.close feed;
        In_channel.input_all drain)
  in
  check added (contains added "tea");
  (* Far more output than a pipe holds, for a reader that takes its time. *)
  let help =
    nonblocking_run sb [ "tools"; "--json" ] ~use:(fun feed drain ->
        Unix.close feed;
        Unix.sleepf 0.2;
        In_channel.input_all drain)
  in
  check "all of it" (help = succeed sb (questlog [ "tools"; "--json" ]))

let%system "a terminal shows the same text as a pipe" =
 fun sb ->
  ignore (succeed sb (add "make tea"));
  let piped = succeed sb (questlog [ "search"; "tea" ]) in
  let p = spawn sb ~input:Terminal (questlog [ "search"; "tea" ]) in
  check "exit" (wait_exit p ~timeout:60. () = Unix.WEXITED 0);
  check (output p) (String.trim (output p) = String.trim piped)

(** Runs a command whose [what] nobody reads any more; [use] gets the other end of its input. *)
let deaf_run sb what arguments ~use =
  let unread, broken = Unix.pipe ~cloexec:true () and input, feed = Unix.pipe ~cloexec:true () in
  let null = Unix.openfile "/dev/null" [ O_RDWR; O_CLOEXEC ] 0 in
  Unix.close unread;
  let command = Array.of_list (questlog ~db:(Filename.concat (dir sb) "questlog.db") arguments) in
  let output, errors = match what with `Output -> (broken, null) | `Errors -> (null, broken) in
  let pid = Unix.create_process command.(0) command input output errors in
  List.iter Unix.close [ input; broken; null ];
  use feed;
  let rec wait left =
    match Unix.waitpid [ WNOHANG ] pid with
    | 0, _ when left > 0 ->
        Unix.sleepf 0.05;
        wait (left - 1)
    | 0, _ ->
        Unix.kill pid Sys.sigkill;
        ignore (Unix.waitpid [] pid);
        Unix.WSIGNALED Sys.sigkill
    | _, status -> status
    | exception Unix.Unix_error (EINTR, _, _) -> wait left
  in
  let status = wait 1200 in
  Unix.close feed;
  status

let%system "a write is done although nobody reads what is said about it" =
 fun sb ->
  ignore (succeed sb (add "make tea"));
  check "dropped"
    (deaf_run sb `Errors [ "drop"; "1"; "--reason"; "No" ] ~use:ignore = Unix.WEXITED 0);
  check "gone" (contains (succeed sb (questlog [ "list"; "--view"; "quests.resolved" ])) "make tea")

let%system "a server that nobody listens to ends, although its input goes on" =
 fun sb ->
  ignore (succeed sb (questlog [ "migrate" ]));
  let ask feed = write_all feed ({|{"jsonrpc":"2.0","id":1,"method":"tools/list"}|} ^ "\n") in
  check "ended" (deaf_run sb `Output [ "mcp" ] ~use:ask = Unix.WEXITED 1)

let%system "a file that may not grow is an error, not the end" =
 fun sb ->
  ignore (succeed sb (add "make tea"));
  let objective = String.make 2_000_000 'x' in
  write sb "quest.json"
    (Printf.sprintf {|{"action":"create_quest","quest":{"title":"Long","objective":"%s"}}|}
       objective);
  let limited =
    Printf.sprintf "ulimit -f 700; %s call shape_work - --db questlog.db < quest.json"
      (Filename.concat (Sys.getcwd ()) cli)
  in
  let result = run_cmd sb [ "sh"; "-c"; limited ] in
  check result.output (result.status = Unix.WEXITED 1 && contains result.output "disk");
  check "nothing of it is there" (quests sb = [ 1 ])
