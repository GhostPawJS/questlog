(** The [markers] namespace of the npm package. *)

let definition marker =
  let text name value = (name, Json.text value) in
  Json.record
    [
      text "id" (Marker.id marker);
      text "family" (Marker.family marker);
      text "symbol" (Marker.symbol marker);
      text "wowColor" (Marker.color marker);
      text "label" (Marker.label marker);
      text "plainText" (Marker.plain marker);
      text "ttyText" (Marker.terminal marker);
      text "htmlClass" (Marker.css_class marker);
    ]

let markerLookup =
  Json.record (List.map (fun marker -> (Marker.id marker, definition marker)) Marker.all)

let quest_state name =
  List.find_opt
    (fun state -> State.quest_name state = name)
    [ State.Open; In_progress; Done; Abandoned ]

let deriveQuestMarkerId input =
  let now = Json.to_number (Json.get input "now") in
  let deferred =
    match Decode.number input "notBeforeAt" with Some at -> at > now | None -> false
  in
  let state = Option.value (quest_state (Json.display (Json.get input "state"))) ~default:State.Open in
  Encode.marker
    (Marker.of_quest state
       ~available:(Decode.flag input "available")
       ~unclaimed:(Decode.flag input "hasUnclaimedReward")
       ~deferred
       ~blocked:(Json.to_number (Json.get input "blockerCount") > 0.))

let deriveRumorMarkerId input =
  let is_open = Json.display (Json.get input "state") = State.rumor_name Unsettled in
  Encode.marker (Marker.of_rumor (if is_open then Unsettled else Settled))
