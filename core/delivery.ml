(** Batches of events on their way to a webhook target. *)

type t = {
  id : string;
  target_id : int;
  events : string;  (** a JSON array *)
  status : string;
  attempts : int;
  last_attempt_at : float option;
  http_status : int option;
  error_class : string option;
  next_attempt_at : float;
}

let columns =
  "id, target_id, events, status, attempts, last_attempt_at, http_status, error_class, \
   next_attempt_at"

let c_id = Db.col 0 "id"
let c_target = Db.col 1 "target_id"
let c_events = Db.col 2 "events"
let c_status = Db.col 3 "status"
let c_attempts = Db.col 4 "attempts"
let c_last = Db.col 5 "last_attempt_at"
let c_http = Db.col 6 "http_status"
let c_error = Db.col 7 "error_class"
let c_next = Db.col 8 "next_attempt_at"

let of_row row =
  {
    id = Db.text row c_id;
    target_id = Db.int row c_target;
    events = Db.text row c_events;
    status = Db.text row c_status;
    attempts = Db.int row c_attempts;
    last_attempt_at = Db.real_opt row c_last;
    http_status = Db.int_opt row c_http;
    error_class = Db.text_opt row c_error;
    next_attempt_at = Db.real row c_next;
  }

(** Deliveries with what they carry; without [all], only those that did not arrive. *)
let list db ~all ~quest_id =
  let deliveries =
    Db.all db
      ("SELECT " ^ columns ^ " FROM hook_deliveries"
      ^ (if all then "" else " WHERE status <> 'delivered'")
      ^ " ORDER BY target_id, next_attempt_at, id")
      []
      (fun row ->
        let delivery = of_row row in
        (delivery, Json.parse delivery.events))
  in
  match quest_id with
  | None -> deliveries
  | Some id ->
      let concerns event =
        let quest = Json.get event "questId" in
        Json.is_number quest && Json.to_number quest = float_of_int id
      in
      List.filter (fun (_, events) -> List.exists concerns (Json.items events)) deliveries

(* {1 Sending} *)

type claim = {
  delivery : t;
  url : string;
  secret : string;
  token : string;  (** fences off others *)
}

type request = { url : string; headers : (string * string) list; body : string }

let lease = 120_000.

let custom_headers db id =
  let saved =
    Db.one db "SELECT headers FROM hook_targets WHERE id = ?"
      [ Db.of_int id ]
      (fun row -> Db.text row (Db.col 0 "headers"))
  in
  List.map
    (fun (name, value) -> (name, Json.display value))
    (Json.fields (Json.parse (Option.value saved ~default:"{}")))

(** What goes over the wire, signed for the receiver. *)
let request db { delivery; url; secret; _ } ~now =
  let timestamp = Num.to_string (floor (now /. 1000.)) in
  let text value = Json.print (Json.text value) in
  let body =
    "{\"type\":\"questlog.events\",\"db\":"
    ^ text (Hook.label db None)
    ^ ",\"deliveryId\":" ^ text delivery.id ^ ",\"sentAt\":"
    ^ text (Calendar.iso now)
    ^ ",\"events\":" ^ delivery.events ^ "}"
  in
  let own =
    [
      ("content-type", "application/json");
      ("x-questlog-delivery", delivery.id);
      ("x-questlog-timestamp", timestamp);
      ("x-questlog-signature", "sha256=" ^ Crypto.hmac_sha256 ~key:secret (timestamp ^ "." ^ body));
    ]
  in
  let set headers (name, value) =
    List.filter (fun (known, _) -> known <> name) headers @ [ (name, value) ]
  in
  let agent = ("user-agent", "questlog/" ^ Version.current) in
  let headers = List.fold_left set [ agent ] (custom_headers db delivery.target_id @ own) in
  { url; headers; body }

(** What came of a request. Errors are named by their class: their message may tell a secret. *)
type outcome =
  | Status of int
  | Failed of string
  | Broken_off of int * string  (** a status and then an error, which changes nothing about it *)

let most_attempts = 8
let kept = 500

(** Records what became of a delivery; answers whether it arrived. *)
let settle db { delivery; token; _ } outcome ~now =
  let target = Db.of_int delivery.target_id in
  let status, error =
    match outcome with
    | Status code -> (Some code, None)
    | Failed error -> (None, Some error)
    | Broken_off (code, error) -> (Some code, Some error)
  in
  let is_delivered = match status with Some code -> code >= 200 && code < 300 | None -> false in
  Db.transaction db (fun () ->
      let is_ours =
        Db.one db "SELECT id FROM hook_targets WHERE id = ? AND claim = ?"
          [ target; Db.of_text token ]
          (fun _ -> true)
      in
      if Option.is_some is_ours then (
        let doubled = 30_000. *. float_of_int (1 lsl min 7 (delivery.attempts - 1)) in
        let jitter = float_of_int (Crypto.random_below 1000) in
        Db.run db
          "UPDATE hook_deliveries SET status = ?, http_status = ?, error_class = ?, \
           next_attempt_at = ? WHERE id = ?"
          [
            Db.of_text
              (if is_delivered then "delivered"
               else if delivery.attempts >= most_attempts then "failed"
               else "pending");
            Db.of_int_opt status;
            Db.of_text_opt error;
            Db.of_real (now +. Num.min 3_600_000. doubled +. jitter);
            Db.of_text delivery.id;
          ];
        Db.run db
          "UPDATE hook_targets SET claim = NULL, lease_until = NULL WHERE id = ? AND claim = ?"
          [ target; Db.of_text token ];
        Db.run db
          "DELETE FROM hook_deliveries WHERE target_id = ? AND status = 'delivered' AND id NOT IN \
           (SELECT id FROM hook_deliveries WHERE target_id = ? AND status = 'delivered' ORDER BY \
           last_attempt_at DESC, id DESC LIMIT ?)"
          [ target; target; Db.of_int kept ]));
  is_delivered

let hold db target_id token ~now =
  Db.run db "UPDATE hook_targets SET claim = ?, lease_until = ?, last_wake = ? WHERE id = ?"
    [ Db.of_text token; Db.of_real (now +. lease); Db.of_real now; Db.of_int target_id ]

let is_leased until ~now = match until with Some until -> until > now | None -> false

(** Claims a target for a test event. *)
let test db target_id ~now =
  let token = Crypto.random_hex 16 in
  let id = "d_" ^ Crypto.random_hex 16 in
  let event =
    Json.record
      [
        ("id", Json.text ("e_test_" ^ Crypto.random_hex 16));
        ("type", Json.text "hook.test");
        ("occurredAt", Json.text (Calendar.iso now));
      ]
  in
  let delivery =
    {
      id;
      target_id;
      events = Json.print (Json.list Fun.id [ event ]);
      status = "pending";
      attempts = 1;
      last_attempt_at = Some now;
      http_status = None;
      error_class = None;
      next_attempt_at = now;
    }
  in
  Db.transaction db (fun () ->
      match
        Db.one db "SELECT url, secret, lease_until FROM hook_targets WHERE id = ?"
          [ Db.of_int target_id ]
          (fun row ->
            ( Db.text row (Db.col 0 "url"),
              Db.text row (Db.col 1 "secret"),
              Db.real_opt row (Db.col 2 "lease_until") ))
      with
      | None -> Fault.other "Hook not found"
      | Some (_, _, until) when is_leased until ~now -> Fault.other "Hook delivery is in progress"
      | Some (url, secret, _) ->
          Db.run db
            "INSERT INTO hook_deliveries(id, target_id, events, status, attempts, last_attempt_at, \
             next_attempt_at) VALUES (?, ?, ?, 'pending', 1, ?, ?)"
            [
              Db.of_text id;
              Db.of_int target_id;
              Db.of_text delivery.events;
              Db.of_real now;
              Db.of_real now;
            ];
          hold db target_id token ~now;
          { delivery; url; secret; token })
