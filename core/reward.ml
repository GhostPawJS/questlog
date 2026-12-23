(** What finishing a quest earns. *)

type t = {
  id : int;
  quest_id : int;
  kind : string;
  name : string;
  description : string option;
  quantity : float option;
  created_at : float;
  claimed_at : float option;
  deleted_at : float option;
}

type draft = {
  new_kind : string;
  new_name : string;
  new_description : string option;
  new_quantity : float option;
}

let columns =
  "id, quest_id, kind, name, description, quantity, created_at, claimed_at, deleted_at"

let c_id = Db.col 0 "id"
let c_quest = Db.col 1 "quest_id"
let c_kind = Db.col 2 "kind"
let c_name = Db.col 3 "name"
let c_description = Db.col 4 "description"
let c_quantity = Db.col 5 "quantity"
let c_created = Db.col 6 "created_at"
let c_claimed = Db.col 7 "claimed_at"
let c_deleted = Db.col 8 "deleted_at"

let of_row row =
  {
    id = Db.int row c_id;
    quest_id = Db.int row c_quest;
    kind = Db.text row c_kind;
    name = Db.text row c_name;
    description = Db.text_opt row c_description;
    quantity = Db.real_opt row c_quantity;
    created_at = Db.real row c_created;
    claimed_at = Db.real_opt row c_claimed;
    deleted_at = Db.real_opt row c_deleted;
  }

let get db id =
  match
    Db.one db
      ("SELECT " ^ columns ^ " FROM quest_rewards WHERE id = ? AND deleted_at IS NULL")
      [ Db.of_int id ] of_row
  with
  | Some reward -> reward
  | None -> Check.missing "Quest reward" id

(** The parameters for the kind, name, description and quantity of a draft. *)
let values draft =
  let kind = Check.not_empty draft.new_kind "Reward kind" in
  let name = Check.not_empty draft.new_name "Reward name" in
  let quantity = Check.not_negative draft.new_quantity "Reward quantity" in
  [
    Db.of_text kind;
    Db.of_text name;
    Db.of_text_opt (Check.optional draft.new_description);
    Db.of_real_opt quantity;
  ]

let table = function Tag.Quest -> "quest_rewards" | Repeatable -> "repeatable_quest_rewards"

let insert db owner id draft ~now =
  Db.insert db
    ("INSERT INTO " ^ table owner ^ " (" ^ Tag.key owner
   ^ ", kind, name, description, quantity, created_at) VALUES (?, ?, ?, ?, ?, ?)")
    ((Db.of_int id :: values draft) @ [ Db.of_real now ])

let replace db owner id drafts ~now =
  Db.run db
    ("UPDATE " ^ table owner ^ " SET deleted_at = ? WHERE " ^ Tag.key owner
   ^ " = ? AND deleted_at IS NULL")
    [ Db.of_real now; Db.of_int id ];
  List.iter (fun draft -> ignore (insert db owner id draft ~now)) drafts

(* {1 Changes by callers} *)

let add db quest_id draft ~now =
  Check.quest db quest_id;
  get db (insert db Quest quest_id draft ~now)

(** An unclaimed reward, for a change that [refusal] forbids once it is claimed. *)
let unclaimed db id refusal =
  let reward = get db id in
  if Option.is_some reward.claimed_at then Fault.other refusal;
  reward

let update db id draft ~now =
  let current = unclaimed db id "Claimed rewards cannot be updated." in
  let values = values draft in
  Db.atomically db (fun () ->
      Db.run db
        "UPDATE quest_rewards SET kind = ?, name = ?, description = ?, quantity = ? WHERE id = ? \
         AND deleted_at IS NULL"
        (values @ [ Db.of_int id ]);
      Tag.touch db Quest current.quest_id ~now;
      get db id)

let claim db id ~now =
  let reward = unclaimed db id "Reward has already been claimed." in
  if Quest.state (Quest.get db reward.quest_id) <> Done then
    Fault.other "Rewards can only be claimed for successfully resolved quests.";
  Db.run db
    "UPDATE quest_rewards SET claimed_at = ? WHERE id = ? AND claimed_at IS NULL AND deleted_at IS \
     NULL"
    [ Db.of_real now; Db.of_int id ];
  get db id

let remove db id ~now =
  ignore (unclaimed db id "Claimed rewards cannot be removed.");
  Db.run db "UPDATE quest_rewards SET deleted_at = ? WHERE id = ? AND deleted_at IS NULL"
    [ Db.of_real now; Db.of_int id ]

(** Replaces what quests spawned from now on will earn. *)
let set_templates db repeatable_id drafts ~now =
  Db.atomically db (fun () ->
      Check.repeatable db repeatable_id;
      replace db Repeatable repeatable_id drafts ~now;
      Tag.touch db Repeatable repeatable_id ~now)
