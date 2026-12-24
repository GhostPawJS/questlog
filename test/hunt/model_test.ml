(* Work kept in SQLite, against a model that keeps it in lists and answers by looking at everything. *)

open Questlog_engine
open Hunt.Prop

type quest = {
  id : int;
  created : float;
  mutable line : int option;
  mutable started : float option;
  mutable resolved : (float * bool) option;
  mutable effort : float;
  mutable not_before : float option;
  mutable due : float option;
  mutable gone : bool;
  mutable tags : string list;  (** normal forms *)
  mutable needs : int list;
}

type line = { line_id : int; line_due : float option; mutable line_gone : bool }

type world = {
  mutable quests : quest list;
  mutable lines : line list;
  mutable names : (string * string) list;  (** of tags: normal forms, and as first written *)
}

type step =
  | Create of string list * float option * float option * int option
  | Line of float option
  | Start of int
  | Finish of int
  | Abandon of int
  | Effort of int * float
  | Plan of int * float option option * float option option
  | Join of int * int option
  | Delete of int
  | Delete_line of int
  | Tag of int * string list
  | Untag of int * string list
  | Set_tags of int * string list
  | Unlock of int * int
  | Lock of int * int
  | Replace of int * int list

(* {1 The model} *)

exception No

let need condition = if not condition then raise No

let quest world id =
  match List.find_opt (fun q -> q.id = id && not q.gone) world.quests with
  | Some q -> q
  | None -> raise No

let line world id = List.find_opt (fun l -> l.line_id = id && not l.line_gone) world.lines

let normal names =
  List.map Tag.normalize names |> List.filter (( <> ) "") |> List.sort_uniq String.compare

(** The normal forms of [names]; a new tag keeps the name it gets first. *)
let learn world names =
  List.iter
    (fun name ->
      let tag = Tag.normalize name in
      if not (List.mem_assoc tag world.names) then world.names <- (tag, String.trim name) :: world.names)
    names;
  normal names

let rec leads_to world start target =
  start = target
  || List.exists (fun q -> List.mem start q.needs && leads_to world q.id target) world.quests

let unlock world from into =
  let into = quest world into in
  ignore (quest world from);
  need (not (leads_to world into.id from));
  need (not (List.mem from into.needs));
  into.needs <- from :: into.needs

let in_order a b = match (a, b) with Some a, Some b -> a <= b | _ -> true

let change world ~now = function
  | Create (tags, not_before, due, owner) ->
      need (in_order not_before due);
      need (match owner with None -> true | Some id -> Option.is_some (line world id));
      world.quests <-
        {
          id = 1 + List.length world.quests;
          created = now;
          line = owner;
          started = None;
          resolved = None;
          effort = 0.;
          not_before;
          due;
          gone = false;
          tags = learn world tags;
          needs = [];
        }
        :: world.quests
  | Line line_due ->
      world.lines <-
        { line_id = 1 + List.length world.lines; line_due; line_gone = false } :: world.lines
  | Start id ->
      let q = quest world id in
      need (q.started <> None || q.resolved = None);
      if q.started = None then q.started <- Some now
  | Finish id | Abandon id ->
      let q = quest world id in
      need (q.resolved = None)
  | Effort (id, seconds) ->
      let q = quest world id in
      need (seconds > 0.);
      q.effort <- q.effort +. seconds
  | Plan (id, not_before, due) ->
      let q = quest world id in
      let not_before = Option.value not_before ~default:q.not_before in
      let due = Option.value due ~default:q.due in
      need (in_order not_before due);
      q.not_before <- not_before;
      q.due <- due
  | Join (id, owner) ->
      let q = quest world id in
      need (match owner with None -> true | Some id -> Option.is_some (line world id));
      q.line <- owner
  | Delete id -> (quest world id).gone <- true
  | Delete_line id -> (
      match line world id with None -> raise No | Some line -> line.line_gone <- true)
  | Tag (id, names) ->
      let q = quest world id in
      q.tags <- normal (learn world names @ q.tags)
  | Untag (id, names) ->
      let q = quest world id in
      (* As in 0.15.0, blanks within a name count here, unlike everywhere else. *)
      let plain name = Text.lowercase (String.trim name) in
      let names = List.map plain names in
      q.tags <- List.filter (fun tag -> not (List.mem (plain (List.assoc tag world.names)) names)) q.tags
  | Set_tags (id, names) -> let q = quest world id in
      q.tags <- learn world names
  | Unlock (from, into) -> unlock world from into
  | Lock (from, into) ->
      List.iter
        (fun q -> if q.id = into then q.needs <- List.filter (( <> ) from) q.needs)
        world.quests
  | Replace (into, froms) -> (
      let froms = List.sort_uniq Int.compare froms in
      match List.find_opt (fun q -> q.id = into) world.quests with
      | None -> need (froms = [])
      | Some q -> (
          let before = q.needs in
          q.needs <- [];
          try List.iter (fun from -> unlock world from into) froms
          with No ->
            q.needs <- before;
            raise No))

let resolve world ~now = function
  | Finish id -> (quest world id).resolved <- Some (now, true)
  | Abandon id -> (quest world id).resolved <- Some (now, false)
  | _ -> ()

(* {1 The engine} *)

let run db ~now = function
  | Create (tags, not_before_at, due_at, questline_id) ->
      let draft = { (Sample.draft ~tags ?not_before_at ?due_at "Work") with questline_id } in
      ignore (Work.create db draft ~now)
  | Line new_due_at ->
      ignore
        (Questline.create db ~now
           {
             new_title = "Line";
             new_description = None;
             new_starts_at = None;
             new_due_at;
             new_source_rumor_id = None;
           })
  | Start id -> ignore (Quest.start db id ~now)
  | Finish id -> ignore (Quest.finish db id "Done" ~now)
  | Abandon id -> ignore (Quest.abandon db id "No" ~now)
  | Effort (id, seconds) -> ignore (Quest.log_effort db id seconds ~now)
  | Plan (id, new_not_before_at, new_due_at) ->
      ignore
        (Quest.plan db id ~now
           {
             new_not_before_at;
             new_due_at;
             new_start_at = None;
             new_end_at = None;
             new_all_day = None;
             new_estimate_seconds = None;
           })
  | Join (id, line) -> Quest.join db id line ~now
  | Delete id -> Quest.delete db id ~now
  | Delete_line id -> Questline.delete db id ~now
  | Tag (id, names) -> Tag.add db id names ~now
  | Untag (id, names) -> Tag.remove db id names ~now
  | Set_tags (id, names) -> Tag.set db Quest id names ~now
  | Unlock (from_quest, to_quest) -> Unlock.add db ~from_quest ~to_quest ~now
  | Lock (from_quest, to_quest) -> Unlock.remove db ~from_quest ~to_quest ~now
  | Replace (to_quest, quests) -> Unlock.replace db ~to_quest quests ~now

(* {1 What both say} *)

type seen = {
  s_id : int;
  s_state : State.quest;
  s_effort : float;
  s_due : float option;
  s_tags : string list;
  s_needs : int list;
  s_available : bool;
}

let succeeded q = match q.resolved with Some (_, success) -> success | None -> false

let expected world q ~now =
  let effective =
    match (q.due, Option.bind q.line (line world)) with
    | None, Some line -> line.line_due
    | due, _ -> due
  in
  let blocked =
    List.exists
      (fun other -> List.mem other.id q.needs && (not other.gone) && not (succeeded other))
      world.quests
  in
  let deferred = match q.not_before with Some at -> at > now | None -> false in
  let is_open = q.resolved = None in
  let state : State.quest =
    match q.resolved with
    | Some (_, true) -> Done
    | Some _ -> Abandoned
    | None -> if q.started = None then Open else In_progress
  in
  let late limit = match effective with Some due -> limit due | None -> false in
  ( {
      s_id = q.id;
      s_state = state;
      s_effort = q.effort;
      s_due = effective;
      s_tags = q.tags;
      s_needs = List.sort Int.compare q.needs;
      s_available = is_open && (not blocked) && not deferred;
    },
    fun (view : Detail.view) ->
      match view with
      | All -> true
      | Active -> is_open
      | Open -> state = Open
      | In_progress -> state = In_progress
      | Resolved -> not is_open
      | Available -> is_open && (not blocked) && not deferred
      | Blocked -> is_open && blocked
      | Deferred -> is_open && deferred
      | Overdue -> is_open && late (fun due -> due < now)
      | Due_within until -> is_open && late (fun due -> due >= now && due <= until)
      | _ -> false )

let views ~now : Detail.view list =
  [
    All;
    Active;
    Open;
    In_progress;
    Resolved;
    Available;
    Blocked;
    Deferred;
    Overdue;
    Due_within (now +. Sample.day);
  ]

let check_all db world ~now =
  let living = List.filter (fun q -> not q.gone) world.quests in
  let said = List.map (fun q -> (q, expected world q ~now)) living in
  let find filter view = Detail.list db view filter ~now in
  let ids = List.map (fun (d : Detail.t) -> d.quest.id) in
  let seen (d : Detail.t) =
    {
      s_id = d.quest.id;
      s_state = d.state;
      s_effort = d.quest.effort_seconds;
      s_due = d.effective_due_at;
      s_tags = normal d.tag_names;
      s_needs = d.unlocked_by;
      s_available = d.available;
    }
  in
  Hunt.Unit.check "details"
    (List.map seen (find Detail.everything All) = List.map (fun (_, (seen, _)) -> seen) said);
  List.iter
    (fun view ->
      let wanted keep =
        List.filter_map
          (fun (q, (_, is_in)) -> if is_in view && keep q then Some q.id else None)
          said
      in
      Hunt.Unit.check "a view" (ids (find Detail.everything view) = wanted (fun _ -> true));
      Hunt.Unit.check "a view by tag"
        (ids (find { Detail.everything with tag_names = [ " RED" ] } view)
        = wanted (fun q -> List.mem "red" q.tags));
      Hunt.Unit.check "a view by questline"
        (ids (find { Detail.everything with questline_id = Some 1 } view)
        = wanted (fun q -> q.line = Some 1)))
    (views ~now);
  List.iter
    (fun ((line : Questline.t), (stats : Questline.stats)) ->
      let mine view =
        List.length (List.filter (fun (q, (_, is_in)) -> q.line = Some line.id && is_in view) said)
      in
      Hunt.Unit.check "numbers of a questline"
        ([ stats.total; stats.opened; stats.in_progress; stats.available; stats.overdue ]
         = List.map mine Detail.[ All; Open; In_progress; Available; Overdue ]
        && stats.completed + stats.abandoned = mine Resolved))
    (Questline.list db ~now)

let is_sound db =
  Db.exec db "INSERT INTO quests_fts(quests_fts, rank) VALUES ('integrity-check', 0)";
  Db.exec db "INSERT INTO rumors_fts(rumors_fts, rank) VALUES ('integrity-check', 0)";
  Db.all db "PRAGMA foreign_key_check" [] (fun _ -> ()) = []
  && Db.one db "PRAGMA integrity_check" [] (fun row -> Db.text row (Db.col 0 "integrity_check"))
     = Some "ok"

(** Everything there is, to tell whether a refused change left something behind. *)
let stored db =
  Db.all db
    "SELECT name FROM sqlite_schema WHERE type = 'table' AND name NOT LIKE '%_fts%' AND name NOT \
     LIKE 'sqlite%' ORDER BY name"
    [] (fun row -> Db.text row (Db.col 0 "name"))
  |> List.map (fun table ->
      let columns =
        Db.all db
          ("SELECT name FROM pragma_table_info('" ^ table ^ "')")
          []
          (fun row -> "quote(\"" ^ Db.text row (Db.col 0 "name") ^ "\")")
      in
      Db.all db
        ("SELECT " ^ String.concat " || ',' || " columns ^ " AS line FROM " ^ table ^ " ORDER BY 1")
        []
        (fun row -> Db.text row (Db.col 0 "line")))

(* {1 The comparison} *)

let gen_step =
  let open Gen in
  let id = int_range 1 9 in
  let names =
    list_size (int_range 0 3)
      (oneof_list [ "red"; "Red "; "deep blue"; "DEEP  blue"; "Grün"; "grün"; "" ])
  in
  let time =
    map (fun days -> Sample.start +. (float_of_int days *. Sample.day /. 2.)) (int_range (-4) 40)
  in
  let line = option (int_range 1 3) in
  oneof_weighted
    [
      ( 6,
        map3
          (fun tags (a, b) line -> Create (tags, a, b, line))
          names
          (pair (option time) (option time))
          line );
      (1, map (fun due -> Line due) (option time));
      (2, map (fun id -> Start id) id);
      (2, map (fun id -> Finish id) id);
      (1, map (fun id -> Abandon id) id);
      (1, map2 (fun id s -> Effort (id, float_of_int s)) id (int_range (-1) 90));
      (2, map3 (fun id a b -> Plan (id, a, b)) id (option (option time)) (option (option time)));
      (1, map2 (fun id line -> Join (id, line)) id line);
      (1, map (fun id -> Delete id) id);
      (1, map (fun id -> Delete_line id) (int_range 1 3));
      (2, map2 (fun id names -> Tag (id, names)) id names);
      (1, map2 (fun id names -> Untag (id, names)) id names);
      (1, map2 (fun id names -> Set_tags (id, names)) id names);
      (4, map2 (fun a b -> Unlock (a, b)) id id);
      (1, map2 (fun a b -> Lock (a, b)) id id);
      (1, map2 (fun id ids -> Replace (id, ids)) id (list_size (int_range 0 3) id));
    ]

let show_step step =
  let ids = Print.list string_of_int and names = Print.list (Printf.sprintf "%S") in
  let time = function None -> "never" | Some at -> Printf.sprintf "day %g" ((at -. Sample.start) /. Sample.day) in
  let change = function None -> "as it is" | Some at -> time at in
  let line = function None -> "no line" | Some id -> Printf.sprintf "line %d" id in
  match step with
  | Create (tags, from, due, owner) ->
      Printf.sprintf "create %s from %s due %s in %s" (names tags) (time from) (time due) (line owner)
  | Line due -> "new line due " ^ time due
  | Start id -> Printf.sprintf "start %d" id
  | Finish id -> Printf.sprintf "finish %d" id
  | Abandon id -> Printf.sprintf "abandon %d" id
  | Effort (id, seconds) -> Printf.sprintf "%g s on %d" seconds id
  | Plan (id, from, due) -> Printf.sprintf "plan %d from %s due %s" id (change from) (change due)
  | Join (id, owner) -> Printf.sprintf "%d into %s" id (line owner)
  | Delete id -> Printf.sprintf "delete %d" id
  | Delete_line id -> Printf.sprintf "delete line %d" id
  | Tag (id, tags) -> Printf.sprintf "tag %d %s" id (names tags)
  | Untag (id, tags) -> Printf.sprintf "untag %d %s" id (names tags)
  | Set_tags (id, tags) -> Printf.sprintf "tags of %d are %s" id (names tags)
  | Unlock (a, b) -> Printf.sprintf "%d unlocks %d" a b
  | Lock (a, b) -> Printf.sprintf "%d no longer unlocks %d" a b
  | Replace (id, blockers) -> Printf.sprintf "only %s unlock %d" (ids blockers) id

let%prop
    "every change does what the model does, and a refused one nothing [budget 20s: 300 histories \
     of up to 40 changes, 32 lists after each]" =
  forall ~count:300
    ~print:(Print.list show_step)
    Gen.(list_size (int_range 1 40) gen_step)
    (fun steps ->
      Sample.with_db (fun db ->
          let world = { quests = []; lines = []; names = [] } in
          List.iteri
            (fun index step ->
              let now = Sample.start +. (float_of_int index *. Sample.day /. 4.) in
              let is_accepted =
                match change world ~now step with
                | () ->
                    resolve world ~now step;
                    true
                | exception No -> false
              in
              let before = if is_accepted then [] else stored db in
              (match run db ~now step with
              | () -> Hunt.Unit.check "refused by the model alone" is_accepted
              | exception (Fault.Other message | Fault.Storage (_, message)) ->
                  Hunt.Unit.check message (not is_accepted);
                  Hunt.Unit.check "nothing is left behind" (stored db = before));
              check_all db world ~now)
            steps;
          is_sound db))

(* {1 Repeatable quests} *)

let%prop "each moment is spawned once, however often one looks [budget 5s: 300 rules]" =
  forall ~count:300
    ~print:Print.(pair string (list int))
    Gen.(
      pair
        (oneof_list
           [
             "FREQ=DAILY";
             "FREQ=DAILY;INTERVAL=3";
             "FREQ=WEEKLY;BYDAY=MO,FR";
             "FREQ=WEEKLY;BYDAY=SU;COUNT=2";
           ])
        (list_size (int_range 1 5) (int_range 0 30)))
    (fun (rrule, looks) ->
      Sample.with_db (fun db ->
          let id = Sample.repeat db ~tz:"Europe/Berlin" ~rrule ~anchor_at:Sample.start "Water" in
          let now = ref Sample.start in
          let spawned =
            List.concat_map
              (fun days ->
                now := !now +. (float_of_int days *. Sample.day);
                let due = List.map snd (Repeatable.due db ~now:!now) in
                let made = Repeatable.spawn db ~now:!now in
                (* A deleted quest keeps its moment taken. *)
                (match made with
                | quest :: _ when days mod 2 = 1 -> Quest.delete db quest.id ~now:!now
                | _ -> ());
                let times =
                  List.map (fun (quest : Quest.t) -> Option.get quest.spawned_for_at) made
                in
                Hunt.Unit.check "what was due" (times = due && Repeatable.due db ~now:!now = []);
                times)
              looks
          in
          let all = ref [] in
          Recurrence.iter (Recurrence.parse rrule) ~tz:(Some "Europe/Berlin") ~start:Sample.start
            ~until:!now (fun time ->
              all := time :: !all;
              true);
          spawned = List.rev !all && (Repeatable.get db id).id = id))

let%test_unit
    "a time in the wrong unit is refused, and nothing is spawned [budget 5s: 8,000 years of days]" =
  Sample.with_db (fun db ->
      let spawn now =
        match Repeatable.spawn db ~now with _ -> "" | exception Fault.Other message -> message
      in
      ignore (Sample.repeat db ~rrule:"FREQ=DAILY" ~anchor_at:Sample.start "Water");
      let message = spawn (Sample.start *. 1000.) in
      Hunt.Unit.check message (Text.contains message "milliseconds");
      Hunt.Unit.check "nothing" (Sample.count db "(SELECT COUNT(*) FROM quests)" = 0);
      ignore (Sample.repeat db ~rrule:"FREQ=WEEKLY;BYDAY=MO" ~anchor_at:(-1e30) "Tea");
      Hunt.Unit.check "an anchor" (Text.contains (spawn Sample.start) "milliseconds"))

(* {1 Webhooks} *)

type round = Capture | Late | Unlock_one | Tick of (int * bool)

let%prop "every event reaches every hook that wants it, once [budget 10s: 200 histories]" =
  forall ~count:200
    ~print:(fun rounds -> string_of_int (List.length rounds) ^ " rounds")
    Gen.(
      list_size (int_range 1 25)
        (oneof_weighted
           [
             (2, return Capture);
             (2, return Late);
             (1, return Unlock_one);
             (4, map2 (fun hours ok -> Tick (hours, ok)) (int_range 0 5) bool);
           ]))
    (fun rounds ->
      Sample.with_db (fun db ->
          let add ?tag ?events ?(min_gap = 0.) () =
            fst
              (Hook.add db ~now:Sample.start
                 { url = "http://127.0.0.1:1/"; tag; events; min_gap = Some min_gap; secret = None })
          in
          let every = add ()
          and some = add ~events:[ "rumor.captured" ] ~min_gap:7200. ()
          and tagged = add ~tag:"Red" () in
          let now = ref (Sample.start +. 1.) in
          let events = Hashtbl.create 16 and arrived = Hashtbl.create 16 in
          let tick ok =
            let round = Tick.start db ~dry_run:false ~consumer:None ~within:None ~now:!now in
            List.iter
              (fun (event : Tick.event) ->
                Hunt.Unit.check "an event is new" (not (Hashtbl.mem events event.id));
                Hashtbl.add events event.id event.json)
              round.events;
            List.iter
              (fun (claim : Delivery.claim) ->
                Hunt.Unit.check "the lease holds"
                  (List.for_all
                     (fun (again : Delivery.claim) ->
                       again.delivery.target_id <> claim.delivery.target_id)
                     (Tick.start db ~dry_run:true ~consumer:None ~within:None ~now:!now).claims);
                let delivered =
                  Delivery.settle db claim (Status (if ok then 200 else 503)) ~now:!now
                in
                Hunt.Unit.check "as sent" (delivered = ok);
                if ok then
                  List.iter
                    (fun event ->
                      let key = (claim.delivery.target_id, Json.to_text (Json.get event "id")) in
                      Hunt.Unit.check "an event arrives once" (not (Hashtbl.mem arrived key));
                      Hashtbl.add arrived key ())
                    (Json.items (Json.parse claim.delivery.events)))
              round.claims
          in
          List.iter
            (fun round ->
              now := !now +. 1.;
              match round with
              | Capture -> ignore (Rumor.capture db "Heard" None ~now:!now)
              | Late ->
                  ignore (Sample.add db ~now:!now ~tags:[ "red" ] ~due_at:(!now -. 0.5) "Late")
              | Unlock_one ->
                  let a = Sample.add db ~now:!now "First" and b = Sample.add db ~now:!now "Then" in
                  Unlock.add db ~from_quest:a ~to_quest:b ~now:!now;
                  ignore (Quest.finish db a "Done" ~now:!now)
              | Tick (hours, ok) ->
                  now := !now +. (float_of_int hours *. Sample.hour);
                  tick ok)
            rounds;
          (* With patience everything arrives, unless it failed too often. *)
          for _ = 1 to 12 do
            now := !now +. (3. *. Sample.hour);
            tick true
          done;
          let given_up =
            Db.all db "SELECT target_id FROM hook_deliveries WHERE status = 'failed'" [] (fun row ->
                Db.int row (Db.col 0 "target_id"))
          in
          let wants target event =
            let kind = Json.to_text (Json.get event "type") in
            if target = every then true
            else if target = some then kind = "rumor.captured"
            else kind = "quest.due" || kind = "quest.overdue"
          in
          let defaults =
            List.map
              (fun (hook : Hook.t) -> (hook.id, List.map Json.to_text (Json.items hook.wanted)))
              (Hook.list db)
          in
          List.for_all
            (fun target ->
              Hashtbl.fold
                (fun id event all ->
                  let kind = Json.to_text (Json.get event "type") in
                  let expected = wants target event && List.mem kind (List.assoc target defaults) in
                  all && (List.mem target given_up || Hashtbl.mem arrived (target, id) = expected))
                events true)
            [ every; some; tagged ]
          && is_sound db))
