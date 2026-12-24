(* Every function of the public library, on what it promises. *)

open Questlog

let check = Hunt.Unit.check
let now = 1_780_000_000_000.
let hour = 3_600_000.
let day = 24. *. hour
let with_db run = with_open ":memory:" run
let quest db ?due_at title = Quest.create db ~now ?due_at ~objective:"Do it" title
let titles = List.map (fun (detail : Quest.detail) -> detail.quest.title)

let fails expected run =
  match run () with
  | _ -> check "it was refused" false
  | exception error -> check (Printexc.to_string error) (expected error)

let refused message = function Error text -> text = message | _ -> false

let%test_unit "a quest goes from open to finished" =
  with_db (fun db ->
      let line = Questline.create db ~now ~due_at:(now +. day) "Housekeeping" in
      let quest =
        Quest.create db ~now ~questline:line.id ~tags:[ "Home"; " home " ]
          ~rewards:[ Quest.reward ~kind:"xp" ~quantity:5. "Points" ]
          ~scheduled:(now, now +. hour)
          ~estimate_seconds:60. ~objective:"Buy oat milk" "Go shopping"
      in
      let detail = Quest.get db ~now quest.id in
      check "surroundings"
        (detail.available && detail.marker = Some Available && detail.tag_names = [ "Home" ]
        && detail.effective_due_at = Some (now +. day)
        && detail.quest.scheduled_end_at = Some (now +. hour));
      check "listed"
        (titles (Quest.list db ~now ~tags:[ "HOME" ] ~questline:line.id Open) = [ "Go shopping" ]);
      check "scheduled"
        (titles (Quest.list db ~now (Scheduled (now, now +. 1.))) = [ "Go shopping" ]);
      check "revised"
        ((Quest.revise db ~now quest.id "Oat milk and tea").objective = "Oat milk and tea");
      let started = Quest.start db ~now:(now +. 1.) quest.id in
      check "started" (started.started_at = Some (now +. 1.));
      check "effort" ((Quest.log_effort db ~now quest.id 90.).effort_seconds = 90.);
      check "finished"
        ((Quest.finish db ~now:(now +. 2.) quest.id ~outcome:"Got it").success = Some true);
      let detail = Quest.get db ~now quest.id in
      check "rewards wait" (detail.state = Done && detail.marker = Some Complete);
      let reward = List.hd detail.rewards in
      check "claimed" ((Quest.claim_reward db ~now reward.id).claimed_at = Some now);
      fails (refused "Claimed rewards cannot be updated.") (fun () ->
          Quest.update_reward db reward.id (Quest.reward ~kind:"xp" "More"));
      let _, stats = Questline.get db ~now line.id in
      check "counted" (stats.total = 1 && stats.completed = 1))

let%test_unit "plans, tags and rewards change" =
  with_db (fun db ->
      let id = (quest db ~due_at:(now +. day) "Write").id in
      let planned =
        Quest.plan db ~now ~due_at:None ~not_before_at:(Some (now +. hour)) ~all_day:true id
      in
      check "planned"
        (planned.due_at = None && planned.not_before_at = Some (now +. hour) && planned.all_day);
      check "deferred" (titles (Quest.list db ~now Deferred) = [ "Write" ]);
      Quest.tag db ~now id [ "deep"; "work" ];
      Quest.untag db ~now:(now +. 1.) id [ "WORK" ];
      check "tags" ((Quest.get db id).tag_names = [ "deep" ]);
      Quest.set_tags db ~now:(now +. 2.) id [];
      let reward = Quest.add_reward db ~now id (Quest.reward ~kind:"item" "Pen") in
      let changed = Quest.update_reward db ~now reward.id (Quest.reward ~kind:"item" "Two pens") in
      check "reward" (changed.name = "Two pens");
      Quest.remove_reward db ~now reward.id;
      let detail = Quest.get db id in
      check "bare" (detail.tag_names = [] && detail.rewards = []);
      let line = Questline.create db ~now "Texts" in
      Quest.join db ~now id (Some line.id);
      check "joined" (titles (Quest.list db ~questline:line.id All) = [ "Write" ]);
      Quest.join db ~now id None;
      let followups = [ (Quest.draft ~objective:"Dictate it" "Dictate", true) ] in
      let abandoned, created = Quest.abandon_for db ~now id ~outcome:"Too slow" followups in
      check "replaced"
        (abandoned.success = Some false && (List.hd created).spawned_by_quest_id = Some id);
      check "linked" (blockers db id = [ (List.hd created).id ]);
      Quest.delete db ~now id;
      check "gone" (titles (Quest.list db All) = [ "Dictate" ]);
      check "not quite" (List.length (Quest.list db ~include_deleted:true All) = 2))

let%test_unit "prerequisites block, in one direction" =
  with_db (fun db ->
      let a = quest db "First" and b = quest db "Second" and c = quest db "Third" in
      add_unlock db ~from_quest:a.id ~to_quest:b.id ();
      fails (refused "Unlock would create a cycle.") (fun () ->
          add_unlock db ~from_quest:b.id ~to_quest:a.id ());
      check "blocked" (titles (Quest.list db Blocked) = [ "Second" ] && blockers db b.id = [ a.id ]);
      set_unlocks db ~to_quest:c.id [ a.id; b.id ];
      remove_unlock db ~from_quest:b.id ~to_quest:c.id ();
      ignore (Quest.finish db a.id ~outcome:"Done");
      check "free" (titles (Quest.list db Available) = [ "Third"; "Second" ]);
      ignore (Quest.abandon db b.id ~outcome:"No"))

let%test_unit "rumors become work" =
  with_db (fun db ->
      ignore (quest db "Another");
      let rumor = Rumor.capture db ~now ~details:"At the back" "The roof leaks" in
      check "updated"
        ((Rumor.update db ~now ~title:"The roof drips" rumor.id).details = Some "At the back");
      check "dismissed" ((Rumor.dismiss db ~now rumor.id).dismissed_at = Some now);
      check "open again" ((Rumor.reopen db ~now rumor.id).dismissed_at = None);
      let settled =
        Rumor.settle db ~now ~questline:"Roof"
          ~quests:[ Quest.draft ~objective:"Call" "Find a roofer" ]
          rumor.id
      in
      let line = Option.get settled.questline and made = List.hd settled.quests in
      check "settled" (settled.rumor.settled_at = Some now && made.questline_id = Some line.id);
      check "outputs" (Rumor.outputs db rumor.id = ([ line.id ], [ made.id ]));
      check "found"
        (List.map (fun (hit : hit) -> hit.kind) (search db "roof*" ~raw:true)
        = [ (Quest : kind); Rumor ]);
      check "by words" (List.length (search db "drips") = 1);
      Rumor.delete db rumor.id;
      check "gone" (Rumor.list db = []);
      fails (function Error _ -> true | _ -> false) (fun () -> Rumor.get db rumor.id))

let%test_unit "questlines change and leave" =
  with_db (fun db ->
      let line = Questline.create db ~now ~description:"All of it" ~starts_at:now "Move" in
      let changed = Questline.update db ~now ~title:"Moving" ~description:None line.id in
      check "changed"
        (changed.title = "Moving" && changed.description = None && changed.starts_at = Some now);
      check "archived" ((Questline.archive db ~now line.id).archived_at = Some now);
      check "listed" (List.length (Questline.list db ()) = 1);
      Questline.delete db line.id;
      check "gone" (Questline.list db () = []))

let%test_unit "what repeats keeps its local time" =
  with_db (fun db ->
      (* Nine in the morning in Berlin, across the change to summer time on March 29. *)
      let anchor_at = 1_774_512_000_000. in
      let habit =
        Repeatable.create db ~now:anchor_at ~tz:"Europe/Berlin" ~tags:[ "garden" ] ~due_offset:3600.
          ~rewards:[ Quest.reward ~kind:"xp" "Points" ]
          ~rrule:"FREQ=DAILY" ~anchor_at ~objective:"Water the plants" "Water"
      in
      let until = anchor_at +. (5. *. day) in
      let times = List.map (fun (_, at) -> at -. anchor_at) (Repeatable.due db ~now:until ()) in
      let summer days = (days *. day) -. hour in
      check "times" (times = [ 0.; day; 2. *. day; summer 3.; summer 4.; summer 5. ]);
      let spawned = Repeatable.spawn db ~now:until () in
      check "spawned" (List.length spawned = 6 && Repeatable.spawn db ~now:until () = []);
      let detail = Quest.get db (List.hd spawned).id in
      check "passed on" (detail.tag_names = [ "garden" ] && List.length detail.rewards = 1);
      Repeatable.set_tags db habit.id [ "balcony" ];
      Repeatable.set_rewards db habit.id [];
      let changed = Repeatable.update db ~tz:None ~rrule:"FREQ=WEEKLY;BYDAY=MO" habit.id in
      check "changed" (changed.tz = None && changed.due_offset_seconds = Some 3600.);
      fails
        (function Error _ -> true | _ -> false)
        (fun () -> Repeatable.update db ~rrule:"FREQ=HOURLY" habit.id);
      check "listed" (Repeatable.list db = [ Repeatable.get db habit.id ]);
      ignore (Repeatable.archive db habit.id);
      check "archived" (Repeatable.list db = []);
      Repeatable.delete db habit.id)

let%test_unit "what is due is handed out once" =
  with_db (fun db ->
      ignore (quest db ~due_at:(now -. hour) "Late");
      ignore (quest db ~due_at:(now +. hour) "Soon");
      ignore (quest db ~due_at:(now +. (9. *. day)) "Some day");
      let ask ?claim ?limit () = due db ~now ~within:"2h" ?claim ?limit () in
      check "both"
        (List.map (fun item -> (item.title, item.overdue)) (ask ()).items
        = [ ("Late", true); ("Soon", false) ]);
      let first = ask ~claim:"bot" ~limit:1 () in
      check "one" (first.has_more && List.length first.items = 1);
      check "the other" (List.map (fun item -> item.title) (ask ~claim:"bot" ()).items = [ "Soon" ]);
      let kind = (List.hd first.items).kind in
      check "released"
        (release_due db ~consumer:"bot" kind && not (release_due db ~consumer:"bot" kind));
      check "again" (List.length (ask ~claim:"bot" ()).items = 1))

let%test_unit "hooks are kept, told and removed" =
  with_db (fun db ->
      let add =
        Hook.add db ~now:(now -. day) ~tag:"work" ~events:[ "quest.overdue" ] ~min_gap:5.
          ~headers:[ "X-Key: 1" ]
      in
      fails (function Error _ -> true | _ -> false) (fun () -> add "ftp://127.0.0.1/");
      (* Nobody listens on port 1, which is refused before anything is sent. *)
      let id, secret = add "http://127.0.0.1:1/path?key=1" in
      check "secret" (String.length secret = 64);
      (match Hook.list db with
      | [ hook ] ->
          check hook.url (hook.id = id && not (Hunt.System.contains hook.url "key"));
          check "kept"
            (hook.header_names = [ "x-key" ] && hook.min_gap = 5.
           && hook.events = [ "quest.overdue" ])
      | _ -> check "one hook" false);
      check "named" (Hook.label db () = "questlog" && Hook.label db ~name:"Desk" () = "Desk");
      let late = quest db ~due_at:(now -. hour) "Late" in
      Quest.tag db late.id [ "work" ];
      check "seen" (List.length (Hook.tick db ~dry_run:true ()).events >= 1);
      check "nothing yet" (Hook.deliveries db ~all:true () = []);
      let report = Hook.tick db () in
      check
        (Printf.sprintf "tried: %d sent, %d queued, %d retrying, %d failed" report.sent
           report.queued report.retrying report.failed)
        (report.sent = 0 && report.retrying = 1 && report.events <> []);
      (match Hook.deliveries db () with
      | [ delivery ] -> check "waits" (delivery.attempts = 1 && delivery.status = "pending")
      | _ -> check "one delivery" false);
      check "test" (not (snd (Hook.test db id)));
      check "events" (List.mem "quest.overdue" Hook.events);
      Hook.remove db id;
      check "removed" (Hook.list db = []))

let%test_unit "tools answer in JSON" =
  with_db (fun db ->
      check "fourteen" (List.length tools = 14);
      let call name input = call_tool db ~name input in
      check "captured" (Result.is_ok (call "capture_rumor" {|{"title":"Tea is out"}|}));
      check "searched" (Result.is_ok (call "search_questlog" {|{"query":"tea"}|}));
      check "explained" (Result.is_error (call "search_questlog" "{}"));
      fails (refused "Unknown tool: brew_tea") (fun () -> call "brew_tea" "{}");
      fails (function Error _ -> true | _ -> false) (fun () -> call "search_questlog" "{"))

let%test_unit "tools keep what they have if they are given no list" =
  with_db (fun db ->
      let kept = quest db "Milk" and other = quest db "Tea" in
      add_unlock db ~from_quest:kept.id ~to_quest:other.id ();
      let refuses name input = check input (Result.is_error (call_tool db ~name input)) in
      refuses "manage_repeatable"
        {|{"action":"create","repeatableQuest":{"title":"T","objective":"O","rrule":"FREQ=DAILY","anchorAt":1800000000000,"tags":"work"}}|};
      refuses "manage_repeatable"
        {|{"action":"create","repeatableQuest":{"title":"T","objective":"O","rrule":"FREQ=DAILY","anchorAt":1800000000000,"rewards":"work"}}|};
      refuses "organize_work" {|{"action":"replace_unlocks","toQuestId":2,"fromQuestIds":"1"}|};
      refuses "organize_work" {|{"action":"replace_unlocks","toQuestId":2,"fromQuestIds":false}|};
      refuses "run_quest"
        {|{"action":"abandon_and_spawn_followups","questId":1,"followups":{"title":"T","objective":"O"}}|};
      check "nothing was written"
        (Repeatable.list db = []
        && blockers db other.id = [ kept.id ]
        && (Quest.get db kept.id).quest.resolved_at = None))

let%test_unit "what cannot be done raises what the interface says" =
  with_db (fun db ->
      fails (refused "Quest title must not be empty.") (fun () -> quest db "  ");
      fails (refused "Quest 7 was not found.") (fun () -> Quest.start db 7);
      fails (function Error _ -> true | _ -> false) (fun () -> open_ "/dev/null/x.db");
      fails (function Error _ -> true | _ -> false) (fun () -> open_ "questlog\000.db");
      let path = Filename.temp_file "questlog-library" ".db" in
      Out_channel.with_open_bin path (fun file -> output_string file (String.make 9000 'x'));
      Fun.protect
        ~finally:(fun () -> Sys.remove path)
        (fun () -> fails (function Storage (26, _) -> true | _ -> false) (fun () -> open_ path)))

let%test_unit "a file is created, read without a trace, and written atomically" =
  let folder = Filename.temp_dir "questlog-library" "" in
  let path = Filename.concat folder "deep/work.db" in
  let any = function Error _ -> true | _ -> false in
  fails any (fun () -> with_snapshot path (fun _ -> ()));
  let kept =
    with_open path (fun db ->
        let kept = quest db "This stays" in
        (try
           transaction db (fun () ->
               ignore (quest db "This goes");
               transaction db (fun () -> Quest.delete db kept.id);
               failwith "stop")
         with Failure _ -> ());
        kept)
  in
  check "private" ((Unix.stat path).st_perm = 0o600);
  let listed = with_snapshot path (fun db -> Quest.list db All) in
  check "one is left" (List.map (fun (d : Quest.detail) -> d.quest.id) listed = [ kept.id ]);
  check "no other files" (Sys.readdir (Filename.dirname path) = [| "work.db" |]);
  let db = open_ path in
  close db;
  fails any (fun () -> Quest.list db All);
  Sys.remove path;
  Sys.rmdir (Filename.dirname path);
  Sys.rmdir folder

let%test_unit "the example of the documentation" =
  with_db (fun db ->
      let shop = Quest.create db ~tags:[ "home" ] ~objective:"Buy oat milk" "Go shopping" in
      let cook = Quest.create db ~due_at:(Questlog.now () +. 3_600_000.) ~objective:"Soup" "Cook" in
      add_unlock db ~from_quest:shop.id ~to_quest:cook.id ();
      ignore (Quest.finish db shop.id ~outcome:"Got everything");
      check "what is left" (titles (Quest.list db Available) = [ "Cook" ]))

let%test_unit "whoever waits for a lock lets the holder work [budget 3s: a lock held for a while]" =
  let folder = Filename.temp_dir "questlog-library" "" in
  let path = Filename.concat folder "work.db" in
  with_open path (fun holder ->
      let kept = quest holder "First" and other = quest holder "Second" in
      let is_held = Atomic.make false in
      let waiting =
        List.map
          (fun write ->
            Domain.spawn (fun () ->
                with_open path (fun db ->
                    while not (Atomic.get is_held) do
                      Domain.cpu_relax ()
                    done;
                    write db)))
          [
            (fun db -> add_unlock db ~from_quest:kept.id ~to_quest:other.id ());
            (fun db -> ignore (Quest.log_effort db ~now kept.id 5.));
            (fun db -> Quest.tag db ~now other.id [ "late" ]);
          ]
      in
      let start = Unix.gettimeofday () in
      transaction holder (fun () ->
          ignore (quest holder "Third");
          Atomic.set is_held true;
          (* Collecting garbage needs every domain that runs OCaml code. *)
          while Unix.gettimeofday () -. start < 0.2 do
            ignore (Sys.opaque_identity (List.init 1000 string_of_int))
          done);
      check "the holder was not stopped" (Unix.gettimeofday () -. start < 1.5);
      List.iter Domain.join waiting;
      check "all have written"
        (blockers holder other.id = [ kept.id ]
        && (Quest.get holder kept.id).quest.effort_seconds = 5.
        && (Quest.get holder other.id).tag_names = [ "late" ]));
  Array.iter (fun name -> Sys.remove (Filename.concat folder name)) (Sys.readdir folder);
  Sys.rmdir folder

exception Timeout

let%test_unit "a signal handler may raise at any time [budget 5s: hundreds of timeouts]" =
  let db = open_ ":memory:" in
  let ids = List.init 20 (fun n -> (quest db (Printf.sprintf "Tea number %d" n)).id) in
  let is_armed = ref false and interrupted = ref 0 and round = ref 0 in
  let latest = Unix.gettimeofday () +. 3. in
  let raise_once _ =
    if !is_armed then (
      is_armed := false;
      raise Timeout)
  in
  let timer after =
    ignore
      (Unix.setitimer ITIMER_REAL { it_interval = 0.; it_value = after }
        : Unix.interval_timer_status)
  in
  let before = Sys.signal Sys.sigalrm (Signal_handle raise_once) in
  Fun.protect
    ~finally:(fun () ->
      timer 0.;
      Sys.set_signal Sys.sigalrm before)
    (fun () ->
      (* A busy machine is late with its signals. *)
      while !interrupted < 200 && Unix.gettimeofday () < latest do
        incr round;
        (try
           is_armed := true;
           timer (0.00001 +. Random.float 0.0004);
           Quest.tag db (List.nth ids (!round mod 20)) [ "round" ];
           transaction db (fun () ->
               ignore (search db "tea");
               transaction db (fun () -> ignore (Quest.log_effort db (List.hd ids) 1.)));
           is_armed := false
         with Timeout -> incr interrupted);
        timer 0.;
        is_armed := false;
        (* Whatever was interrupted, the next write finds the connection as it should be. *)
        ignore (Quest.log_effort db (List.hd ids) 1.)
      done);
  check "often enough" (!interrupted > 10);
  close db

(** Answers every request on a port of its own with 200 while [run] works with that port; calls
    [before_reply] each time. *)
let with_receiver ~before_reply run =
  let socket = Unix.socket PF_INET SOCK_STREAM 0 in
  Unix.bind socket (ADDR_INET (Unix.inet_addr_loopback, 0));
  Unix.listen socket 64;
  let port = match Unix.getsockname socket with ADDR_INET (_, port) -> port | _ -> 0 in
  let is_over = Atomic.make false in
  let serve () =
    let request = Bytes.create 65536 and reply = "HTTP/1.1 200 OK\r\ncontent-length: 0\r\n\r\n" in
    while not (Atomic.get is_over) do
      match Unix.select [ socket ] [] [] 0.05 with
      | [], _, _ -> ()
      | _ ->
          let client, _ = Unix.accept socket in
          (try
             ignore (Unix.read client request 0 (Bytes.length request));
             before_reply ();
             ignore (Unix.write_substring client reply 0 (String.length reply))
           with Unix.Unix_error _ -> ());
          Unix.close client
    done
  in
  (* Signals are for the domain that has something to interrupt. *)
  let mask = Unix.sigprocmask SIG_BLOCK [ Sys.sigusr1 ] in
  let collect () =
    while not (Atomic.get is_over) do
      Gc.minor ()
    done
  in
  let helpers = [ Domain.spawn serve; Domain.spawn collect ] in
  ignore (Unix.sigprocmask SIG_SETMASK mask);
  Fun.protect
    (fun () -> run port)
    ~finally:(fun () ->
      Atomic.set is_over true;
      List.iter Domain.join helpers;
      Unix.close socket)

(* With something that the garbage collector moves. *)
exception Stopped of string

let%test_unit "a signal handler may raise while answers come in [budget 5s: many deliveries]" =
  let interrupted = ref 0 and is_armed = Atomic.make false in
  let before_reply () =
    if Atomic.exchange is_armed false then Unix.kill (Unix.getpid ()) Sys.sigusr1
  in
  let before =
    Sys.signal Sys.sigusr1 (Signal_handle (fun _ -> raise (Stopped (String.make 40 'x'))))
  in
  Fun.protect
    ~finally:(fun () -> Sys.set_signal Sys.sigusr1 before)
    (fun () ->
      with_receiver ~before_reply (fun port ->
          for _ = 1 to 40 do
            with_db (fun db ->
                for n = 1 to 20 do
                  ignore (Hook.add db ~min_gap:0. (Printf.sprintf "http://127.0.0.1:%d/%d" port n))
                done;
                ignore (Rumor.capture db "Tea is out");
                Atomic.set is_armed true;
                (try ignore (Hook.tick db ())
                 with Stopped text ->
                   check "the exception is whole" (text = String.make 40 'x');
                   incr interrupted);
                ignore (Rumor.capture db "Milk is out"))
          done));
  check "often enough" (!interrupted > 20)

let%test_unit "nothing takes a caller's timeout for an answer [budget 10s: thousands of timeouts]" =
  (* Defined in a function, it has no module in its name. *)
  let exception Timeout in
  let folder = Filename.temp_dir "questlog-library" "" in
  let path = Filename.concat folder "work.db" in
  let db = open_ path in
  for n = 1 to 100 do
    ignore
      (Quest.create db ~due_at:(Unix.time () *. 1000.) ~objective:"Hot" (Printf.sprintf "Tea %d" n))
  done;
  (* Alone, so that it is read as a file that nobody writes. *)
  close db;
  let reads db =
    let tool name input () = ignore (call_tool db ~name input) in
    [
      ("search", fun () -> ignore (search db "tea"));
      ("list", fun () -> ignore (Quest.list db All));
      ("search_questlog", tool "search_questlog" {|{"query":"tea"}|});
      ("review_questlog", tool "review_questlog" {|{"view":"quests.available"}|});
      ("due", tool "due" {|{"within":"2d"}|});
      ( "shape_work",
        tool "shape_work"
          {|{"action":"create_quest","quest":{"title":"Milk","objective":"Buy","dueAt":"tomorrow"}}|}
      );
    ]
  in
  let snapshot () = with_snapshot path (fun db -> ignore (Quest.list db All)) in
  let is_armed = ref false and was_raised = ref false in
  let raise_once _ =
    if !is_armed then (
      is_armed := false;
      was_raised := true;
      raise Timeout)
  in
  let timer after =
    ignore
      (Unix.setitimer ITIMER_REAL { it_interval = 0.; it_value = after }
        : Unix.interval_timer_status)
  in
  let before = Sys.signal Sys.sigalrm (Signal_handle raise_once) in
  let probe (name, call) =
    let start = Unix.gettimeofday () in
    for _ = 1 to 5 do
      call ()
    done;
    let usual = (Unix.gettimeofday () -. start) /. 5. in
    let swallowed = ref 0 and interrupted = ref 0 and latest = Unix.gettimeofday () +. 1. in
    while !interrupted < 150 && Unix.gettimeofday () < latest do
      was_raised := false;
      (try
         is_armed := true;
         timer (0.00001 +. Random.float usual);
         call ();
         is_armed := false;
         if !was_raised then incr swallowed
       with Timeout -> incr interrupted);
      is_armed := false;
      timer 0.
    done;
    check (name ^ " is interrupted often enough") (!interrupted + !swallowed > 5);
    if !swallowed > 0 then Some (Printf.sprintf "%s: %d" name !swallowed) else None
  in
  let swallowed =
    Fun.protect
      ~finally:(fun () ->
        timer 0.;
        Sys.set_signal Sys.sigalrm before)
      (fun () ->
        let first = probe ("with_snapshot", snapshot) in
        with_db (fun db ->
            for n = 1 to 100 do
              ignore
                (Quest.create db
                   ~due_at:(Unix.time () *. 1000.)
                   ~objective:"Hot" (Printf.sprintf "Tea %d" n))
            done;
            List.filter_map Fun.id (first :: List.map probe (reads db))))
  in
  Array.iter (fun name -> Sys.remove (Filename.concat folder name)) (Sys.readdir folder);
  Sys.rmdir folder;
  check ("swallowed by " ^ String.concat ", " swallowed) (swallowed = [])

let%test_unit "a timeout undoes a write that waits for a lock [budget 3s: a held lock]" =
  let folder = Filename.temp_dir "questlog-library" "" in
  let path = Filename.concat folder "work.db" in
  with_open path (fun db ->
      let kept = quest db "Tea" and other = quest db "Milk" in
      let before = Sys.signal Sys.sigalrm (Signal_handle (fun _ -> raise Timeout)) in
      Fun.protect
        ~finally:(fun () -> Sys.set_signal Sys.sigalrm before)
        (fun () ->
          with_open path (fun holder ->
              let start = Unix.gettimeofday () in
              List.iter
                (fun write ->
                  transaction holder (fun () ->
                      ignore (Quest.log_effort holder kept.id 1.);
                      ignore
                        (Unix.setitimer ITIMER_REAL { it_interval = 0.; it_value = 0.03 }
                          : Unix.interval_timer_status);
                      fails (fun error -> error = Timeout) write))
                [
                  (fun () -> ignore (Quest.log_effort db kept.id 5.));
                  (fun () -> ignore (Rumor.capture db "Milk is out"));
                  (fun () -> add_unlock db ~from_quest:kept.id ~to_quest:other.id ());
                  (fun () ->
                    ignore (call_tool db ~name:"capture_rumor" {|{"title":"Milk is out"}|}));
                ];
              check "it does not wait for the lock" (Unix.gettimeofday () -. start < 2.)));
      check "nothing was written"
        (Rumor.list db = []
        && blockers db other.id = []
        && (Quest.get db kept.id).quest.effort_seconds = 4.));
  Array.iter (fun name -> Sys.remove (Filename.concat folder name)) (Sys.readdir folder);
  Sys.rmdir folder

let%test_unit "a clock may have fractions of milliseconds" =
  with_open ":memory:" (fun db ->
      let now = 1_790_000_000_000.123 in
      ignore (Rumor.capture db ~now "Milk is out");
      let events () = List.length (Hook.tick db ()).events in
      check "found once" (events () = 1 && events () = 0 && events () = 0))

let%test_unit "a database may be closed twice, also within with_open" =
  let db = open_ ":memory:" in
  close db;
  close db;
  with_open ":memory:" close;
  fails (function Error _ -> true | _ -> false) (fun () -> ignore (Rumor.list db))

let%test_unit "a timeout during a rollback is not lost [budget 5s: hundreds of rollbacks]" =
  with_open ":memory:" (fun db ->
      let was_raised = ref false and hit = ref 0 and lost = ref 0 in
      let raise_timeout _ =
        was_raised := true;
        raise Timeout
      in
      let arm after =
        ignore
          (Unix.setitimer ITIMER_REAL { it_interval = 0.; it_value = after }
            : Unix.interval_timer_status)
      in
      let write after () =
        for n = 1 to 100 do
          ignore (Rumor.capture db (Printf.sprintf "Milk %d is out" n))
        done;
        arm after;
        raise Exit
      in
      let before = Sys.signal Sys.sigalrm (Signal_handle raise_timeout) in
      Fun.protect
        ~finally:(fun () -> Sys.set_signal Sys.sigalrm before)
        (fun () ->
          for n = 1 to 400 do
            was_raised := false;
            (* Whatever is still to come arrives during the second [try], at the latest in the sleep. *)
            try
              (try transaction db (write (0.000001 *. float_of_int (1 + (n mod 100)))) with
              | Timeout -> incr hit
              | Exit -> if !was_raised then incr lost);
              arm 0.;
              Unix.sleepf 0.
            with Timeout -> ()
          done);
      check "some hit" (!hit > 0);
      check (Printf.sprintf "%d of %d lost" !lost (!hit + !lost)) (!lost = 0);
      check "all undone" (Rumor.list db = []))
