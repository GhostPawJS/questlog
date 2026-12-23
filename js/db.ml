(** SQLite access through any object shaped like Node's [DatabaseSync]. *)

type t
type statement
type row
type col = int
type param
type outcome

external exec : t -> string -> unit = "exec" [@@mel.send]
external close : t -> unit = "close" [@@mel.send]

(** Rows as arrays take half the time of objects; a stand-in for [DatabaseSync] may not know them. *)
let prepare : t -> string -> statement =
  [%mel.raw
    {js|(db, sql) => {
  const statement = db.prepare(sql);
  statement.setReturnArrays?.(true);
  return statement;
}|js}]

external get : statement -> param array -> row option = "get"
[@@mel.send] [@@mel.variadic] [@@mel.return nullable]

external rows : statement -> param array -> row array = "all" [@@mel.send] [@@mel.variadic]

(** The values of a row in the order of its columns. *)
let values : row -> row = [%mel.raw "row => Array.isArray(row) ? row : Object.values(row)"]

external execute : statement -> param array -> outcome = "run" [@@mel.send] [@@mel.variadic]
external last_rowid : outcome -> int = "lastInsertRowid" [@@mel.get]
external changes : outcome -> int = "changes" [@@mel.get]
external to_number : int -> int = "Number"

(** Whether no transaction is open; an object that cannot tell might have one. *)
let is_idle : t -> bool = [%mel.raw "db => db.isTransaction === false"]

let check db sql = ignore (prepare db sql)

(* {1 Parameters and columns} *)

external of_int : int -> param = "%identity"
external of_real : float -> param = "%identity"
external of_text : string -> param = "%identity"

let no_value : param = [%mel.raw "null"]
let of_text_opt = function Some value -> of_text value | None -> no_value
let of_int_opt = function Some value -> of_int value | None -> no_value
let of_real_opt = function Some value -> of_real value | None -> no_value
let of_bool value = of_int (if value then 1 else 0)
let col index _name : col = index

external int : row -> col -> int = "" [@@mel.get_index]
external real : row -> col -> float = "" [@@mel.get_index]
external text : row -> col -> string = "" [@@mel.get_index]
external int_opt : row -> col -> int option = "" [@@mel.get_index] [@@mel.return nullable]
external real_opt : row -> col -> float option = "" [@@mel.get_index] [@@mel.return nullable]
external text_opt : row -> col -> string option = "" [@@mel.get_index] [@@mel.return nullable]

(* {1 Statements} *)

type 'a weak

external weak : statement -> statement weak = "WeakRef" [@@mel.new]
external deref : statement weak -> statement option = "deref" [@@mel.send] [@@mel.return undefined_to_opt]

(** The prepared statements of a connection. A statement keeps its connection alive, so they are held
    weakly, and for real only while the connection is among those {!in_use}. *)
type cache = {
  known : (string, statement weak) Tbl.t;
  mutable held : (string, statement) Tbl.t option;
}

type caches

let caches : caches = [%mel.raw "new WeakMap()"]

external cache_of : caches -> t -> cache option = "get" [@@mel.send] [@@mel.return undefined_to_opt]
external remember_cache : caches -> t -> cache -> unit = "set" [@@mel.send]

let cache db =
  match cache_of caches db with
  | Some cache -> cache
  | None ->
      let cache = { known = Tbl.create (); held = None } in
      remember_cache caches db cache;
      cache

(** The connections used last. Garbage collection would take their statements, and preparing anew
    costs more than most queries. They are few, and let go after a minute or two without a call, so
    that a connection which nobody closes is collected in the end. *)
let in_use : cache list ref = ref []

let was_used = ref false

(** Runs [work] in a minute, unless the process ends before that. *)
let in_a_minute : (unit -> unit) -> unit =
  [%mel.raw "work => { setTimeout(work, 60_000).unref?.(); }"]

let rec let_go () =
  if !was_used then (
    was_used := false;
    in_a_minute let_go)
  else (
    List.iter (fun cache -> cache.held <- None) !in_use;
    in_use := [])

let held cache =
  was_used := true;
  match cache.held with
  | Some held -> held
  | None ->
      let held = Tbl.create () in
      if List.is_empty !in_use then in_a_minute let_go;
      cache.held <- Some held;
      List.iteri (fun at other -> if at >= 3 then other.held <- None) !in_use;
      in_use := cache :: Slice.take 3 !in_use;
      held

let compile cache db sql =
  let statement = prepare db sql in
  Tbl.set cache.known sql (weak statement);
  Tbl.set (held cache) sql statement;
  statement

let statement cache db sql =
  let held = held cache in
  match Tbl.find held sql with
  | Some statement -> statement
  | None -> (
      match Option.bind (Tbl.find cache.known sql) deref with
      | Some statement ->
          Tbl.set held sql statement;
          statement
      | None -> compile cache db sql)

(** Runs the cached statement, once more freshly prepared if its connection was reopened. *)
let with_statement db sql params use =
  let cache = cache db and params = Array.of_list params in
  try use (statement cache db sql) params
  with error ->
    if Text.contains (Fault.message error) "finalized" then use (compile cache db sql) params
    else Fault.rethrow error

let one db sql params read =
  match with_statement db sql params get with Some row -> Some (read (values row)) | None -> None

let all db sql params read =
  let rows = with_statement db sql params rows in
  let rec collect index list =
    if index = Array.length rows then list
    else collect (index + 1) (read (values (Array.unsafe_get rows index)) :: list)
  in
  List.rev (collect 0 [])

let iter db sql params visit = Array.iter (fun row -> visit (values row)) (with_statement db sql params rows)
let run db sql params = ignore (with_statement db sql params execute)
let insert db sql params = to_number (last_rowid (with_statement db sql params execute))
let change db sql params = to_number (changes (with_statement db sql params execute))

(* {1 Transactions} *)

type depths

let depths : depths = [%mel.raw "new WeakMap()"]

external depth_of : depths -> t -> int option = "get" [@@mel.send] [@@mel.return undefined_to_opt]
external set_depth : depths -> t -> int -> unit = "set" [@@mel.send]

type patients

let patients : patients = [%mel.raw "new WeakSet()"]

external is_among : patients -> t -> bool = "has" [@@mel.send]
external add_to : patients -> t -> unit = "add" [@@mel.send]

(** Has write transactions wait for other processes; for connections that questlog opened itself. *)
let be_patient db = add_to patients db

let is_patient db = is_among patients db

(** Commits when [body] answers [true], else rolls back, as any exception does; nested calls use
    savepoints. *)
let attempt db body =
  let depth = Option.value (depth_of depths db) ~default:0 in
  let savepoint = "questlog_" ^ string_of_int depth in
  let undo () =
    if depth = 0 then exec db "ROLLBACK"
    else (
      exec db ("ROLLBACK TO SAVEPOINT " ^ savepoint);
      exec db ("RELEASE SAVEPOINT " ^ savepoint))
  in
  if depth > 0 then exec db ("SAVEPOINT " ^ savepoint)
  else if is_patient db then Patience.run (exec db) "BEGIN IMMEDIATE"
  else exec db "BEGIN IMMEDIATE";
  set_depth depths db (depth + 1);
  match
    let keep = body () in
    if keep then exec db (if depth = 0 then "COMMIT" else "RELEASE SAVEPOINT " ^ savepoint)
    else undo ();
    keep
  with
  | keep ->
      set_depth depths db depth;
      keep
  | exception error ->
      (try undo () with _ -> ());
      set_depth depths db depth;
      Fault.rethrow error

let transaction db body =
  let result = ref None in
  ignore
    (attempt db (fun () ->
         result := Some (body ());
         true));
  Option.get !result

(** Runs [body] so that it takes effect completely or not at all, also where the caller has a
    transaction of its own open. *)
let atomically db body =
  if Option.value (depth_of depths db) ~default:0 > 0 || is_idle db then transaction db body
  else (
    exec db "SAVEPOINT questlog_0";
    match body () with
    | result ->
        exec db "RELEASE SAVEPOINT questlog_0";
        result
    | exception error ->
        (try exec db "ROLLBACK TO SAVEPOINT questlog_0; RELEASE SAVEPOINT questlog_0" with _ -> ());
        Fault.rethrow error)

(* {1 Opening} — command line and MCP server only. *)

let sqlite_open : string -> bool -> t =
  [%mel.raw
    {|(path, readOnly) => {
	const original = process.emitWarning;
	process.emitWarning = (warning, ...rest) => {
		const type = typeof rest[0] === 'object' ? rest[0]?.type : (rest[0] ?? warning?.name);
		const message = warning?.message ?? warning;
		if (type === 'ExperimentalWarning' && message.startsWith('SQLite is an experimental feature')) return;
		Reflect.apply(original, process, [warning, ...rest]);
	};
	let sqlite;
	try {
		sqlite = process.getBuiltinModule('node:sqlite');
	} finally {
		process.emitWarning = original;
	}
	return new sqlite.DatabaseSync(path, { readOnly });
}|}]

let file_url : string -> string = [%mel.raw "path => process.getBuiltinModule('node:url').pathToFileURL(path).href"]
let open_write path = sqlite_open path false
let open_read path = sqlite_open path true

(** Reads without locks or sidecar files; the file must not change meanwhile. *)
let open_immutable path = sqlite_open (file_url path ^ "?immutable=1") true
