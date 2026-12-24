(* The native connection, used in ways that would crash C code. *)

open Questlog_engine

let refused run = match run () with _ -> "" | exception error -> Fault.message error

let%test_unit "a closed connection refuses everything" =
  let db = Sample.fresh () in
  Db.close db;
  let is_closed name run = Hunt.Unit.check name (refused run = "database is not open") in
  is_closed "close" (fun () -> Db.close db);
  is_closed "exec" (fun () -> Db.exec db "SELECT 1");
  is_closed "run" (fun () -> Db.run db "SELECT 1" []);
  is_closed "transaction" (fun () -> Db.transaction db ignore);
  is_closed "search" (fun () -> ignore (Search.run db "tea" ~raw:false ~now:Sample.start))

let%test_unit "a connection cannot be closed while its rows are read" =
  Sample.with_db (fun db ->
      List.iter (fun title -> ignore (Sample.add db title)) [ "tea"; "coffee" ];
      let seen = ref 0 in
      let message =
        refused (fun () ->
            Db.iter db "SELECT id FROM quests" [] (fun _ ->
                incr seen;
                Db.close db))
      in
      Hunt.Unit.check "refused" (message = "database is in use" && !seen = 1);
      Hunt.Unit.check "still open" (Sample.count db "(SELECT COUNT(*) FROM quests)" = 2))

let c_id = Db.col 0 "id"

let%test_unit "a query may run inside itself" =
  Sample.with_db (fun db ->
      List.iter (fun title -> ignore (Sample.add db title)) [ "tea"; "coffee"; "water" ];
      let ids () = Db.all db "SELECT id FROM quests ORDER BY id" [] (fun row -> Db.int row c_id) in
      let nested =
        Db.all db "SELECT id FROM quests ORDER BY id" [] (fun row -> (Db.int row c_id, ids ()))
      in
      Hunt.Unit.check "all" (nested = List.map (fun id -> (id, [ 1; 2; 3 ])) [ 1; 2; 3 ]))

let%test "integers beyond OCaml's saturate" =
  Sample.with_db (fun db ->
      Sample.count db "9223372036854775807" = max_int
      && Sample.count db "-9223372036854775807" = min_int)

let%test_unit "a full database is an error and leaves nothing behind" =
  Sample.with_db (fun db ->
      ignore (Sample.add db "tea");
      let pages =
        Option.get
          (Db.one db "PRAGMA page_count" [] (fun row -> Db.int row (Db.col 0 "page_count")))
      in
      Db.exec db (Printf.sprintf "PRAGMA max_page_count=%d" (pages + 5));
      let message =
        refused (fun () ->
            Db.transaction db (fun () ->
                for i = 1 to 500 do
                  ignore (Sample.add db (Printf.sprintf "quest number %d" i))
                done))
      in
      Hunt.Unit.check message (Text.contains message "full");
      Hunt.Unit.check "one quest" (Sample.count db "(SELECT COUNT(*) FROM quests)" = 1))

let%test_unit "a timeout during a rollback is not lost, and all is undone" =
  let exception Timeout in
  let is_idle = ref true and was_interrupted = ref false in
  let exec = function
    | "BEGIN IMMEDIATE" -> is_idle := false
    | "ROLLBACK" when not !was_interrupted ->
        was_interrupted := true;
        raise Timeout
    | _ -> is_idle := true
  in
  match
    Nesting.attempt ~exec
      ~is_idle:(fun () -> !is_idle)
      ~is_patient:false ~depth:0 ~set_depth:ignore
      (fun () -> raise Exit)
  with
  | (_ : bool) | (exception Exit) -> Hunt.Unit.check "the timeout is lost" false
  | exception Timeout -> Hunt.Unit.check "undone" !is_idle

let%test_unit "after SQLite has ended a transaction, nothing more is stored" =
  Sample.with_db (fun db ->
      (* A full disk, for one, ends all of it at once. The trigger does the same. *)
      Db.exec db
        "CREATE TABLE items(x); CREATE TRIGGER full BEFORE INSERT ON items WHEN NEW.x = 2 BEGIN SELECT \
         RAISE(ROLLBACK, 'disk is full'); END";
      let insert x = Db.run db (Printf.sprintf "INSERT INTO items VALUES (%d)" x) [] in
      let nested x = Db.transaction db (fun () -> insert x) in
      let check name store =
        let store x = ignore (refused (fun () -> store x)) in
        let message = refused (fun () -> Db.transaction db (fun () -> List.iter store [ 1; 2; 3 ])) in
        Hunt.Unit.check (name ^ " refused") (message <> "");
        Hunt.Unit.check name (Sample.count db "(SELECT COUNT(*) FROM items)" = 0)
      in
      check "nested" nested)

let%test_unit "a damaged search index is an error, not an empty result" =
  Sample.with_db (fun db ->
      List.iter (fun title -> ignore (Sample.add db title)) [ "tea is hot"; "coffee is black" ];
      Db.exec db "UPDATE quests_fts_data SET block = x'0011' WHERE id > 10";
      let message = refused (fun () -> ignore (Search.run db "tea" ~raw:false ~now:Sample.start)) in
      Hunt.Unit.check message (message <> ""))

(* {1 Plans} *)

(** How SQLite goes about every statement that [work] runs. *)
let plans work =
  Sample.with_db (fun db ->
      Hashtbl.reset db.statements;
      work db;
      let statements = Hashtbl.fold (fun sql _ all -> sql :: all) db.statements [] in
      List.concat_map
        (fun sql ->
          let detail = Db.col 3 "detail" in
          Db.all db ("EXPLAIN QUERY PLAN " ^ sql) [] (fun row -> (Db.text row detail, sql)))
        (List.filter
           (fun sql ->
             (* For a new row SQLite also lists checks that it makes only when a key is in doubt. *)
             Text.starts_with sql "SELECT" || Text.starts_with sql "UPDATE")
           statements))

let scans (step, _) = Text.starts_with step "SCAN" && not (Text.contains step "SCAN CONSTANT ROW")
let now = Sample.start

let never_scans name ?(allowed = []) work =
  let bad =
    List.filter
      (fun plan -> scans plan && not (List.exists (Text.contains (fst plan)) allowed))
      (plans work)
  in
  Hunt.Unit.check
    (name ^ ": " ^ String.concat "; " (List.map (fun (step, sql) -> step ^ " in " ^ sql) bad))
    (bad = [])

let uses index work =
  Hunt.Unit.check
    (index ^ ": " ^ String.concat "; " (List.map fst (plans work)))
    (List.exists (fun (step, _) -> Text.contains step index) (plans work))

let%test_unit "what concerns one quest reads no table from end to end" =
  let quest db = Sample.add db ~tags:[ "red" ] "Work" in
  never_scans "create" (fun db -> ignore (quest db));
  never_scans "detail" (fun db -> ignore (Detail.get db (quest db) ~now));
  never_scans "finish" (fun db -> ignore (Quest.finish db (quest db) "Done" ~now));
  never_scans "tags" (fun db -> Tag.add db (quest db) [ "blue" ] ~now);
  never_scans "reward" (fun db ->
      let draft : Reward.draft =
        { new_kind = "xp"; new_name = "x"; new_description = None; new_quantity = None }
      in
      ignore (Reward.add db (quest db) draft ~now));
  never_scans "delete" (fun db -> Quest.delete db (quest db) ~now);
  (* The recursion walks its own few rows. *)
  never_scans "unlock" ~allowed:[ "reached"; "ROWS" ] (fun db ->
      let a = quest db in
      Unlock.add db ~from_quest:a ~to_quest:(quest db) ~now;
      ignore (Unlock.blockers db a));
  never_scans "rumor" (fun db ->
      ignore (Rumor.dismiss db (Rumor.capture db "Heard" None ~now).id ~now));
  never_scans "search" ~allowed:[ "_fts VIRTUAL TABLE" ] (fun db ->
      ignore (Search.run db "tea" ~raw:false ~now))

let list view ?(filter = Detail.everything) db =
  ignore (Sample.add db ~tags:[ "red" ] ~due_at:now "Work");
  ignore (Detail.list db view filter ~now)

let%test_unit "views use the indexes made for them [budget 500ms: fourteen databases]" =
  uses "idx_quests_not_before_at" (list Deferred);
  uses "idx_quests_scheduled_window" (list (Scheduled (now, now)));
  uses "idx_quests_questline_id" (list ~filter:{ Detail.everything with questline_id = Some 1 } All);
  uses "idx_quest_tags_tag_id" (list ~filter:{ Detail.everything with tag_names = [ "red" ] } All);
  uses "idx_quests_due_selection" (fun db -> ignore (Due.select db Due.nothing_asked ~now));
  uses "idx_questlines_due_selection" (fun db -> ignore (Due.select db Due.nothing_asked ~now));
  uses "idx_quests_repeatable_anchor" (fun db ->
      ignore (Sample.repeat db ~rrule:"FREQ=DAILY" ~anchor_at:now "Water");
      ignore (Repeatable.due db ~now));
  uses "idx_quest_unlocks_to_quest_id" (list Blocked)
