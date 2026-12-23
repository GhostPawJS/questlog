(** Any JSON as indented text. *)

(** Text on one line: each run of line breaks becomes a blank. *)
let one_line text =
  match Text.split (Text.replace_all text "\r" "\n") "\n" with
  | first :: (_ :: _ as rest) ->
      let rec join = function
        | [] -> ""
        | [ last ] -> " " ^ last
        | "" :: rest -> join rest
        | part :: rest -> " " ^ part ^ join rest
      in
      first ^ join rest
  | _ -> text

let time_of key value =
  if not (Text.ends_with key "At" || Text.ends_with key "Wake") then None
  else
    let time =
      if Json.is_number value then Json.to_number value
      else if Json.is_text value && Moment.starts "dddd-dd-ddT" (Json.to_text value) then
        Clock.parse (Json.to_text value)
      else Num.nan
    in
    if Moment.is_time time then Some time else None

let scalar key value =
  if Json.is_nullish value then "-"
  else
    match time_of key value with
    | Some time -> Dates.show_exactly time
    | None -> ( match one_line (Json.display value) with "" -> "-" | text -> text)

let rec lines ~indent key value =
  if Json.is_array value then
    match Json.items value with
    | [] -> [ indent ^ "none" ]
    | items when not (List.exists Json.is_container items) ->
        [ indent ^ Text.concat ", " (List.map (scalar key) items) ]
    | items ->
        Slice.concat
          (List.mapi
             (fun index item ->
               let shown = lines ~indent key item in
               if index = 0 then shown else "" :: shown)
             items)
  else if Json.is_object value then
    match Json.fields value with
    | [] -> [ indent ^ "-" ]
    | fields -> Slice.concat_map (fun (name, item) -> field ~indent name item) fields
  else [ indent ^ scalar key value ]

and field ~indent name item =
  if not (Json.is_container item) then [ indent ^ name ^ ": " ^ scalar name item ]
  else
    match lines ~indent:(indent ^ "  ") name item with
    | [ only ] when Json.is_array item -> [ indent ^ name ^ ": " ^ Text.trim only ]
    | nested -> (indent ^ name ^ ":") :: nested

let show value =
  if Json.is_nullish value then "-"
  else if Json.is_array value && List.is_empty (Json.items value) then "None"
  else Text.concat "\n" (lines ~indent:"" "" value)
