(** The time zone of this process. *)

type date

external date : float -> date = "Date" [@@mel.new]
external behind : date -> float = "getTimezoneOffset" [@@mel.send]

(** Milliseconds local time is ahead of UTC at an instant. *)
let offset time = behind (date time) *. -60_000.

(** Short British zone name: [CET], [UTC], [GMT+5:30]. *)
let label : float -> string =
  [%mel.raw
    {|time => new Intl.DateTimeFormat('en-GB', { timeZoneName: 'short' })
	.formatToParts(time).find(part => part.type === 'timeZoneName')?.value ?? ''|}]
