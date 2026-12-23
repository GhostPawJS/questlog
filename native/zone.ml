(** The time zone of this process. *)

external seconds : (float[@unboxed]) -> (float[@unboxed])
  = "questlog_no_bytecode" "questlog_zone_offset"
[@@noalloc]

external real_path : string -> string = "questlog_realpath"

(** The IANA name in the path of a zone file. *)
let of_path path =
  let folder = "zoneinfo/" in
  Option.map
    (fun at ->
      let start = at + String.length folder in
      String.sub path start (String.length path - start))
    (Text.index path folder)

(** The zone of a process that is set to it. For the names of Greenwich that JavaScript takes for
    UTC, its own [Date] still says GMT. *)
let named = function
  | "GMT" | "GMT0" | "GMT+0" | "GMT-0" | "Etc/GMT" -> Zones.find "Greenwich"
  | name -> Zones.find name

let find () =
  match Sys.getenv_opt "TZ" with
  | None ->
      let path =
        match real_path "/etc/localtime" with
        | path -> path
        | exception error when Fault.is_own error -> ""
      in
      Option.bind (of_path path) named
  | Some name ->
      let name =
        if String.starts_with ~prefix:":" name then String.sub name 1 (String.length name - 1)
        else name
      in
      named (Option.value (of_path name) ~default:name)

type t =
  | Known of Zones.t
  | System  (** rules like [EST5EDT,M3.2.0,M11.1.0] are left to the system *)

let zone = Atomic.make None

let current () =
  match Atomic.get zone with
  | Some zone -> zone
  | None ->
      let found = match find () with Some zone -> Known zone | None -> System in
      Atomic.set zone (Some found);
      found

(** Milliseconds local time is ahead of UTC at an instant. *)
let offset time =
  match current () with
  | Known zone -> Zones.offset zone time
  | System -> seconds (floor (time /. 1000.)) *. 1000.

(** Short British zone name: [CET], [UTC], [GMT+5:30]. *)
let label time =
  match current () with
  | Known zone -> Zones.label zone time
  | System ->
      let minutes = int_of_float (offset time /. 60_000.) in
      let hours = abs minutes / 60 and rest = abs minutes mod 60 in
      (if minutes < 0 then "GMT-" else "GMT+")
      ^ string_of_int hours
      ^ if rest = 0 then "" else Printf.sprintf ":%02d" rest
