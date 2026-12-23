(** The world's time zones, as [Intl] knows them. *)

type t

(* Building a formatter takes as long as forty answers. Between two changes that cancel each other
   out, there have always been more than six days. So where both ends of such a span agree, all of
   it does. *)
let find : string -> t option =
  [%mel.raw
    {|(() => {
	const SPAN = 518_400_000;
	const zones = new Map();
	const create = name => {
		const format = new Intl.DateTimeFormat('en-US', { timeZone: name, timeZoneName: 'longOffset' });
		const spans = new Map();
		const ask = time => {
			const text = format.format(time);
			const at = text.indexOf('GMT') + 3;
			if (at === text.length) return 0;
			const [hours, minutes, seconds = 0] = text.slice(at + 1).split(':');
			const ahead = (hours * 3600 + minutes * 60 + Number(seconds)) * 1000;
			return text[at] === '-' ? -ahead : ahead;
		};
		const edge = index => {
			let ahead = spans.get(index);
			if (ahead === undefined) spans.set(index, (ahead = ask(index * SPAN)));
			return ahead;
		};
		return time => {
			const index = Math.floor(time / SPAN);
			const ahead = edge(index);
			return ahead === edge(index + 1) ? ahead : ask(time);
		};
	};
	return name => {
		let zone = zones.get(name);
		if (zone === undefined) {
			try {
				zone = create(name);
			} catch {
				return undefined;
			}
			zones.set(name, zone);
		}
		return zone;
	};
})()|}]

(** Milliseconds that clocks in the zone are ahead of UTC at an instant. *)
let offset : t -> float -> float = [%mel.raw "(zone, time) => zone(time)"]
