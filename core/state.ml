(** Where a quest or a rumor stands, derived from its times alone. *)

type quest = Open | In_progress | Done | Abandoned
type rumor = Unsettled | Settled | Dismissed

let of_quest ~started_at ~resolved_at ~success =
  match (resolved_at, success) with
  | Some _, Some true -> Done
  | Some _, Some false -> Abandoned
  | _ -> if Option.is_some started_at then In_progress else Open

let quest_name = function
  | Open -> "open"
  | In_progress -> "in_progress"
  | Done -> "done"
  | Abandoned -> "abandoned"

let of_rumor ~settled_at ~dismissed_at =
  if Option.is_some dismissed_at then Dismissed
  else if Option.is_some settled_at then Settled
  else Unsettled

let rumor_name = function
  | Unsettled -> "open"
  | Settled -> "settled"
  | Dismissed -> "dismissed"
