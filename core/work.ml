(** Taking on quests. *)

type draft = {
  title : string;
  objective : string;
  created_at : float option;  (** counts more than the time given to {!create} *)
  questline_id : int option;
  source_rumor_id : int option;
  spawned_by_quest_id : int option;
  spawned_from_repeatable_id : int option;
  spawned_for_at : float option;
  estimate_seconds : float option;
  not_before_at : float option;
  due_at : float option;
  scheduled_start_at : float option;
  scheduled_end_at : float option;
  all_day : bool;
  tags : string list;
  rewards : Reward.draft list;
}

let insert db draft ~title ~objective ~now =
  Db.insert db
    "INSERT INTO quests (questline_id, source_rumor_id, spawned_by_quest_id, \
     spawned_from_repeatable_id, spawned_for_at, title, objective, created_at, updated_at, \
     effort_seconds, estimate_seconds, not_before_at, due_at, scheduled_start_at, \
     scheduled_end_at, all_day) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, ?, ?, ?, ?, ?, ?)"
    [
      Db.of_int_opt draft.questline_id;
      Db.of_int_opt draft.source_rumor_id;
      Db.of_int_opt draft.spawned_by_quest_id;
      Db.of_int_opt draft.spawned_from_repeatable_id;
      Db.of_real_opt draft.spawned_for_at;
      Db.of_text title;
      Db.of_text objective;
      Db.of_real now;
      Db.of_real now;
      Db.of_real_opt draft.estimate_seconds;
      Db.of_real_opt draft.not_before_at;
      Db.of_real_opt draft.due_at;
      Db.of_real_opt draft.scheduled_start_at;
      Db.of_real_opt draft.scheduled_end_at;
      Db.of_bool draft.all_day;
    ]

let is_milliseconds at = Num.is_safe at && at >= 1e12

let create db draft ~now =
  Db.transaction db (fun () ->
      (match draft.created_at with
      | Some at when not (is_milliseconds at) ->
          Fault.other
            "createdAt must be an integer in epoch milliseconds (at least 1e12); pass \
             milliseconds, not seconds."
      | _ -> ());
      let now = Option.value draft.created_at ~default:now in
      let title = Check.not_empty draft.title "Quest title" in
      let objective = Check.not_empty draft.objective "Quest objective" in
      Option.iter (Check.questline db) draft.questline_id;
      Option.iter (Check.rumor db) draft.source_rumor_id;
      Option.iter (Check.quest db) draft.spawned_by_quest_id;
      Option.iter (Check.repeatable db) draft.spawned_from_repeatable_id;
      ignore (Check.not_negative draft.estimate_seconds "Quest estimate");
      let id = insert db draft ~title ~objective ~now in
      if not (List.is_empty draft.tags) then Tag.replace db Quest id draft.tags ~now;
      if not (List.is_empty draft.rewards) then Reward.replace db Quest id draft.rewards ~now;
      Quest.get db id)

type followup = { quest : draft; unlocks_parent : bool }

(** Gives up on a quest and takes on others in its place, or leaves everything as it was. *)
let abandon_for db id outcome followups ~now =
  Db.transaction db (fun () ->
      let abandoned = Quest.abandon db id outcome ~now in
      let create { quest; _ } =
        let questline_id =
          match quest.questline_id with None -> abandoned.questline_id | own -> own
        in
        create db { quest with questline_id; spawned_by_quest_id = Some id } ~now
      in
      let created = List.map create followups in
      List.iter2
        (fun { unlocks_parent; _ } (quest : Quest.t) ->
          if unlocks_parent then Unlock.add db ~from_quest:quest.id ~to_quest:id ~now)
        followups created;
      (abandoned, created))
