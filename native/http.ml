(** Sends deliveries. *)

external post_all : (string * string array * string) array -> int -> int array = "questlog_post_all"

(* Ports of other protocols, which browsers and Node.js refuse to talk to. *)
let bad_ports =
  [
    1; 7; 9; 11; 13; 15; 17; 19; 20; 21; 22; 23; 25; 37; 42; 43; 53; 69; 77; 79; 87; 95; 101; 102;
    103; 104; 109; 110; 111; 113; 115; 117; 119; 123; 135; 137; 139; 143; 161; 179; 389; 427; 465;
    512; 513; 514; 515; 526; 530; 531; 532; 540; 548; 554; 556; 563; 587; 601; 636; 989; 990; 993;
    995; 1719; 1720; 1723; 2049; 3659; 4045; 4190; 5060; 5061; 6000; 6566; 6665; 6666; 6667; 6668;
    6669; 6679; 6697; 10080;
  ]

exception Unfit

(** One byte for each character, as header fields have it. *)
let latin text =
  let buffer = Buffer.create (String.length text) in
  Unicode.fold
    (fun () code -> if code > 255 || code = 0 then raise Unfit else Buffer.add_char buffer (Char.chr code))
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

(** What becomes of each request, all of them sent at once. *)
let send requests : Delivery.outcome list =
  let prepared = List.map prepare requests in
  let statuses = post_all (Array.of_list (List.filter_map Fun.id prepared)) 5000 in
  let next = ref 0 in
  List.map
    (function
      | None -> Delivery.Failed "NetworkError"
      | Some _ -> (
          let status = statuses.(!next) in
          incr next;
          match status with
          | -1 -> Delivery.Failed "TimeoutError"
          | status when status = 0 || is_redirect status -> Failed "NetworkError"
          | status -> Status status))
    prepared

(* {1 Webhooks} *)

let settle db claims ~now =
  let requests = List.map (fun claim -> Delivery.request db claim ~now) claims in
  List.map2
    (fun claim outcome -> Delivery.settle db claim outcome ~now:(Clock.now ()))
    claims (send requests)

let tick db ~dry_run ~consumer ~within : Tick.report =
  let round = Tick.start db ~dry_run ~consumer ~within ~now:(Clock.now ()) in
  let arrived = if dry_run then [] else settle db round.claims ~now:(Clock.now ()) in
  Tick.report db round ~sent:(List.length (List.filter Fun.id arrived))

(** Sends a test event; answers the id of the delivery and whether it arrived. *)
let test db id =
  let claim = Delivery.test db id ~now:(Clock.now ()) in
  (claim.delivery.id, settle db [ claim ] ~now:(Clock.now ()) = [ true ])
