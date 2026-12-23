external now : unit -> float = "now" [@@mel.scope "Date"]

(** Sleeps for a millisecond. *)
let pause : unit -> unit =
  [%mel.raw "() => { Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, 1); }"]

(** The instant that a text stands for; not a number if it is no date. *)
external parse : string -> float = "parse" [@@mel.scope "Date"]
