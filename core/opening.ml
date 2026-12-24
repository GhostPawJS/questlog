(** How the CLI and the MCP server open a questlog database file. *)

exception Refused of { message : string; exit : int }

let refuse exit message = raise (Refused { message; exit })
let memory = ":memory:"

let default_path () =
  match Host.env "GHOSTPAW_QUESTLOG_DB" with
  | Some path when path <> "" -> path
  | _ -> Host.join (Host.home ()) ".ghostpaw/questlog.db"

let resolve = function Some path -> path | None -> default_path ()
let c_version = Db.col 0 "schema_version"

let schema_version db =
  Option.value ~default:0 (Db.one db "PRAGMA schema_version" [] (fun row -> Db.int row c_version))

let close db = if Db.is_open db then Db.close db

let closing db run =
  match run db with
  | value ->
      close db;
      value
  | exception error -> Fault.rethrow (Nesting.insist 100 (fun () -> close db) error)

(* {1 Reading} *)

exception No_schema_yet

let check_schema db ~may_wait =
  match
    Db.check db
      "SELECT repeatable_quests.tz, hook_targets.headers FROM quests, rumors, questlines, \
       repeatable_quests, quest_unlocks, quest_rewards, repeatable_quest_rewards, tags, \
       quest_tags, repeatable_quest_tags, quests_fts, rumors_fts, hook_targets, hook_events, \
       hook_assignments, hook_deliveries, hook_settings, due_claims LIMIT 0"
  with
  | () -> ()
  | exception error ->
      let message = Fault.message error in
      if Text.contains message "no such table" || Text.contains message "no such column" then
        if may_wait && schema_version db = 0 then raise No_schema_yet
        else
          refuse 1
            (message
           ^ "; database schema needs an upgrade; run ghostpaw-questlog migrate (questlog migrate)."
            )
      else Fault.rethrow error

let has_sidecar path = Host.exists (path ^ "-wal") || Host.exists (path ^ "-journal")
let attempts = 20

(** How often a file without any schema is looked at again, a millisecond apart: its creator may be
    about to add it. That takes a slow disk a while, but then there is a WAL to tell. *)
let creation_attempts = 100

let writing_attempts = 4000

(** How often to look for the index of a WAL. Its writer needs an instant to add it, but a busy
    machine may suspend that writer just then; a WAL that was left behind never gets one. *)
let index_attempts = 1000

(** Whether a writer took its WAL away while the file was being opened. Making another needs leave
    to write in the folder, which a reader may not have. *)
let lost_sidecar error = match Fault.storage error with 8 | 14 -> true | _ -> false

(** A WAL without its index. It is normal for a moment while a writer opens or closes the file. *)
let rec lacks_index path left =
  Host.exists (path ^ "-wal")
  && (not (Host.exists (path ^ "-shm")))
  && (left = 0
     ||
     (Clock.pause ();
      lacks_index path (left - 1)))

(** Runs [run] on a consistent read-only view.

    A live WAL is read under a pinned snapshot. Otherwise the file is opened immutable, which takes
    no locks at all; the result only counts if the file did not change meanwhile. Neither creates
    sidecar files, unless a writer removes its own in the moment before they are opened. *)
let read path run =
  if not (Host.exists path) then
    refuse 3 ("Database not found: " ^ path ^ " (it is created by the first write)");
  let path = Host.real_path path in
  let rec attempt left waited =
    let may_wait = waited < if has_sidecar path then writing_attempts else creation_attempts in
    match look left may_wait with
    | Some value -> value
    | None ->
        Clock.pause ();
        attempt (left - 1) waited
    | exception No_schema_yet ->
        Clock.pause ();
        attempt left (waited + 1)
    (* SQLite has waited already, unless a writer was just turning the file into a WAL database. *)
    | exception error when left > 0 && Fault.is_busy error -> attempt 0 waited
  (* [None] when a writer interfered and there are attempts left. *)
  and look left may_wait =
    if has_sidecar path then (
      if lacks_index path index_attempts then
        Fault.other
          "Database WAL index is unavailable; open the database for writing to recover it.";
      match
        closing (Db.open_read path) (fun db ->
            Db.exec db
              ("PRAGMA busy_timeout=" ^ Patience.timeout
             ^ "; BEGIN; SELECT rootpage FROM sqlite_master LIMIT 1");
            check_schema db ~may_wait;
            run db)
      with
      | value -> Some value
      | exception error when left > 0 && lost_sidecar error -> None)
    else
      let before = Host.fingerprint path in
      let outcome =
        match
          closing (Db.open_immutable path) (fun db ->
              check_schema db ~may_wait;
              run db)
        with
        | value -> Ok value
        | exception error when Fault.is_own error -> Error error
      in
      if has_sidecar path || Host.fingerprint path <> before then
        if left > 0 then None
        else Fault.other "Database changed while opening a read snapshot; retry the read."
      else match outcome with Ok value -> Some value | Error error -> Fault.rethrow error
  in
  attempt attempts 0

(* {1 Writing} *)

let create_file path =
  let directory = Host.dirname path in
  (match Host.make_directory directory with
  | None -> ()
  | Some code ->
      let reason =
        match code with
        | "ENOTDIR" | "EEXIST" -> "a path component is not a directory"
        | "EACCES" | "EPERM" -> "permission denied"
        | "EROFS" -> "read-only file system"
        | code -> code
      in
      refuse 2 ("Cannot create database directory " ^ directory ^ ": " ^ reason));
  Host.create_private path

(** Processes that turn a new file into a WAL database at the same time would deadlock, so SQLite
    refuses all but one at once, without honoring the timeout. The others try again. *)
let use_wal db =
  Patience.run (Db.exec db) "PRAGMA journal_mode=WAL";
  (* The triggers give every insert an undo journal, which would go through a file. *)
  Db.exec db "PRAGMA temp_store=MEMORY"

type upgrade = { before : int; after : int }

(** Opens for writing, creating or upgrading the schema first. *)
let create path =
  if path <> memory then create_file path;
  let db = Db.open_write path in
  Db.be_patient db;
  match
    use_wal db;
    if Schema.is_current db then (
      let version = schema_version db in
      (* That nobody else lets go of the file is an error here, and not one of the work to come. *)
      Db.transaction db ignore;
      { before = version; after = version })
    else
      Db.transaction db (fun () ->
          let before = schema_version db in
          Schema.ensure db;
          { before; after = schema_version db })
  with
  | upgrade -> (db, upgrade)
  | exception error -> Fault.rethrow (Nesting.insist 100 (fun () -> close db) error)

(** Like {!create}, and tells the user about an upgrade. *)
let open_write path =
  let db, upgrade = create path in
  if upgrade.before > 0 && upgrade.before <> upgrade.after then
    Host.err
      ("Questlog database schema upgraded (" ^ string_of_int upgrade.before ^ " -> "
     ^ string_of_int upgrade.after ^ ").\n");
  (db, upgrade)

(** {!open_write} for a tool; an in-memory database is always private, whatever the tool does. *)
let connect path ~read_only =
  let db, _ = open_write path in
  if read_only then Db.exec db "PRAGMA query_only=ON";
  db

(** Runs [run] with the access a tool needs. *)
let run path ~read_only run =
  if read_only && path <> memory then read path run else closing (connect path ~read_only) run
