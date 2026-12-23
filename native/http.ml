(** Sends deliveries. *)

external post_all : (string * string array * string) array -> int -> (int -> int -> unit) -> unit
  = "questlog_post_all"
(** Calls back with the index and the status of each request as soon as it is over. *)

(* Ports of other protocols, which browsers and Node.js refuse to talk to. *)
let bad_ports =
  [
    1;
    7;
    9;
    11;
    13;
    15;
    17;
    19;
    20;
    21;
    22;
    23;
    25;
    37;
    42;
    43;
    53;
    69;
    77;
    79;
    87;
    95;
    101;
    102;
    103;
    104;
    109;
    110;
    111;
    113;
    115;
    117;
    119;
    123;
    135;
    137;
    139;
    143;
    161;
    179;
    389;
    427;
    465;
    512;
    513;
    514;
    515;
    526;
    530;
    531;
    532;
    540;
    548;
    554;
    556;
    563;
    587;
    601;
    636;
    989;
    990;
    993;
    995;
    1719;
    1720;
    1723;
    2049;
    3659;
    4045;
    4190;
    5060;
    5061;
    6000;
    6566;
    6665;
    6666;
    6667;
    6668;
    6669;
    6679;
    6697;
    10080;
  ]

exception Unfit

(** One byte for each character, as header fields have it. Control characters may not be sent. *)
let latin text =
  let buffer = Buffer.create (String.length text) in
  Unicode.fold
    (fun () code ->
      if code > 255 || code = 127 || (code < 32 && code <> 9) then raise Unfit
      else Buffer.add_char buffer (Char.chr code))
    () text;
  Buffer.contents buffer

let field (name, value) =
  latin name ^ match latin (Text.trim value) with "" -> ";" | value -> ": " ^ value

let prepare (request : Delivery.request) =
  match Url.parse request.url with
  | None -> None
  | Some url when Url.has_credentials url -> None
  | Some url when List.exists (fun port -> string_of_int port = url.port) bad_ports -> None
  | Some url -> (
      let query = Option.fold url.query ~none:"" ~some:(fun query -> "?" ^ query) in
      match List.map field request.headers with
      | headers -> Some (Url.bare url ^ query, Array.of_list ("Expect:" :: headers), request.body)
      | exception Unfit -> None)

let is_redirect status = List.mem status [ 301; 302; 303; 307; 308 ]

let outcome status : Delivery.outcome =
  match status with
  | -1 -> Failed "TimeoutError"
  | status when status = 0 || status = 407 || is_redirect status -> Failed "NetworkError"
  | status -> Status status

(* {1 Webhooks} *)

(** Sends all claims at once and records each answer when it comes, whatever the others do. An error
    while recording one waits until all have had their turn. *)
let settle db claims ~now =
  let arrived = ref 0 and failure = ref None in
  let record claim outcome =
    try if Delivery.settle db claim outcome ~now:(Clock.now ()) then incr arrived
    with error -> if Option.is_none !failure then failure := Some error
  in
  let requests = List.map (fun claim -> (claim, prepare (Delivery.request db claim ~now))) claims in
  let fit, unfit =
    List.partition_map
      (function claim, Some sent -> Either.Left (claim, sent) | claim, None -> Right claim)
      requests
  in
  List.iter (fun claim -> record claim (Failed "NetworkError")) unfit;
  let senders = Array.of_list (List.map fst fit) in
  post_all
    (Array.of_list (List.map snd fit))
    5000
    (fun at status -> record senders.(at) (outcome status));
  Option.iter raise !failure;
  !arrived

let tick db ~dry_run ~consumer ~within : Tick.report =
  let round = Tick.start db ~dry_run ~consumer ~within ~now:(Clock.now ()) in
  let sent = if dry_run then 0 else settle db round.claims ~now:(Clock.now ()) in
  Tick.report db round ~sent

(** Sends a test event; answers the id of the delivery and whether it arrived. *)
let test db id =
  let claim = Delivery.test db id ~now:(Clock.now ()) in
  (claim.delivery.id, settle db [ claim ] ~now:(Clock.now ()) = 1)

external sleep : int -> unit = "questlog_sleep"

(** Ticks every [interval] seconds until the process is asked to stop, or until nobody listens to
    [each] any longer. *)
let watch db ~interval ~each =
  let stopped = ref false in
  let stop = Sys.Signal_handle (fun _ -> stopped := true) in
  let before =
    List.map (fun signal -> (signal, Sys.signal signal stop)) [ Sys.sigint; Sys.sigterm ]
  in
  let is_over () = !stopped || Host.is_mute () in
  (* A signal just before the sleep would not end it, so no sleep is long. *)
  let rec rest until =
    let left = until -. Clock.now () in
    if left > 0. && not (is_over ()) then (
      sleep (int_of_float (Float.min 250. (Float.ceil left)));
      rest until)
  in
  let rec work () =
    if not (is_over ()) then (
      each (tick db ~dry_run:false ~consumer:None ~within:None);
      if not (is_over ()) then rest (Clock.now () +. (interval *. 1000.));
      work ())
  in
  Fun.protect work ~finally:(fun () ->
      List.iter (fun (signal, behavior) -> Sys.set_signal signal behavior) before)
