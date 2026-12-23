(* The native side of parity/speed.mjs: runs one named operation per line of input, [name number],
   on the database its argument names, and answers with its CPU and wall time in milliseconds. *)
open Questlog_engine

let request =
  {|{"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"search_questlog","arguments":{"query":"jasmine tea"},"_meta":{"io.modelcontextprotocol/protocolVersion":"2026-07-28","io.modelcontextprotocol/clientCapabilities":{}}}}|}

let quest ?(tags = []) title =
  Decode.quest
    (Json.record
       [
         ("title", Json.text title);
         ("objective", Json.text ("Review release notes for " ^ title));
         ("tags", Json.list Json.text tags);
       ])

let operations path db =
  let now = Clock.now in
  let view view _ = ignore (Detail.list db view Detail.everything ~now:(now ())) in
  let search query _ = ignore (Search.run db query ~raw:false ~now:(now ())) in
  let tool name input _ = ignore (Session.call_on db name (Json.parse input)) in
  let detail db id = ignore (Detail.get db id ~now:(now ())) in
  let other = Db.open_write path in
  Db.exec other "PRAGMA synchronous=OFF";
  let server = Mcp.questlog () in
  [
    ("createQuest", fun i -> ignore (Work.create db (quest (Printf.sprintf "project %d" i)) ~now:(now ())));
    ( "createQuest with tags",
      fun i -> ignore (Work.create db (quest ~tags:[ "work"; "deep"; "ops" ] (Printf.sprintf "tagged %d" i)) ~now:(now ())) );
    ("startQuest", fun i -> ignore (Quest.start db (1003 + (10 * i)) ~now:(now ())));
    ("finishQuest", fun i -> ignore (Quest.finish db (2003 + (10 * i)) "Done" ~now:(now ())));
    ("tagQuest", fun i -> Tag.add db (3003 + (10 * i)) [ "late" ] ~now:(now ()));
    ("addUnlock", fun i -> Unlock.add db ~from_quest:(4003 + (10 * i)) ~to_quest:(4006 + (10 * i)) ~now:(now ()));
    ("captureRumor", fun i -> ignore (Rumor.capture db (Printf.sprintf "Rumor %d" i) None ~now:(now ())));
    ("searchQuestlog, common", search "planning");
    ("searchQuestlog, one hit", search {|"project 4242"|});
    ("getQuestDetail", fun i -> detail db (77 + i));
    ("listActiveQuests", view Active);
    ("listAvailableQuests", view Available);
    ("listBlockedQuests", view Blocked);
    ("listDeferredQuests", view Deferred);
    ("listOverdueQuests", view Overdue);
    ("listDueSoonQuests", fun i -> view (Due_within (now () +. 86_400_000.)) i);
    ("listInProgressQuests", view In_progress);
    ("listResolvedQuests", view Resolved);
    ("listScheduledForDay", fun i -> view (Scheduled (now (), now () +. 86_400_000.)) i);
    ( "listActiveQuests, one tag",
      fun _ -> ignore (Detail.list db Active { Detail.everything with tag_names = [ "rare" ] } ~now:(now ())) );
    ("getQuestlineDetail", fun _ -> ignore (Questline.detail db 7 ~now:(now ())));
    ("listQuestlines", fun _ -> ignore (Questline.list db ~now:(now ())));
    ("listRumors", fun _ -> ignore (Rumor.list db));
    ("listDueRepeatableQuestAnchors", fun _ -> ignore (Repeatable.due db ~now:(now ())));
    ("spawnDueRepeatableQuests", fun _ -> ignore (Repeatable.spawn db ~now:(now ())));
    ("review quests.open", tool "review_questlog" {|{"view":"quests.open","limit":20}|});
    ("review quests.available", tool "review_questlog" {|{"view":"quests.available","limit":20}|});
    ("review duplicates", tool "review_questlog" {|{"view":"quests.duplicates","limit":20}|});
    ("search_questlog", tool "search_questlog" {|{"query":"jasmine tea"}|});
    ("inspect_questlog_item", tool "inspect_questlog_item" {|{"target":{"kind":"quest","id":77}}|});
    ("due", tool "due" {|{"within":"7d","limit":20}|});
    ("due, claimed", tool "due" {|{"within":"7d","limit":5,"claim":"bot"}|});
    ( "tick",
      fun _ -> ignore (Tick.start db ~dry_run:false ~consumer:None ~within:None ~now:(now ())) );
    ("tick, dry run", fun _ -> ignore (Tick.start db ~dry_run:true ~consumer:None ~within:None ~now:(now ())));
    ( "MCP tools/call",
      fun _ ->
        match Mcp.handle server (Json.parse request) with
        | Call { tool; input; finish; _ } ->
            let result, is_error = Session.call_on db tool input in
            ignore (Json.print (finish result ~is_error))
        | _ -> failwith "the request was not understood" );
    ( "new connection, detail",
      fun _ ->
        let fresh = Db.open_write path in
        detail fresh 5;
        Db.close fresh );
    ( "foreign write, detail",
      fun i ->
        Db.exec other (Printf.sprintf "UPDATE quests SET effort_seconds = %d WHERE id = 9" i);
        detail db 5 );
    ("initQuestlogTables", fun _ -> Schema.ensure db);
  ]

let () =
  let db = Db.open_write Sys.argv.(1) in
  (* Not waiting for the disk leaves its moods out. *)
  Db.exec db "PRAGMA journal_mode=WAL; PRAGMA synchronous=OFF";
  let operations = operations Sys.argv.(1) db in
  try
    while true do
      let line = input_line stdin in
      let at = String.rindex line ' ' in
      let run = List.assoc (String.sub line 0 at) operations in
      let number = int_of_string (String.sub line (at + 1) (String.length line - at - 1)) in
      let cpu = Sys.time () and wall = Unix.gettimeofday () in
      run number;
      let wall = Unix.gettimeofday () -. wall in
      Printf.printf "%f %f\n%!" ((Sys.time () -. cpu) *. 1000.) (wall *. 1000.)
    done
  with End_of_file -> Db.close db
