(** The [hooks] namespace of the npm package. *)

let hookEventTypes = Json.list Json.text Hook.events

let event value =
  if Json.is_text value then Json.to_text value else Hook.refuse_event (Json.display value)

let addHook db input =
  let id, secret =
    Hook.add db ~now:(Decode.now input)
      {
        url = Json.display (Json.get input "url");
        tag = Decode.strict Decode.to_text input "tag";
        events = Decode.field (Decode.to_list event) input "events";
        min_gap = Decode.field Given.plain_number input "minGap";
        secret = Decode.text input "secret";
      }
  in
  Json.record [ ("id", Json.int id); ("secret", Json.text secret) ]

let hookLabel db name =
  Hook.label db (if Json.is_undefined name then None else Some (Json.to_text name))

let listHooks db = Json.list Encode.hook (Hook.list db)
let removeHook db id = Hook.remove db id

(** Deliveries tell the quests they are about apart as JavaScript does: only the very same number is
    the same quest. *)
let quest_id options =
  match Json.get options "questId" with
  | id when Json.is_undefined id -> None
  | id when Json.is_number id && Num.is_safe (Json.to_number id) -> Some (Json.to_int id)
  | _ -> Some 0

let listDeliveries db options =
  let options = Given.options options in
  Json.list Encode.delivery
    (Delivery.list db ~all:(Decode.flag options "includeDelivered") ~quest_id:(quest_id options))

(* {1 Sending} *)

external fetch_of : Json.t -> Http.fetch = "%identity"
external signal_of : Json.t -> Http.signal = "%identity"

let transport options : Http.transport =
  let options = Given.options options in
  let clock : Json.t -> unit -> Json.t =
    [%mel.raw "options => () => options?.now ?? options?.clock?.() ?? Date.now()"]
  in
  let fetch = Json.get options "fetch" in
  let timeout =
    Option.value (Decode.field Given.plain_number options "timeoutMs") ~default:Http.longest_wait
  in
  {
    clock = (fun () -> Given.plain_number "now" (clock options ()));
    fetch = (if Json.is_nullish fetch then Http.global_fetch else fetch_of fetch);
    timeout = Num.max 1. (Num.min timeout Http.longest_wait);
  }

let tick db options =
  Later.map Tick.to_json
    (Http.tick ~transport:(transport options) db ~dry_run:(Decode.flag options "dryRun")
       ~consumer:(Decode.strict Decode.to_text options "claim")
       ~within:(Decode.strict Decode.to_text options "within"))

let tickQuestlog db options = Later.start (fun () -> tick db options)

let testHook db id options =
  Later.start (fun () ->
      Later.map
        (fun (id, delivered) ->
          Json.record [ ("id", Json.text id); ("delivered", Json.boolean delivered) ])
        (Http.test ~transport:(transport options) db id))

let watchQuestlog db options =
  let listener : Json.t -> (Json.t -> unit) Js.Nullable.t =
    [%mel.raw
      {|options => {
	const { onTick } = options;
	return onTick == null ? null : (report) => { Reflect.apply(onTick, options, [report]); };
}|}]
  in
  (* As in 0.15.0, which looked for the listener first and sent nothing without one. *)
  let work () =
    match Js.Nullable.toOption (listener options) with
    | None -> Later.return ()
    | Some tell -> Later.map tell (tick db options)
  in
  Later.start (fun () ->
      let interval =
        Option.value (Decode.field Given.plain_number options "interval") ~default:60.
      in
      if not (Num.is_finite interval && interval >= 5.) then
        Fault.other "Interval must be at least 5 seconds"
      else Http.repeat work interval (signal_of (Json.get options "signal")))
