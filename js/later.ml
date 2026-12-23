(** What comes later: a promise. *)

type 'a t = 'a Js.Promise.t

external return : 'a -> 'a t = "resolve" [@@mel.scope "Promise"]
external and_then : 'a t -> ('a -> 'b) -> 'b t = "then" [@@mel.send]

let map change value = and_then value change

(** Runs [run]; whatever it raises rejects the promise. *)
let start (run : unit -> 'a t) : 'a t =
  let start : (unit -> 'a t) -> 'a t = [%mel.raw "async run => run()"] in
  start run

(** Runs [run]; what goes wrong, now or later, is up to [rescue]. *)
let guard (run : unit -> 'a t) (rescue : exn -> 'a t) : 'a t =
  let guard : (unit -> 'a t) -> (Js.Exn.t -> 'a t) -> 'a t =
    [%mel.raw
      {|async (run, rescue) => {
	try {
		return await run();
	} catch (error) {
		return rescue(error);
	}
}|}]
  in
  guard run (fun error -> try Fault.throw error with caught -> rescue caught)

(** Runs [run] and then [close], whatever happens. *)
let finally (run : unit -> 'a t) (close : unit -> unit) : 'a t =
  let finally : (unit -> 'a t) -> (unit -> unit) -> 'a t =
    [%mel.raw
      {|async (run, close) => {
	try {
		return await run();
	} finally {
		close();
	}
}|}]
  in
  finally run close
