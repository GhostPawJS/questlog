(** What the suites share: a database in memory and generators for titles that resemble each other.
*)

open Questlog_engine
module Gen = Hunt.Prop.Gen
module Print = Hunt.Prop.Print

let hour = 3_600_000.
let day = 24. *. hour
let start = 1_780_000_000_000.

let fresh () =
  let db = Db.open_write Opening.memory in
  Schema.install db;
  db

let with_db run =
  let db = fresh () in
  Fun.protect ~finally:(fun () -> Db.close db) (fun () -> run db)

let count db sql = Option.get (Db.one db ("SELECT " ^ sql ^ " AS n") [] (fun row -> Db.int row 0))

(* Few words, so that titles collide; some are not ASCII. *)
let vocabulary =
  [|
    "ship";
    "ships";
    "release";
    "releases";
    "notes";
    "review";
    "the";
    "docs:";
    "ops:";
    "Karo";
    "team";
    "Müller";
    "café";
    "日本";
    "naïve";
    "a";
    "x1";
    "42";
    "🙂";
    "O'Neil";
    "e-mail";
    "ZÜRICH";
    "İstanbul";
  |]

let word = Gen.oneof_array vocabulary
let words low high = Gen.(map (String.concat " ") (list_size (int_range low high) word))
let title = words 1 7

let draft ?(tags = []) ?(rewards = []) ?due_at ?not_before_at title : Work.draft =
  {
    title;
    objective = "Do it";
    created_at = None;
    questline_id = None;
    source_rumor_id = None;
    spawned_by_quest_id = None;
    spawned_from_repeatable_id = None;
    spawned_for_at = None;
    estimate_seconds = None;
    not_before_at;
    due_at;
    scheduled_start_at = None;
    scheduled_end_at = None;
    all_day = false;
    tags;
    rewards;
  }

let add ?(now = start) ?tags ?due_at db title = (Work.create db (draft ?tags ?due_at title) ~now).id

let repeat ?tz ?due_offset db ~rrule ~anchor_at title =
  (Repeatable.create db
     {
       new_title = title;
       new_objective = "Again";
       new_questline_id = None;
       new_tz = tz;
       new_rrule = rrule;
       new_anchor_at = anchor_at;
       new_not_before_offset = None;
       new_due_offset = due_offset;
       new_start_offset = None;
       new_end_offset = None;
       new_all_day = false;
       new_estimate = None;
       tags = [];
       rewards = [];
     }
     ~now:start)
    .id

let collate a b = Text.compare_keys (Text.sort_key a) (Text.sort_key b)

let zones =
  [
    "Europe/Berlin";
    "America/New_York";
    "America/Sao_Paulo";
    "Australia/Lord_Howe";
    "Asia/Kolkata";
    "Pacific/Apia";
    "Africa/Casablanca";
    "UTC";
  ]
