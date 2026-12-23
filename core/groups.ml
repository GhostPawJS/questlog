(** Counting quests, and finding those that say the same. *)

(* {1 Counts} *)

(** What precedes the first colon of a title. *)
let prefix title =
  match Text.index title ":" with Some at -> Text.trim (Text.sub title 0 at) | None -> "(none)"

(** How many quests have each tag, or else each prefix; the most frequent first. *)
let tally quests ~by_tag =
  let counts = Tbl.create () in
  List.iter
    (fun (detail : Detail.t) ->
      List.iter
        (fun key -> Tbl.set counts key (1 + Option.value (Tbl.find counts key) ~default:0))
        (if by_tag then detail.tag_names else [ prefix detail.quest.title ]))
    quests;
  List.map
    (fun key -> (Text.sort_key key, key, Option.value (Tbl.find counts key) ~default:0))
    (Tbl.keys counts)
  |> List.stable_sort (fun (a, _, count_a) (b, _, count_b) ->
         if count_a <> count_b then Int.compare count_b count_a else Text.compare_keys a b)
  |> List.map (fun (_, key, count) -> (key, count))

(* {1 Duplicates} *)

(** Of [size] words, how many two titles have to share at least to be alike: 85 %. *)
let needed size = ((85 * size) + 99) / 100

let is_alike a b =
  let shared = List.length (List.filter (fun word -> List.mem word b) a) in
  let all = List.length a + List.length b - shared in
  float_of_int shared /. float_of_int all >= 0.85

(** The words of each title, each word once and rare ones first. *)
let rare_first titles =
  let words = List.map (fun title -> List.sort_uniq Text.compare (Text.tokens title)) titles in
  let counts = Tbl.create () in
  let count word = Option.value (Tbl.find counts word) ~default:0 in
  List.iter (List.iter (fun word -> Tbl.set counts word (count word + 1))) words;
  let rarer (count_a, a) (count_b, b) =
    if count_a <> count_b then Int.compare count_a count_b else Text.compare a b
  in
  List.map
    (fun words ->
      List.map snd (List.sort rarer (List.map (fun word -> (count word, word)) words)))
    words

(** Ids of quests with nearly the same titles, with the first of these titles. *)
let duplicates quests =
  let parents = Tbl.create () in
  let rec root id =
    match Tbl.find parents id with
    | Some parent when parent <> id ->
        let top = root parent in
        Tbl.set parents id top;
        top
    | _ -> id
  in
  let join a b = Tbl.set parents (root a) (root b) in
  let same = Tbl.create () and postings = Tbl.create () in
  let titles = rare_first (List.map (fun (detail : Detail.t) -> detail.quest.title) quests) in
  List.iter2
    (fun (detail : Detail.t) words ->
      let id = detail.quest.id in
      let key = Text.concat " " words in
      match Tbl.find same key with
      | Some other -> join id other
      | None ->
          Tbl.set same key id;
          (* Two sets this much alike have one of their rarest words in common. *)
          let size = List.length words in
          let telling = Slice.take (size - needed size + 1) words in
          let found word = Option.value (Tbl.find postings word) ~default:[] in
          List.iter
            (fun word ->
              List.iter
                (fun (other, others) ->
                  if root other <> root id && is_alike words others then join id other)
                (found word))
            telling;
          List.iter (fun word -> Tbl.set postings word ((id, words) :: found word)) telling)
    quests titles;
  let groups = Tbl.create () in
  List.iter
    (fun (detail : Detail.t) ->
      let id = detail.quest.id in
      let top = root id in
      let ids, title = Option.value (Tbl.find groups top) ~default:([], detail.quest.title) in
      Tbl.set groups top (id :: ids, title))
    quests;
  List.filter_map
    (fun top ->
      match Tbl.find groups top with
      | Some ((_ :: _ :: _ as ids), title) -> Some (List.rev ids, title)
      | _ -> None)
    (Tbl.keys groups)

(** The quests that belong to a group. *)
let members groups quests =
  let known = Tbl.create () in
  List.iter (fun (ids, _) -> List.iter (fun id -> Tbl.set known id true) ids) groups;
  List.filter (fun (detail : Detail.t) -> Tbl.mem known detail.quest.id) quests
