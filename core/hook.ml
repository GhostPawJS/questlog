(** Webhook targets: who is told about which events. *)

let events =
  [ "quest.due"; "quest.overdue"; "quest.unblocked"; "repeatable.spawned"; "rumor.captured" ]

type draft = {
  url : string;
  tag : string option;
  events : string list option;  (** all of them if not given *)
  min_gap : float option;  (** seconds between two wakes *)
  secret : string option;
}

let check_url text =
  match Url.parse text with
  | None -> Fault.other "Expected an HTTP or HTTPS URL"
  | Some url ->
      let scheme = Url.scheme url in
      if scheme <> "http:" && scheme <> "https:" then
        Fault.other ("unsupported scheme " ^ scheme ^ "; use http or https");
      if Url.has_credentials url then
        Fault.other
          "URL userinfo is not supported; use a custom header (--header or --header-stdin) or a \
           query key instead";
      Url.href url

let refuse_event name = Fault.other ("unknown event " ^ name ^ "; valid: " ^ Text.concat ", " events)

let check_events chosen =
  if List.is_empty chosen then refuse_event "(empty)";
  List.iter (fun event -> if not (List.mem event events) then refuse_event event) chosen

let is_count value = Num.is_safe value && value >= 0.

(** Adds a target; answers its id and its secret, which is shown only now. *)
let add db draft ~now =
  let url = check_url draft.url in
  let min_gap = Option.value draft.min_gap ~default:60. in
  if not (is_count min_gap) then
    Fault.other ("Min gap " ^ Num.to_string min_gap ^ " must be a nonnegative integer");
  let events = Option.value draft.events ~default:events in
  check_events events;
  let tag = Option.map Tag.normalize draft.tag in
  if tag = Some "" then
    Fault.other ("Expected a tag name: " ^ Json.print (Json.text (Option.get draft.tag)));
  let secret = match draft.secret with Some secret -> secret | None -> Crypto.random_hex 32 in
  if Text.is_blank secret then Fault.other "Expected a nonempty signing secret";
  let id =
    Db.insert db
      "INSERT INTO hook_targets(url, secret, tag, events, min_gap, created_at) VALUES (?, ?, ?, ?, \
       ?, ?)"
      [
        Db.of_text url;
        Db.of_text secret;
        Db.of_text_opt tag;
        Db.of_text (Json.print (Json.list Json.text events));
        Db.of_real min_gap;
        Db.of_real now;
      ]
  in
  (id, secret)

let set_headers db id headers =
  Db.run db "UPDATE hook_targets SET headers = ? WHERE id = ?"
    [ Db.of_text (Json.print headers); Db.of_int id ]

let remove db id =
  Db.transaction db (fun () ->
      let delete sql = Db.run db sql [ Db.of_int id ] in
      delete "DELETE FROM hook_assignments WHERE target_id = ?";
      delete "DELETE FROM hook_deliveries WHERE target_id = ?";
      delete "DELETE FROM hook_targets WHERE id = ?")

let c_id = Db.col 0 "id"

let exists db id =
  Option.is_some
    (Db.one db "SELECT id FROM hook_targets WHERE id = ?"
       [ Db.of_int id ]
       (fun row -> Db.int row c_id))

(* {1 Listing} *)

type t = {
  id : int;
  header_names : string list;
  shown_url : string;  (** without credentials, query and fragment, which may hold secrets *)
  only_tag : string option;
  wanted : Json.t;
  gap : float;
  created_at : float;
  last_wake : float option;
  pending : int;
  failed : int;
}

let c_url = Db.col 1 "url"
let c_headers = Db.col 2 "headers"
let c_tag = Db.col 3 "tag"
let c_events = Db.col 4 "events"
let c_gap = Db.col 5 "min_gap"
let c_created = Db.col 6 "created_at"
let c_wake = Db.col 7 "last_wake"
let c_pending = Db.col 8 "pending"
let c_failed = Db.col 9 "failed"

let shown_url text =
  match Url.parse text with Some url -> Url.bare url | None -> Fault.other "Invalid URL"

let list db =
  Db.all db
    "SELECT id, url, headers, tag, events, min_gap, created_at, last_wake, (SELECT COUNT(*) FROM \
     hook_assignments a LEFT JOIN hook_deliveries d ON d.id = a.delivery_id WHERE a.target_id = \
     t.id AND (a.delivery_id IS NULL OR d.status = 'pending')) AS pending, (SELECT COUNT(*) FROM \
     hook_deliveries d WHERE d.target_id = t.id AND d.status = 'failed') AS failed FROM \
     hook_targets t ORDER BY id"
    [] (fun row ->
      {
        id = Db.int row c_id;
        header_names = List.map fst (Json.fields (Json.parse (Db.text row c_headers)));
        shown_url = shown_url (Db.text row c_url);
        only_tag = Db.text_opt row c_tag;
        wanted = Json.parse (Db.text row c_events);
        gap = Db.real row c_gap;
        created_at = Db.real row c_created;
        last_wake = Db.real_opt row c_wake;
        pending = Db.int row c_pending;
        failed = Db.int row c_failed;
      })

(* {1 Headers} *)

let is_name_letter code =
  (code >= 97 && code <= 122)
  || (code >= 48 && code <= 57)
  || List.mem code [ 33; 35; 36; 37; 38; 39; 42; 43; 45; 46; 94; 95; 96; 124; 126 ]

let is_name text =
  let rec check index =
    index = Text.length text || (is_name_letter (Text.code text index) && check (index + 1))
  in
  text <> "" && check 0

(** Reads lines like [Name: value]. No complaint repeats a value, as it may be a secret. *)
let parse_headers lines =
  let add fields line =
    let malformed () = Fault.other "Invalid header name; use Name: value" in
    let colon = match Text.index line ":" with Some at when at > 0 -> at | _ -> malformed () in
    let name = Text.lowercase (Text.trim (Text.sub line 0 colon)) in
    if not (is_name name) then malformed ();
    if
      List.mem name [ "host"; "content-length"; "content-type" ]
      || Text.starts_with name "x-questlog-"
    then Fault.other ("Reserved header name: " ^ name);
    let value = Text.trim (Text.sub line (colon + 1) (Text.length line - colon - 1)) in
    if List.exists (Text.contains value) [ "\r"; "\n"; "\000" ] then
      Fault.other "Invalid header value";
    Json.assign fields name (Json.text value)
  in
  Json.record (List.fold_left add [] lines)

(* {1 Label} *)

let c_label = Db.col 0 "label"
let c_file = Db.col 0 "file"

(** The name of the file without folder and extension. *)
let name_of path =
  let path = if Host.is_windows () then Text.replace_all path "\\" "/" else path in
  let base = List.fold_left (fun _ part -> part) path (Text.split path "/") in
  match List.rev (Text.split base ".") with
  | _ :: (_ :: _ as rest) when Text.concat "." (List.rev rest) <> "" ->
      Text.concat "." (List.rev rest)
  | _ -> base

(** What the database is called in deliveries; [name] sets it. Without any, that is the name of its
    file, or of [source]. *)
let label ?source db name =
  Option.iter
    (fun name ->
      if Text.is_blank name then Fault.other "Expected a nonempty database label";
      Db.run db
        "INSERT INTO hook_settings(id, label) VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET label = \
         excluded.label"
        [ Db.of_text name ])
    name;
  let saved =
    Db.one db "SELECT label FROM hook_settings WHERE id = 1" [] (fun row -> Db.text row c_label)
  in
  match saved with
  | Some label -> label
  | None -> (
      let file () =
        Option.join
          (Db.one db "SELECT file FROM pragma_database_list WHERE name = 'main'" [] (fun row ->
               Db.text_opt row c_file))
      in
      match match source with None -> file () | given -> given with
      | None | Some "" -> "questlog"
      | Some path -> name_of path)
