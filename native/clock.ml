(** Whole milliseconds since the epoch. *)
external now : unit -> (float[@unboxed]) = "questlog_no_bytecode" "questlog_now" [@@noalloc]

(** Sleeps for a millisecond. *)
external pause : unit -> unit = "questlog_pause"

(** The instant that a text stands for; not a number if it is no date. *)
let parse = Date_text.parse
