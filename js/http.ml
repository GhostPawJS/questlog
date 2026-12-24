(** Sends deliveries, with the [fetch] of the platform. *)

type fetch
type transport = { clock : unit -> float; fetch : fetch; timeout : float  (** in milliseconds *) }

let longest_wait = 5000.
let global_fetch : fetch = [%mel.raw "(url, options) => globalThis.fetch(url, options)"]
let default = { clock = Clock.now; fetch = global_fetch; timeout = longest_wait }

type answer = { status : float Js.Nullable.t; error : string Js.Nullable.t }

let post : fetch -> string -> Json.t -> string -> float -> answer Js.Promise.t =
  [%mel.raw
    {|async (fetch, url, headers, body, timeout) => {
	let status, error;
	try {
		const signal = AbortSignal.timeout(timeout);
		const response = await fetch(url, { method: 'POST', redirect: 'error', headers, body, signal });
		status = response.status;
		await response.body?.cancel();
	} catch (cause) {
		const isKnown = cause instanceof Error && ['TimeoutError', 'AbortError'].includes(cause.name);
		error = isKnown ? cause.name : 'NetworkError';
	}
	// What is no response at all is the caller's mistake.
	if (!error && typeof status !== 'number') throw new TypeError('expected fetch to give a response');
	return { status, error };
}|}]

let outcome { status; error } =
  match (Js.Nullable.toOption status, Js.Nullable.toOption error) with
  | Some status, None -> Delivery.Status (int_of_float status)
  | Some status, Some error -> Broken_off (int_of_float status, error)
  | None, error -> Failed (Option.value error ~default:"NetworkError")

external all : 'a Js.Promise.t array -> 'a array Js.Promise.t = "all" [@@mel.scope "Promise"]

let settle { clock; fetch; timeout } db claims =
  let send claim =
    let { Delivery.url; headers; body } = Delivery.request db claim ~now:(clock ()) in
    let headers = Json.record (List.map (fun (name, value) -> (name, Json.text value)) headers) in
    Later.map
      (fun answer -> Delivery.settle db claim (outcome answer) ~now:(clock ()))
      (post fetch url headers body timeout)
  in
  Later.map Array.to_list (all (Array.of_list (List.map send claims)))

(* {1 Webhooks} *)

let tick ?(transport = default) db ~dry_run ~consumer ~within =
  let round = Tick.start db ~dry_run ~consumer ~within ~now:(transport.clock ()) in
  Later.map
    (fun arrived -> Tick.report db round ~sent:(List.length (List.filter Fun.id arrived)))
    (if dry_run then Later.return [] else settle transport db round.claims)

(** Sends a test event; answers the id of the delivery and whether it arrived. *)
let test ?(transport = default) db id =
  let claim = Delivery.test db id ~now:(transport.clock ()) in
  Later.map (fun arrived -> (claim.delivery.id, arrived = [ true ])) (settle transport db [ claim ])

type signal

(** Repeats [work] every [interval] seconds until [signal] aborts. *)
let repeat : (unit -> unit Later.t) -> float -> signal -> unit Later.t =
  [%mel.raw
    {|async (work, interval, signal) => {
	while (!signal.aborted) {
		await work();
		if (signal.aborted) break;
		await new Promise((resolve) => {
			const finish = () => {
				clearTimeout(timer);
				signal.removeEventListener('abort', finish);
				resolve();
			};
			const timer = setTimeout(finish, interval * 1000);
			signal.addEventListener('abort', finish, { once: true });
		});
	}
}|}]

(** Runs with a signal that aborts once the process is asked to stop or nobody reads its output. *)
let until_stopped : (signal -> unit Later.t) -> unit Later.t =
  [%mel.raw
    {|async (run) => {
	const controller = new AbortController();
	const stop = () => controller.abort();
	process.on('SIGINT', stop).on('SIGTERM', stop);
	process.stdout.on('error', stop);
	try {
		await run(controller.signal);
	} finally {
		process.off('SIGINT', stop).off('SIGTERM', stop);
	}
}|}]

(** Ticks every [interval] seconds until the process is asked to stop. *)
let watch db ~interval ~each =
  let work () = Later.map each (tick db ~dry_run:false ~consumer:None ~within:None) in
  until_stopped (repeat work interval)
