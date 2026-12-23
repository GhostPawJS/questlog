(** Prerequisites: one quest has to succeed before another becomes available. *)

(** SQL that holds while an unfinished prerequisite blocks the quest with this id. *)
let blocks id =
  "EXISTS (SELECT 1 FROM quest_unlocks qu JOIN quests blocker ON blocker.id = qu.from_quest_id \
   WHERE qu.to_quest_id = " ^ id
  ^ " AND qu.deleted_at IS NULL AND blocker.deleted_at IS NULL AND NOT (blocker.resolved_at IS NOT \
     NULL AND blocker.success = 1))"

let c_blocker = Db.col 0 "id"

(** The quests that still have to succeed before this one. *)
let blockers db id =
  Db.all db
    "SELECT blocker.id FROM quest_unlocks qu JOIN quests blocker ON blocker.id = qu.from_quest_id \
     WHERE qu.to_quest_id = ? AND qu.deleted_at IS NULL AND blocker.deleted_at IS NULL AND NOT \
     (blocker.resolved_at IS NOT NULL AND blocker.success = 1) ORDER BY blocker.id"
    [ Db.of_int id ]
    (fun row -> Db.int row c_blocker)

(** Whether following unlocks from [start] arrives at [target]. *)
let leads_to db start target =
  Option.is_some
    (Db.one db
       "WITH RECURSIVE reached(id) AS (VALUES(?) UNION SELECT u.to_quest_id FROM reached JOIN \
        quest_unlocks u ON u.from_quest_id = reached.id WHERE u.deleted_at IS NULL) SELECT 1 AS \
        found FROM reached WHERE id = ? LIMIT 1"
       [ Db.of_int start; Db.of_int target ]
       (fun _ -> true))

let add db ~from_quest ~to_quest ~now =
  Check.quest db from_quest;
  Check.quest db to_quest;
  if from_quest = to_quest then Fault.other "A quest cannot unlock itself.";
  if leads_to db to_quest from_quest then Fault.other "Unlock would create a cycle.";
  Db.run db "INSERT INTO quest_unlocks (from_quest_id, to_quest_id, created_at) VALUES (?, ?, ?)"
    [ Db.of_int from_quest; Db.of_int to_quest; Db.of_real now ]

let remove db ~from_quest ~to_quest ~now =
  Db.run db
    "UPDATE quest_unlocks SET deleted_at = ? WHERE from_quest_id = ? AND to_quest_id = ? AND \
     deleted_at IS NULL"
    [ Db.of_real now; Db.of_int from_quest; Db.of_int to_quest ]

(** Makes these quests the only prerequisites of [to_quest]. *)
let replace db ~to_quest from_quests ~now =
  Db.transaction db (fun () ->
      Db.run db
        "UPDATE quest_unlocks SET deleted_at = ? WHERE to_quest_id = ? AND deleted_at IS NULL"
        [ Db.of_real now; Db.of_int to_quest ];
      let added = Tbl.create () in
      List.iter
        (fun from_quest ->
          if not (Tbl.mem added from_quest) then (
            Tbl.set added from_quest true;
            add db ~from_quest ~to_quest ~now))
        from_quests)
