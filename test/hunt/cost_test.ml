(* Work must grow with the data at most as fast as the task does. *)

open Hunt.Unit
open Questlog_engine

let median work = median_ms ~runs:5 work
let now = Sample.start

(** Quests of the variety of a real questlog, some done, some late, a third with prerequisites. *)
let filled count =
  let db = Sample.fresh () in
  let words =
    [| "ship"; "review"; "karo"; "notes"; "friday"; "server"; "invoice"; "plan"; "berlin"; "tea" |]
  in
  let title i =
    let word k = words.(i / k mod Array.length words) in
    Printf.sprintf "%s %d: %s %s %d" (word 1) (i mod 97) (word 10) (word 100) i
  in
  Db.transaction db (fun () ->
      for i = 1 to count do
        let created = now -. (float_of_int (count - i) *. 60_000.) in
        let id =
          Sample.add db ~now:created
            ~tags:[ words.(i mod 10) ]
            ~due_at:(now +. (float_of_int ((i mod 200) - 100) *. Sample.hour))
            (title i)
        in
        if i mod 3 = 0 then Unlock.add db ~from_quest:(id - 1) ~to_quest:id ~now:created;
        if i mod 4 = 0 then ignore (Quest.finish db id "Done" ~now)
      done);
  db

let small = lazy (filled 1000)
let large = lazy (filled 8000)

(** Eight times the data may take [limit] times as long, where quadratic work would take 64 times.
    Another program can disturb a measurement but not several, so a bad one is repeated. *)
let rec is_linear ?(limit = 20.) ?(attempts = 4) name small large =
  let before = Float.max 0.05 (median small) and after = median large in
  if after > limit *. before then
    if attempts > 1 then is_linear ~limit ~attempts:(attempts - 1) name small large
    else fail (Printf.sprintf "%s: %.2f ms, then %.2f ms" name before after)

let grows name work =
  is_linear name (fun () -> work (Lazy.force small)) (fun () -> work (Lazy.force large))

let%test_unit "searches and lists [budget 10s: fills two databases]" =
  grows "search" (fun db -> ignore (Search.run db "karo ship" ~raw:false ~now));
  List.iter
    (fun view -> grows "a view" (fun db -> ignore (Detail.list db view Detail.everything ~now)))
    Detail.[ Available; Blocked; Overdue; Resolved; Due_within (now +. Sample.day) ];
  grows "due" (fun db -> ignore (Due.select db { Due.nothing_asked with within = Some "7d" } ~now))

let%test_unit "a round of the hooks [budget 10s: finds thousands of events]" =
  grows "tick" (fun db -> ignore (Tick.start db ~dry_run:true ~consumer:None ~within:None ~now))

let%test_unit "the review for duplicates [budget 10s: compares titles]" =
  let review = Option.get (Tools.find "review_questlog") in
  let input = Json.record [ ("view", Json.text "quests.duplicates") ] in
  let work db = ignore (Session.run_on db review input) in
  check "answers" (Tool.is_ok (Session.run_on (Lazy.force small) review input));
  check "8,000 quests in a moment" (median (fun () -> work (Lazy.force large)) < 1000.)

let%test "one quest among 8,000 is found at once" =
  let db = Lazy.force large in
  median (fun () ->
      for id = 1 to 100 do
        ignore (Detail.get db id ~now)
      done)
  < 60.

let%test_unit "a chain of 3,000 prerequisites is followed in a moment [budget 5s: 3,000 unlocks]" =
  Sample.with_db (fun db ->
      Db.transaction db (fun () ->
          for i = 1 to 3000 do
            let id = Sample.add db (Printf.sprintf "step %d" i) in
            if i > 1 then
              Db.run db
                "INSERT INTO quest_unlocks (from_quest_id, to_quest_id, created_at) VALUES (?, ?, \
                 ?)"
                [ Db.of_int (id - 1); Db.of_int id; Db.of_real now ]
          done);
      check "a cycle is seen"
        (match Unlock.add db ~from_quest:3000 ~to_quest:1 ~now with
        | () -> false
        | exception Fault.Other message -> message = "Unlock would create a cycle.");
      check "fast" (median (fun () -> ignore (Unlock.leads_to db 1 3000)) < 60.))

let%test "ten years of days in a zone take a moment" =
  let rule = Recurrence.parse "FREQ=DAILY" in
  median (fun () ->
      Recurrence.iter rule ~tz:(Some "Europe/Berlin") ~start:now
        ~until:(now +. (3650. *. Sample.day))
        (fun _ -> true))
  < 20.

let%test_unit "text work is linear [budget 5s: a megabyte, five ways]" =
  let text count = String.concat " " (List.init count (fun i -> "Müller-" ^ string_of_int i)) in
  let small = text 10_000 and large = text 80_000 in
  List.iter
    (fun (name, work) -> is_linear ~limit:24. name (fun () -> work small) (fun () -> work large))
    [
      ("tokens", fun text -> ignore (Text.tokens text));
      ("lowercase", fun text -> ignore (Text.lowercase text));
      ("replace", fun text -> ignore (Text.replace_all text "e" "ee"));
      ("JSON", fun text -> ignore (Json.parse (Json.print (Json.text text))));
      ("units", fun text -> ignore (Text.first 1000 text));
    ]
