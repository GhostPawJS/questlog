(** One round of the webhooks: finds what happened, batches it per target and claims what is to be
    sent now. The platform sends, and reports back through {!Delivery.settle}. *)

type event = { id : string; at : string; json : Json.t }

(* {1 What happened} *)

let c_a = Db.col 0 "a"
let c_b = Db.col 1 "b"
let c_at = Db.col 2 "at"

let make kind ids first second time extra =
  let at = Calendar.iso time in
  let id =
    "e_" ^ kind ^ "_" ^ Num.show first ^ "_"
    ^ Option.fold second ~none:"" ~some:Num.show
    ^ "_" ^ Num.to_string time
  in
  let json =
    Json.record
      ((("id", Json.text id) :: ("type", Json.text kind) :: ids)
      @ (("occurredAt", Json.text at) :: extra))
  in
  { id; at; json }

let is_known db event =
  Option.is_some
    (Db.one db "SELECT 1 AS found FROM hook_events WHERE id = ?"
       [ Db.of_text event.id ]
       (fun _ -> true))

(* An event is named after what it is about, so SQL can tell which ones are known already. The
   source has to be named: within the subquery, a bare [id] is that of the known event. SQL writes
   fractions of milliseconds in its own way, so events at such times are looked up by name. *)
let query db kind ~second ~time source params read =
  let is_new (at, event) = Num.is_integer at || not (is_known db event) in
  let rows =
    Db.all db
      ("SELECT s.id AS a, " ^ second ^ " AS b, " ^ time ^ " AS at FROM (" ^ source
     ^ ") s WHERE NOT EXISTS (SELECT 1 FROM hook_events e WHERE e.id = 'e_" ^ kind
     ^ "_' || s.id || '_' || COALESCE(" ^ second ^ ", '') || '_' || " ^ time ^ ")")
      params
      (fun row ->
        let at = Db.real row c_at in
        (at, read (Db.int row c_a) (Db.int_opt row c_b) at))
  in
  List.map snd (List.filter is_new rows)

let about name id = [ (name, Json.int id) ]

let deadlines db kind comparison ~now =
  query db kind ~second:"NULL" ~time:"s.due"
    ("SELECT q.id, COALESCE(q.due_at, ql.due_at) AS due FROM quests q LEFT JOIN questlines ql ON \
      ql.id = q.questline_id AND ql.deleted_at IS NULL WHERE q.deleted_at IS NULL AND \
      q.resolved_at IS NULL AND COALESCE(q.due_at, ql.due_at) " ^ comparison ^ " ?")
    [ Db.of_real now ]
    (fun id _ time -> make kind (about "questId" id) id None time [])

(** Quests that became available because a prerequisite succeeded while it was one. *)
let unblocked db ~now =
  query db "quest.unblocked" ~second:"NULL" ~time:"s.since"
    ("SELECT q.id, MAX(COALESCE(q.not_before_at, 0), MAX(p.resolved_at)) AS since FROM \
      quest_unlocks u JOIN quests q ON q.id = u.to_quest_id JOIN quests p ON p.id = \
      u.from_quest_id WHERE u.deleted_at IS NULL AND p.deleted_at IS NULL AND p.success = 1 AND \
      p.resolved_at IS NOT NULL AND q.deleted_at IS NULL AND q.resolved_at IS NULL AND \
      (q.not_before_at IS NULL OR q.not_before_at <= ?) AND NOT " ^ Unlock.blocks "q.id"
   ^ " GROUP BY q.id HAVING MAX(p.resolved_at >= u.created_at) AND since <= ?")
    [ Db.of_real now; Db.of_real now ]
    (fun id _ time -> make "quest.unblocked" (about "questId" id) id None time [])

let spawned db ~now =
  query db "repeatable.spawned" ~second:"s.repeatable" ~time:"s.created_at"
    "SELECT id, spawned_from_repeatable_id AS repeatable, created_at FROM quests WHERE \
     spawned_from_repeatable_id IS NOT NULL AND deleted_at IS NULL AND created_at <= ?"
    [ Db.of_real now ]
    (fun id repeatable time ->
      make "repeatable.spawned"
        (about "questId" id @ Option.fold repeatable ~none:[] ~some:(about "repeatableId"))
        id repeatable time [])

let captured db ~now =
  query db "rumor.captured" ~second:"NULL" ~time:"s.created_at"
    "SELECT id, created_at FROM rumors WHERE deleted_at IS NULL AND created_at <= ?"
    [ Db.of_real now ]
    (fun id _ time -> make "rumor.captured" (about "rumorId" id) id None time [])

let detect db ~with_due ~now =
  let due = if with_due then deadlines db "quest.due" "<=" ~now else [] in
  let overdue = deadlines db "quest.overdue" "<" ~now in
  let unblocked = unblocked db ~now in
  let spawned = spawned db ~now in
  let captured = captured db ~now in
  List.stable_sort
    (fun a b -> match Order.compare a.at b.at with 0 -> Order.compare a.id b.id | order -> order)
    (Slice.concat [ due; overdue; unblocked; spawned; captured ])

(** An event for an item that a consumer has claimed. *)
let claimed consumer item ~now =
  let id = "e_claim_" ^ Crypto.random_hex 16 and at = Calendar.iso now in
  let json =
    Json.record
      (Due.fields item
      @ [
          ("id", Json.text id);
          ("type", Json.text "quest.due");
          ("consumer", Json.text consumer);
          ("occurredAt", Json.text at);
        ])
  in
  { id; at; json }

let record db event =
  Db.run db "INSERT INTO hook_events(id, occurred_at, event) VALUES (?, ?, ?)"
    [ Db.of_text event.id; Db.of_real (Clock.parse event.at); Db.of_text (Json.print event.json) ]

(* {1 Whom it concerns} *)

type target = {
  target_id : int;
  tag : string option;
  wanted : string;
  gap : float;
  created_at : float;
  last_wake : float option;
  url : string;
  secret : string;
  lease_until : float option;
}

let targets db =
  Db.all db
    "SELECT id, tag, events, min_gap, created_at, last_wake, url, secret, lease_until FROM \
     hook_targets ORDER BY id"
    [] (fun row ->
      {
        target_id = Db.int row (Db.col 0 "id");
        tag = Db.text_opt row (Db.col 1 "tag");
        wanted = Db.text row (Db.col 2 "events");
        gap = Db.real row (Db.col 3 "min_gap") *. 1000.;
        created_at = Db.real row (Db.col 4 "created_at");
        last_wake = Db.real_opt row (Db.col 5 "last_wake");
        url = Db.text row (Db.col 6 "url");
        secret = Db.text row (Db.col 7 "secret");
        lease_until = Db.real_opt row (Db.col 8 "lease_until");
      })

let c_event = Db.col 0 "event"
let c_event_id = Db.col 1 "id"
let c_tagged = Db.col 2 "tagged"

(** The events since a target exists that it wants and was not given yet. *)
let unassigned =
  " FROM hook_events e WHERE e.occurred_at >= ? AND NOT EXISTS (SELECT 1 FROM hook_assignments a \
   WHERE a.target_id = ? AND a.event_id = e.id) AND json_extract(e.event, '$.type') IN (SELECT \
   value FROM json_each(?))"

let assign db target =
  let known =
    [ Db.of_real target.created_at; Db.of_int target.target_id; Db.of_text target.wanted ]
  in
  let insert = "INSERT INTO hook_assignments(target_id, event_id) " in
  match target.tag with
  | None ->
      Db.run db
        (insert ^ "SELECT ?, e.id" ^ unassigned ^ " ORDER BY e.occurred_at, e.id")
        (Db.of_int target.target_id :: known)
  | Some tag ->
      let tag = Tag.normalize tag in
      let carries event =
        List.exists
          (fun name -> Tag.normalize (Json.to_text name) = tag)
          (Json.items (Json.get (Json.parse event) "tags"))
      in
      let matching =
        Db.all db
          ("SELECT * FROM (SELECT e.event, e.id, EXISTS (SELECT 1 FROM quest_tags qt JOIN tags t \
            ON t.id = qt.tag_id WHERE qt.quest_id = json_extract(e.event, '$.questId') AND \
            qt.deleted_at IS NULL AND t.deleted_at IS NULL AND t.normalized_name = ?) AS tagged, \
            e.occurred_at" ^ unassigned
         ^ ") WHERE tagged OR json_type(event, '$.tags') IS NOT NULL ORDER BY occurred_at, id")
          (Db.of_text tag :: known)
          (fun row ->
            if Db.int row c_tagged = 1 || carries (Db.text row c_event) then
              Some (Db.text row c_event_id)
            else None)
      in
      List.iter
        (Option.iter (fun id ->
             Db.run db (insert ^ "VALUES (?, ?)") [ Db.of_int target.target_id; Db.of_text id ]))
        matching

(* {1 Batches} *)

let pending db target =
  Db.one db
    ("SELECT " ^ Delivery.columns
   ^ " FROM hook_deliveries WHERE target_id = ? AND status = 'pending' ORDER BY next_attempt_at, \
      id LIMIT 1")
    [ Db.of_int target.target_id ]
    Delivery.of_row

(** The JSON of the events that belong to no batch yet, joined by commas. *)
let queued db target =
  Text.concat ","
    (Db.all db
       "SELECT e.event FROM hook_assignments a JOIN hook_events e ON e.id = a.event_id WHERE \
        a.target_id = ? AND a.delivery_id IS NULL ORDER BY e.occurred_at, e.id"
       [ Db.of_int target.target_id ]
       (fun row -> Db.text row c_event))

let give db target delivery_id =
  Db.run db
    "UPDATE hook_assignments SET delivery_id = ? WHERE target_id = ? AND delivery_id IS NULL"
    [ Db.of_text delivery_id; Db.of_int target.target_id ]

(** The batch to send next. It grows until it is first sent, and stays as it is from then on. *)
let batch db target ~now =
  match (pending db target, queued db target) with
  | None, "" -> None
  | None, events ->
      let id = "d_" ^ Crypto.random_hex 16 in
      let next =
        match target.last_wake with None -> now | Some last -> Num.max now (last +. target.gap)
      in
      Db.run db
        "INSERT INTO hook_deliveries(id, target_id, events, status, next_attempt_at) VALUES (?, ?, \
         ?, 'pending', ?)"
        [
          Db.of_text id;
          Db.of_int target.target_id;
          Db.of_text ("[" ^ events ^ "]");
          Db.of_real next;
        ];
      give db target id;
      pending db target
  | Some ({ attempts = 0; _ } as batch), added when added <> "" ->
      let known = Text.sub batch.events 1 (Text.length batch.events - 2) in
      let events = "[" ^ known ^ (if known = "" then "" else ",") ^ added ^ "]" in
      Db.run db "UPDATE hook_deliveries SET events = ? WHERE id = ?"
        [ Db.of_text events; Db.of_text batch.id ];
      give db target batch.id;
      Some { batch with events }
  | batch, _ -> batch

(** Claims the next batch of a target if it is time for it. *)
let claim db target ~now =
  let is_resting =
    match target.last_wake with Some last -> last +. target.gap > now | None -> false
  in
  match batch db target ~now with
  | None -> None
  | Some batch when batch.next_attempt_at > now || is_resting -> None
  | Some batch when batch.attempts >= Delivery.most_attempts ->
      Db.run db "UPDATE hook_deliveries SET status = 'failed' WHERE id = ?" [ Db.of_text batch.id ];
      None
  | Some batch ->
      let token = Crypto.random_hex 16 in
      Delivery.hold db target.target_id token ~now;
      Db.run db
        "UPDATE hook_deliveries SET attempts = attempts + 1, last_attempt_at = ? WHERE id = ?"
        [ Db.of_real now; Db.of_text batch.id ];
      let delivery = { batch with attempts = batch.attempts + 1; last_attempt_at = Some now } in
      Some { Delivery.delivery; url = target.url; secret = target.secret; token }

(* {1 A round} *)

type t = {
  events : event list;
  claims : Delivery.claim list;
  due_claimed : int option;  (** if a consumer claimed what is due *)
}

let collect db ~consumer ~within ~now =
  Repeatable.spawn db ~now |> ignore;
  let detected =
    detect db ~with_due:(match consumer with None | Some "" -> true | _ -> false) ~now
  in
  let items =
    Option.map
      (fun consumer ->
        let request = { Due.nothing_asked with claim = Some consumer; within } in
        (Due.select db request ~now).items)
      consumer
  in
  let taken =
    match (consumer, items) with
    | Some consumer, Some items -> List.map (fun item -> claimed consumer item ~now) items
    | _ -> []
  in
  let events = detected @ taken in
  List.iter (record db) events;
  let claims =
    List.filter_map
      (fun target ->
        assign db target;
        if Delivery.is_leased target.lease_until ~now then None else claim db target ~now)
      (targets db)
  in
  { events; claims; due_claimed = Option.map List.length items }

(** Does all but the sending. A dry run leaves no trace, and nothing of it may be sent. *)
let start db ~dry_run ~consumer ~within ~now =
  let result = ref None in
  ignore
    (Db.attempt db (fun () ->
         result := Some (collect db ~consumer ~within ~now);
         not dry_run));
  Option.get !result

type totals = { queued : int; retrying : int; failed : int }

let totals db =
  let c_queued = Db.col 0 "queued" and c_retrying = Db.col 1 "retrying" in
  let c_failed = Db.col 2 "failed" and c_waiting = Db.col 3 "waiting" in
  Option.get
    (Db.one db
       "SELECT COUNT(CASE WHEN status = 'pending' AND attempts = 0 THEN 1 END) AS queued, \
        COUNT(CASE WHEN status = 'pending' AND attempts > 0 THEN 1 END) AS retrying, COUNT(CASE \
        WHEN status = 'failed' THEN 1 END) AS failed, (SELECT COUNT(DISTINCT target_id) FROM \
        hook_assignments WHERE delivery_id IS NULL) AS waiting FROM hook_deliveries"
       [] (fun row ->
         {
           queued = Db.int row c_queued + Db.int row c_waiting;
           retrying = Db.int row c_retrying;
           failed = Db.int row c_failed;
         }))

type report = { round : t; sent : int; totals : totals }

let report db round ~sent = { round; sent; totals = totals db }

(** A report as callers see it. *)
let to_json { round; sent; totals } =
  let events = Json.list (fun event -> event.json) round.events in
  let batch { Delivery.delivery; _ } =
    Json.record
      [ ("targetId", Json.int delivery.target_id); ("events", Json.parse delivery.events) ]
  in
  Json.record
    ([
       ("events", events);
       ("batches", Json.list batch round.claims);
       ("sent", Json.int sent);
       ("queued", Json.int totals.queued);
       ("retrying", Json.int totals.retrying);
       ("failed", Json.int totals.failed);
     ]
    @ match round.due_claimed with None -> [] | Some count -> [ ("dueClaimed", Json.int count) ])
