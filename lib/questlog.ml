open Questlog_engine

type db = Db.t

exception Error = Fault.Other
exception Storage = Fault.Storage

let now = Clock.now
let given = function Some now -> now | None -> Clock.now ()

(* {1 Databases} *)

let refusing run =
  match run () with
  | value -> value
  | exception Opening.Refused { message; _ } -> raise (Error message)

(* SQLite and the system would stop reading at the NUL and take another file. *)
let refusing_nul path = if String.contains path '\000' then raise (Error "The path must not contain null bytes.")

let open_ path =
  refusing_nul path;
  refusing (fun () -> fst (Opening.create path))

let close = Opening.close
let with_open path run = Opening.closing (open_ path) run

let with_snapshot path run =
  refusing_nul path;
  if path = Opening.memory then with_open path run else refusing (fun () -> Opening.read path run)

let transaction = Db.transaction

(* A statement of its own would be there for good before an exception of a signal handler gets its
   turn. It would also wait for a lock without looking up. *)
let whole = Db.atomically

(* {1 Marks} *)

type marker = Marker.t = Available | Repeatable | Future | Incomplete | Complete

let marker_id = Marker.id

(* {1 Questlines} *)

module Questline = struct
  type t = Questline.t = {
    id : int;
    source_rumor_id : int option;
    title : string;
    description : string option;
    starts_at : float option;
    due_at : float option;
    created_at : float;
    updated_at : float;
    archived_at : float option;
    deleted_at : float option;
  }

  type stats = Questline.stats = {
    total : int;
    opened : int;
    in_progress : int;
    completed : int;
    abandoned : int;
    available : int;
    overdue : int;
  }

  let draft ?description ?starts_at ?due_at title : Questline.draft =
    {
      new_title = title;
      new_description = description;
      new_starts_at = starts_at;
      new_due_at = due_at;
      new_source_rumor_id = None;
    }

  let create db ?now ?description ?starts_at ?due_at title =
    whole db (fun () ->
        Questline.create db (draft ?description ?starts_at ?due_at title) ~now:(given now))

  let update db ?now ?title ?description ?starts_at ?due_at ?archived_at id =
    Questline.update db id { title; description; starts_at; due_at; archived_at } ~now:(given now)

  let archive db ?now id =
    whole db (fun () ->
        let now = given now in
        Questline.archive db id ~at:now ~now)

  let delete db ?now id = whole db (fun () -> Questline.delete db id ~now:(given now))
  let get db ?now id = Questline.detail db id ~now:(given now)
  let list db ?now () = Questline.list db ~now:(given now)
end

(* {1 Quests} *)

module Quest = struct
  type t = Quest.t = {
    id : int;
    questline_id : int option;
    source_rumor_id : int option;
    spawned_by_quest_id : int option;
    spawned_from_repeatable_id : int option;
    spawned_for_at : float option;
    title : string;
    objective : string;
    outcome : string option;
    created_at : float;
    updated_at : float;
    started_at : float option;
    resolved_at : float option;
    success : bool option;
    effort_seconds : float;
    estimate_seconds : float option;
    not_before_at : float option;
    due_at : float option;
    scheduled_start_at : float option;
    scheduled_end_at : float option;
    all_day : bool;
    deleted_at : float option;
  }

  type state = State.quest = Open | In_progress | Done | Abandoned

  type reward = Reward.t = {
    id : int;
    quest_id : int;
    kind : string;
    name : string;
    description : string option;
    quantity : float option;
    created_at : float;
    claimed_at : float option;
    deleted_at : float option;
  }

  type detail = Detail.t = {
    quest : t;
    state : state;
    marker : marker option;
    effective_due_at : float option;
    available : bool;
    tag_names : string list;
    rewards : reward list;
    unlocks : int list;
    unlocked_by : int list;
  }

  type new_reward = Reward.draft

  let reward ?description ?quantity ~kind name : new_reward =
    { new_kind = kind; new_name = name; new_description = description; new_quantity = quantity }

  type draft = Work.draft

  let draft ?questline ?due_at ?not_before_at ?scheduled ?(all_day = false) ?estimate_seconds
      ?(tags = []) ?(rewards = []) ~objective title : draft =
    {
      title;
      objective;
      created_at = None;
      questline_id = questline;
      source_rumor_id = None;
      spawned_by_quest_id = None;
      spawned_from_repeatable_id = None;
      spawned_for_at = None;
      estimate_seconds;
      not_before_at;
      due_at;
      scheduled_start_at = Option.map fst scheduled;
      scheduled_end_at = Option.map snd scheduled;
      all_day;
      tags;
      rewards;
    }

  let create db ?now ?questline ?due_at ?not_before_at ?scheduled ?all_day ?estimate_seconds ?tags
      ?rewards ~objective title =
    Work.create db
      (draft ?questline ?due_at ?not_before_at ?scheduled ?all_day ?estimate_seconds ?tags ?rewards
         ~objective title)
      ~now:(given now)

  let start db ?now id = whole db (fun () -> Quest.start db id ~now:(given now))
  let finish db ?now id ~outcome = whole db (fun () -> Quest.finish db id outcome ~now:(given now))

  let abandon db ?now id ~outcome =
    whole db (fun () -> Quest.abandon db id outcome ~now:(given now))

  let abandon_for db ?now id ~outcome followups =
    Work.abandon_for db id outcome
      (List.map (fun (quest, unlocks_parent) -> { Work.quest; unlocks_parent }) followups)
      ~now:(given now)

  let log_effort db ?now id seconds =
    whole db (fun () -> Quest.log_effort db id seconds ~now:(given now))

  let revise db ?now id objective =
    whole db (fun () -> Quest.revise db id objective ~now:(given now))

  let plan db ?now ?due_at ?not_before_at ?scheduled_start_at ?scheduled_end_at ?all_day
      ?estimate_seconds id =
    whole db (fun () ->
        Quest.plan db id
          {
            new_due_at = due_at;
            new_not_before_at = not_before_at;
            new_start_at = scheduled_start_at;
            new_end_at = scheduled_end_at;
            new_all_day = all_day;
            new_estimate_seconds = estimate_seconds;
          }
          ~now:(given now))

  let join db ?now id questline = whole db (fun () -> Quest.join db id questline ~now:(given now))
  let delete db ?now id = whole db (fun () -> Quest.delete db id ~now:(given now))
  let tag db ?now id names = Tag.add db id names ~now:(given now)
  let untag db ?now id names = Tag.remove db id names ~now:(given now)
  let set_tags db ?now id names = Tag.set db Quest id names ~now:(given now)
  let add_reward db ?now id reward = whole db (fun () -> Reward.add db id reward ~now:(given now))
  let update_reward db ?now id reward = Reward.update db id reward ~now:(given now)
  let claim_reward db ?now id = whole db (fun () -> Reward.claim db id ~now:(given now))
  let remove_reward db ?now id = whole db (fun () -> Reward.remove db id ~now:(given now))

  type view = Detail.view =
    | All
    | One of int
    | Many of int list
    | Active
    | Open
    | In_progress
    | Resolved
    | Available
    | Blocked
    | Deferred
    | Due_within of float
    | Overdue
    | Missed
    | Scheduled of float * float

  let list db ?now ?questline ?(tags = []) ?(include_deleted = false) view =
    Detail.list db view
      { questline_id = questline; tag_names = tags; include_deleted }
      ~now:(given now)

  let get db ?now id = Detail.get db id ~now:(given now)
end

(* {1 Prerequisites} *)

let add_unlock db ?now ~from_quest ~to_quest () =
  whole db (fun () -> Unlock.add db ~from_quest ~to_quest ~now:(given now))

let remove_unlock db ?now ~from_quest ~to_quest () =
  whole db (fun () -> Unlock.remove db ~from_quest ~to_quest ~now:(given now))

let set_unlocks db ?now ~to_quest quests = Unlock.replace db ~to_quest quests ~now:(given now)
let blockers = Unlock.blockers

(* {1 Rumors} *)

module Rumor = struct
  type t = Rumor.t = {
    id : int;
    title : string;
    details : string option;
    created_at : float;
    updated_at : float;
    settled_at : float option;
    dismissed_at : float option;
    deleted_at : float option;
  }

  let capture db ?now ?details title =
    whole db (fun () -> Rumor.capture db title details ~now:(given now))

  let update db ?now ?title ?details id =
    whole db (fun () -> Rumor.revise db id title details ~now:(given now))

  let dismiss db ?now id = whole db (fun () -> Rumor.dismiss db id ~now:(given now))
  let reopen db ?now id = whole db (fun () -> Rumor.reopen db id ~now:(given now))
  let delete db ?now id = whole db (fun () -> Rumor.delete db id ~now:(given now))

  type settlement = Rumor.settlement = {
    rumor : t;
    questline : Questline.t option;
    quests : Quest.t list;
  }

  let settle db ?now ?questline ?(quests = []) id =
    Rumor.settle db id (Option.map Questline.draft questline) quests ~now:(given now)

  let outputs db id =
    let quests, questlines = Rumor.outputs db id in
    (questlines, quests)

  let get = Rumor.get
  let list = Rumor.list
end

(* {1 Repeatable quests} *)

module Repeatable = struct
  type t = Repeatable.t = {
    id : int;
    questline_id : int option;
    title : string;
    objective : string;
    tz : string option;
    rrule : string;
    anchor_at : float;
    not_before_offset_seconds : float option;
    due_offset_seconds : float option;
    scheduled_start_offset_seconds : float option;
    scheduled_end_offset_seconds : float option;
    all_day : bool;
    estimate_seconds : float option;
    created_at : float;
    updated_at : float;
    archived_at : float option;
    deleted_at : float option;
  }

  let create db ?now ?questline ?tz ?not_before_offset ?due_offset ?start_offset ?end_offset
      ?(all_day = false) ?estimate_seconds ?(tags = []) ?(rewards = []) ~rrule ~anchor_at ~objective
      title =
    Repeatable.create db
      {
        new_title = title;
        new_objective = objective;
        new_questline_id = questline;
        new_tz = tz;
        new_rrule = rrule;
        new_anchor_at = anchor_at;
        new_not_before_offset = not_before_offset;
        new_due_offset = due_offset;
        new_start_offset = start_offset;
        new_end_offset = end_offset;
        new_all_day = all_day;
        new_estimate = estimate_seconds;
        tags;
        rewards;
      }
      ~now:(given now)

  let update db ?now ?title ?objective ?questline ?tz ?rrule ?anchor_at ?not_before_offset
      ?due_offset ?start_offset ?end_offset ?all_day ?estimate_seconds ?archived_at id =
    Repeatable.update db id
      {
        title;
        objective;
        questline_id = questline;
        tz;
        rrule;
        anchor_at;
        not_before_offset;
        due_offset;
        start_offset;
        end_offset;
        all_day;
        estimate = estimate_seconds;
        archived_at;
      }
      ~now:(given now)

  let set_tags db ?now id names = Tag.set db Repeatable id names ~now:(given now)
  let set_rewards db ?now id rewards = Reward.set_templates db id rewards ~now:(given now)

  let archive db ?now id =
    whole db (fun () ->
        let now = given now in
        Repeatable.archive db id ~at:now ~now)

  let delete db ?now id = whole db (fun () -> Repeatable.delete db id ~now:(given now))
  let get = Repeatable.get
  let list = Repeatable.active
  let due db ?now () = Repeatable.due db ~now:(given now)
  let spawn db ?now () = Repeatable.spawn db ~now:(given now)
end

(* {1 Search} *)

type kind = Search.kind = Quest | Rumor

type hit = Search.hit = {
  kind : kind;
  id : int;
  title : string;
  snippet : string;
  marker : marker option;
}

let search db ?now ?(raw = false) query = Search.run db query ~raw ~now:(given now)

(* {1 What is due} *)

type occasion = Due.kind = Quest of int | Occurrence of int * float option

type due_item = Due.item = {
  kind : occasion;
  title : string;
  due_at : float;
  overdue : bool;
  tags : string list;
}

type due = Due.answer = { items : due_item list; has_more : bool; released : bool option }

let due db ?now ?within ?(tags = []) ?limit ?claim () =
  Due.select db
    { within; tag_names = tags; limit = Option.map float_of_int limit; claim; release = None }
    ~now:(given now)

let release_due db ~consumer occasion =
  whole db (fun () -> Due.release db consumer (Due.key occasion))

(* {1 Webhooks} *)

module Hook = struct
  type t = {
    id : int;
    url : string;
    header_names : string list;
    tag : string option;
    events : string list;
    min_gap : float;
    created_at : float;
    last_wake : float option;
    pending : int;
    failed : int;
  }

  let events = Hook.events

  let add db ?now ?tag ?events ?min_gap ?secret ?(headers = []) url =
    let headers = Hook.parse_headers headers in
    Db.transaction db (fun () ->
        let id, secret = Hook.add db { url; tag; events; min_gap; secret } ~now:(given now) in
        Hook.set_headers db id headers;
        (id, secret))

  let remove = Hook.remove

  let list db =
    List.map
      (fun (hook : Hook.t) ->
        {
          id = hook.id;
          url = hook.shown_url;
          header_names = hook.header_names;
          tag = hook.only_tag;
          events = List.map Json.to_text (Json.items hook.wanted);
          min_gap = hook.gap;
          created_at = hook.created_at;
          last_wake = hook.last_wake;
          pending = hook.pending;
          failed = hook.failed;
        })
      (Hook.list db)

  type delivery = Delivery.t = {
    id : string;
    target_id : int;
    events : string;
    status : string;
    attempts : int;
    last_attempt_at : float option;
    http_status : int option;
    error_class : string option;
    next_attempt_at : float;
  }

  let deliveries db ?(all = false) () = List.map fst (Delivery.list db ~all ~quest_id:None)

  let label db ?name () =
    if Option.is_none name then Hook.label db None else whole db (fun () -> Hook.label db name)

  type report = { events : string list; sent : int; queued : int; retrying : int; failed : int }

  let tick db ?(dry_run = false) ?claim ?within () =
    let { Tick.round; sent; totals } = Http.tick db ~dry_run ~consumer:claim ~within in
    {
      events = List.map (fun (event : Tick.event) -> event.id) round.events;
      sent;
      queued = totals.queued;
      retrying = totals.retrying;
      failed = totals.failed;
    }

  let test = Http.test
end

(* {1 Tools for agents} *)

type tool = { name : string; description : string; input_schema : string; read_only : bool }

let tools =
  List.map
    (fun ({ name; description; schema; read_only; _ } : Tool.tool) ->
      { name; description; input_schema = Json.print schema.json; read_only })
    Tools.all

let call_tool db ~name input =
  let tool =
    match Tools.find name with Some tool -> tool | None -> raise (Error ("Unknown tool: " ^ name))
  in
  let input =
    match Json.parse input with
    | input -> input
    | exception error when Fault.is_own error -> raise (Error (Fault.message error))
  in
  let call () = Session.call_on db name input in
  match
    match tool.run with
    | Now _ when not tool.read_only -> whole db call
    (* No transaction lasts while others answer. *)
    | _ -> call ()
  with
  | answer, false -> Ok (Json.print answer)
  | answer, true -> Error (Json.print answer)
