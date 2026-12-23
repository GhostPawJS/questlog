(** Addresses on the web. *)

type t

let parse : string -> t option = [%mel.raw "text => URL.parse(text) ?? undefined"]

(** With the colon: [https:]. *)
external scheme : t -> string = "protocol" [@@mel.get]

external href : t -> string = "href" [@@mel.get]

let has_credentials : t -> bool = [%mel.raw "url => url.username !== '' || url.password !== ''"]

(** The address without credentials, query and fragment. *)
let bare : t -> string =
  [%mel.raw
    {|url => {
	url.username = '';
	url.password = '';
	url.search = '';
	url.hash = '';
	return url.href;
}|}]
