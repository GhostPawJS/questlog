(** The [hooks] namespace of the npm package. *)

let hookEventTypes = Json.list Json.text Hook.events

let event value =
  if Json.is_text value then Json.to_text value else Hook.refuse_event (Json.display value)

let addHook db input =
  let id, secret =
    Hook.add db ~now:(Decode.now input)
      {
        url = Json.display (Json.get input "url");
        tag = Decode.text input "tag";
        events = Decode.field (fun _ events -> List.map event (Json.items events)) input "events";
        min_gap = Decode.number input "minGap";
        secret = Decode.text input "secret";
      }
  in
  Json.record [ ("id", Json.int id); ("secret", Json.text secret) ]

let hookLabel db name =
  Hook.label db (if Json.is_undefined name then None else Some (Json.to_text name))

let listHooks db = Json.list Encode.hook (Hook.list db)
let removeHook db id = Hook.remove db id

let listDeliveries db options =
  Json.list Encode.delivery
    (Delivery.list db
       ~all:(Decode.flag options "includeDelivered")
       ~quest_id:(Decode.id options "questId"))

(* {1 Sending} *)

external fetch_of : Json.t -> Http.fetch = "%identity"
external signal_of : Json.t -> Http.signal = "%identity"

let transport options : Http.transport =
  let clock : Json.t -> unit -> float =
    [%mel.raw "options => () => options?.now ?? options?.clock?.() ?? Date.now()"]
  in
  let fetch = Json.get options "fetch" in
  let timeout = Option.value (Decode.number options "timeoutMs") ~default:Http.longest_wait in
  {
    clock = clock options;
    fetch = (if Json.is_nullish fetch then Http.global_fetch else fetch_of fetch);
    timeout = Num.max 1. (Num.min timeout Http.longest_wait);
  }

let tick db options =
  Later.map Tick.to_json
    (Http.tick ~transport:(transport options) db ~dry_run:(Decode.flag options "dryRun")
       ~consumer:(Decode.text options "claim") ~within:(Decode.text options "within"))

let tickQuestlog db options = Later.start (fun () -> tick db options)

let testHook db id options =
  Later.start (fun () ->
      Later.map
        (fun (id, delivered) ->
          Json.record [ ("id", Json.text id); ("delivered", Json.boolean delivered) ])
        (Http.test ~transport:(transport options) db id))

let watchQuestlog db options =
  let tell : Json.t -> Json.t -> unit =
    [%mel.raw "(options, report) => { options.onTick?.(report); }"]
  in
  Later.start (fun () ->
      let interval = Option.value (Decode.number options "interval") ~default:60. in
      if not (Num.is_finite interval && interval >= 5.) then
        Fault.other "Interval must be at least 5 seconds"
      else
        Http.repeat
          (fun () -> Later.map (tell options) (tick db options))
          interval
          (signal_of (Json.get options "signal")))
