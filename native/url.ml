(** Addresses on the web, read like the [URL] class of JavaScript does. Of international names, only
    letter case, full-width letters and dots are normalized before they are encoded. *)

type t = {
  scheme : string;
  has_credentials : bool;
  host : string;
  port : string;  (** empty for the usual one *)
  path : string;
  query : string option;
  fragment : string option;
}

exception Bad

let fail () = raise Bad
let scheme url = url.scheme ^ ":"
let has_credentials url = url.has_credentials

let bare url =
  url.scheme ^ "://" ^ url.host
  ^ (if url.port = "" then "" else ":" ^ url.port)
  ^ url.path

let href url =
  let part sign = Option.fold ~none:"" ~some:(fun text -> sign ^ text) in
  bare url ^ part "?" url.query ^ part "#" url.fragment

let encode also text =
  let buffer = Buffer.create (String.length text + 16) in
  String.iter
    (fun c ->
      if c <= ' ' || c > '~' || String.contains also c then
        Printf.bprintf buffer "%%%02X" (Char.code c)
      else Buffer.add_char buffer c)
    text;
  Buffer.contents buffer

let digit base c =
  let value =
    match c with
    | '0' .. '9' -> Char.code c - 48
    | 'a' .. 'f' -> Char.code c - 87
    | 'A' .. 'F' -> Char.code c - 55
    | _ -> 99
  in
  if value < base then Some value else None

let decode text =
  let size = String.length text in
  let buffer = Buffer.create size in
  let rec go at =
    if at < size then
      let pair =
        if text.[at] = '%' && at + 2 < size then (digit 16 text.[at + 1], digit 16 text.[at + 2])
        else (None, None)
      in
      match pair with
      | Some high, Some low ->
          Buffer.add_char buffer (Char.chr ((16 * high) + low));
          go (at + 3)
      | _ ->
          Buffer.add_char buffer text.[at];
          go (at + 1)
  in
  go 0;
  Buffer.contents buffer

(* {1 Hosts} *)

(** RFC 3492, for one label. *)
let punycode codes =
  let buffer = Buffer.create 32 in
  let basic = List.filter (fun code -> code < 128) codes in
  List.iter (fun code -> Buffer.add_char buffer (Char.chr code)) basic;
  let known = List.length basic in
  if known > 0 then Buffer.add_char buffer '-';
  let letter value = Char.chr (if value < 26 then value + 97 else value + 22) in
  let adapt delta count first =
    let delta = if first then delta / 700 else delta / 2 in
    let rec go delta k = if delta > 455 then go (delta / 35) (k + 36) else k + (36 * delta / (delta + 38)) in
    go (delta + (delta / count)) 0
  in
  let rec number value k bias =
    let limit = max 1 (min 26 (k - bias)) in
    if value < limit then Buffer.add_char buffer (letter value)
    else (
      Buffer.add_char buffer (letter (limit + ((value - limit) mod (36 - limit))));
      number ((value - limit) / (36 - limit)) (k + 36) bias)
  in
  let rec go next delta bias handled =
    if handled < List.length codes then (
      let code = List.fold_left (fun low c -> if c >= next && c < low then c else low) max_int codes in
      let delta = ref (delta + ((code - next) * (handled + 1))) in
      let bias = ref bias and handled = ref handled in
      List.iter
        (fun c ->
          if c < code then incr delta;
          if c = code then (
            number !delta 36 !bias;
            bias := adapt !delta (!handled + 1) (!handled = known);
            delta := 0;
            incr handled))
        codes;
      go (code + 1) (!delta + 1) !bias !handled)
  in
  go 128 0 72 known;
  Buffer.contents buffer

let ascii_name name =
  let folded = Buffer.create 32 in
  Unicode.fold
    (fun () code ->
      match code with
      | 0x3002 | 0xff0e | 0xff61 -> Buffer.add_char folded '.'
      | 0xad | 0x200b | 0x2060 | 0xfeff -> ()
      | 0xfffd -> fail ()
      | code when code >= 0xff01 && code <= 0xff5e -> Unicode.add folded (code - 0xfee0)
      | code -> Unicode.add folded code)
    () name;
  let name = Unicode.lowercase (Buffer.contents folded) in
  let label text =
    if String.for_all (fun c -> c < '\128') text then text
    else "xn--" ^ punycode (List.rev (Unicode.fold (fun codes code -> code :: codes) [] text))
  in
  String.concat "." (List.map label (String.split_on_char '.' name))

let is_forbidden c =
  c <= ' ' || c = '\127' || String.contains "#/:<>?@[\\]^|%" c

(** A part of an IPv4 address: decimal, or octal or hexadecimal with a prefix. *)
let ipv4_number text =
  let size = String.length text in
  let read base from =
    let rec go at value =
      if at = size then value
      else
        match digit base text.[at] with
        | Some digit -> go (at + 1) (min (1 lsl 40) ((value * base) + digit))
        | None -> fail ()
    in
    go from 0
  in
  if text = "" then fail ()
  else if size >= 2 && text.[0] = '0' && (text.[1] = 'x' || text.[1] = 'X') then read 16 2
  else if size >= 2 && text.[0] = '0' then read 8 1
  else read 10 0

(** Whether a name ends in a number, so it has to be an IPv4 address. *)
let labels_of_address name =
  let labels =
    match List.rev (String.split_on_char '.' name) with
    | "" :: (_ :: _ as rest) -> List.rev rest
    | reversed -> List.rev reversed
  in
  let last = List.nth labels (List.length labels - 1) in
  let is_number =
    Text.is_digits last
    || String.starts_with ~prefix:"0x" last
       && match ipv4_number last with _ -> true | exception Bad -> false
  in
  if is_number then Some labels else None

let ipv4 labels =
  let count = List.length labels in
  if count > 4 then fail ();
  let numbers = List.map ipv4_number labels in
  let address =
    List.fold_left ( + ) 0
      (List.mapi
         (fun index number ->
           let is_last = index = count - 1 in
           let limit = if is_last then 1 lsl (8 * (5 - count)) else 256 in
           if number >= limit then fail ();
           if is_last then number else number lsl (8 * (3 - index)))
         numbers)
  in
  String.concat "."
    (List.map (fun shift -> string_of_int ((address lsr shift) land 255)) [ 24; 16; 8; 0 ])

let ipv6 text =
  let group part =
    if part = "" || String.length part > 4 then fail ();
    String.fold_left
      (fun value c -> match digit 16 c with Some d -> (16 * value) + d | None -> fail ())
      0 part
  in
  let quad part =
    let number text =
      let size = String.length text in
      if (not (Text.is_digits text)) || size > 3 || (size > 1 && text.[0] = '0') then fail ();
      let value = int_of_string text in
      if value > 255 then fail ();
      value
    in
    match List.map number (String.split_on_char '.' part) with
    | [ a; b; c; d ] -> [ (256 * a) + b; (256 * c) + d ]
    | _ -> fail ()
  in
  let rec groups = function
    | [] -> []
    | [ last ] when String.contains last '.' -> quad last
    | part :: rest -> group part :: groups rest
  in
  let half text = if text = "" then [] else groups (String.split_on_char ':' text) in
  let all =
    match Text.index text "::" with
    | None -> half text
    | Some at ->
        let before = String.sub text 0 at in
        if String.contains before '.' then fail ();
        let before = half before in
        let after = half (String.sub text (at + 2) (String.length text - at - 2)) in
        let missing = 8 - List.length before - List.length after in
        if missing < 1 then fail ();
        before @ List.init missing (fun _ -> 0) @ after
  in
  if List.length all <> 8 then fail ();
  let numbers = Array.of_list all in
  (* The first longest run of at least two zeros is left out. *)
  let rec run at = if at < 8 && numbers.(at) = 0 then 1 + run (at + 1) else 0 in
  let start, length =
    List.fold_left
      (fun (start, longest) at -> if run at > longest then (at, run at) else (start, longest))
      (8, 1)
      [ 0; 1; 2; 3; 4; 5; 6; 7 ]
  in
  let show from upto =
    String.concat ":" (List.init (max 0 (upto - from)) (fun i -> Printf.sprintf "%x" numbers.(from + i)))
  in
  if start = 8 then "[" ^ show 0 8 ^ "]" else "[" ^ show 0 start ^ "::" ^ show (start + length) 8 ^ "]"

let host_of text =
  if String.starts_with ~prefix:"[" text then
    if String.ends_with ~suffix:"]" text then ipv6 (String.sub text 1 (String.length text - 2))
    else fail ()
  else
    let name = ascii_name (Unicode.of_bytes (decode text)) in
    if name = "" || String.exists is_forbidden name then fail ();
    match labels_of_address name with Some labels -> ipv4 labels | None -> name

(* {1 The other parts} *)

(** The name and the port of [host:port]. *)
let split_port text =
  let from = Option.value (String.rindex_opt text ']') ~default:0 in
  match String.index_from_opt text from ':' with
  | None -> (text, "")
  | Some at -> (String.sub text 0 at, String.sub text (at + 1) (String.length text - at - 1))

let port_of scheme text =
  if text = "" then ""
  else if not (Text.is_digits text) then fail ()
  else
    let number = Num.of_text text in
    if number > 65535. then fail ();
    match (scheme, Num.to_string number) with
    | ("http" | "ws"), "80" | ("https" | "wss"), "443" | "ftp", "21" -> ""
    | _, port -> port

let path_of text =
  let is_dot part = List.mem (String.lowercase_ascii part) [ "."; "%2e" ] in
  let is_up part = List.mem (String.lowercase_ascii part) [ ".."; ".%2e"; "%2e."; "%2e%2e" ] in
  let rec go kept = function
    | [] -> List.rev kept
    | part :: rest ->
        let kept = if is_up part then match kept with _ :: kept -> kept | [] -> [] else kept in
        if is_up part || is_dot part then go (if List.is_empty rest then "" :: kept else kept) rest
        else go (encode "\"#<>?`{}^" part :: kept) rest
  in
  "/" ^ String.concat "/" (go [] (String.split_on_char '/' text))

let cut text sign =
  match String.index_opt text sign with
  | None -> (text, None)
  | Some at -> (String.sub text 0 at, Some (String.sub text (at + 1) (String.length text - at - 1)))

let scheme_of text =
  match String.index_opt text ':' with
  | None -> fail ()
  | Some at ->
      let scheme = String.lowercase_ascii (String.sub text 0 at) in
      let is_letter c = c >= 'a' && c <= 'z' in
      let is_valid c = is_letter c || (c >= '0' && c <= '9') || String.contains "+-." c in
      if scheme = "" || (not (is_letter scheme.[0])) || not (String.for_all is_valid scheme) then
        fail ();
      (scheme, String.sub text (at + 1) (String.length text - at - 1))

let read text =
  let is_blank c = c <= ' ' in
  let size = String.length text in
  let rec first at = if at < size && is_blank text.[at] then first (at + 1) else at in
  let rec last at = if at > 0 && is_blank text.[at - 1] then last (at - 1) else at in
  let start = first 0 in
  let text = String.sub text start (max 0 (last size - start)) in
  let text =
    String.of_seq (Seq.filter (fun c -> c <> '\t' && c <> '\n' && c <> '\r') (String.to_seq text))
  in
  let scheme, rest = scheme_of text in
  let rest, fragment = cut rest '#' in
  let rest, query = cut rest '?' in
  let is_special = List.mem scheme [ "http"; "https"; "ws"; "wss"; "ftp" ] in
  let rest = if is_special then String.map (fun c -> if c = '\\' then '/' else c) rest else rest in
  if is_special || (String.starts_with ~prefix:"//" rest && scheme <> "file") then (
    let rec slashes at = if at < String.length rest && rest.[at] = '/' then slashes (at + 1) else at in
    let start = if is_special then slashes 0 else 2 in
    let rest = String.sub rest start (String.length rest - start) in
    let authority, path = cut rest '/' in
    let credentials, address =
      match String.rindex_opt authority '@' with
      | None -> ("", authority)
      | Some at ->
          let address = String.sub authority (at + 1) (String.length authority - at - 1) in
          if address = "" then fail ();
          (String.sub authority 0 at, address)
    in
    let name, port = split_port address in
    let host =
      if is_special then host_of name
      else if name = "" && port = "" && not (String.contains address ':') then ""
      else if String.starts_with ~prefix:"[" name then host_of name
      else if name = "" || String.exists (fun c -> c <> '%' && is_forbidden c) name then fail ()
      else name
    in
    {
      scheme;
      has_credentials = credentials <> "" && credentials <> ":";
      host;
      port = port_of scheme port;
      path = path_of (Option.value path ~default:"");
      query = Option.map (encode "\"#<>'") query;
      fragment = Option.map (encode "\"<>`") fragment;
    })
  else { scheme; has_credentials = false; host = ""; port = ""; path = rest; query; fragment }

let parse text = match read (Unicode.well_formed text) with url -> Some url | exception Bad -> None
