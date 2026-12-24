(** Work that people and agents share: rumors of what may need doing, quests, the questlines they
    belong to, rules for what comes again, and webhooks that tell others about it.

    {[
    Questlog.with_open "work.db" (fun db ->
        let open Questlog in
        let shop = Quest.create db ~tags:[ "home" ] ~objective:"Buy oat milk" "Go shopping" in
        let cook = Quest.create db ~due_at:(now () +. 3_600_000.) ~objective:"Soup" "Cook" in
        add_unlock db ~from_quest:shop.id ~to_quest:cook.id ();
        ignore (Quest.finish db shop.id ~outcome:"Got everything");
        List.iter
          (fun (detail : Quest.detail) -> print_endline detail.quest.title)
          (Quest.list db Available))
    ]}

    The same engine is behind the [ghostpaw-questlog] command line and npm package, and all of them
    may use a database at the same time. Times are milliseconds since 1970; [now] defaults to the
    clock. Every function may raise the exceptions below. An exception from a signal handler, such
    as a timeout, undoes the write it interrupts, unless that was done but for the return, and
    leaves the connection as usable as before.Define an
    exception of your own for that: [Failure], [Not_found] and the other predefined ones can be
    mistaken for errors of OCaml. *)

(** {1 Databases} *)

type db
(** A connection. It may move between domains, but serves one of them at a time. *)

val open_ : string -> db
(** Opens a database for reading and writing. Creates the file, readable for its owner only, and its
    folder; brings the schema of an older one up to date. [":memory:"] is a private database. *)

val close : db -> unit
(** Every later use of the connection raises {!Error}, except that closing it again does nothing. *)

val with_open : string -> (db -> 'a) -> 'a
(** Closes the database whatever happens. *)

val with_snapshot : string -> (db -> 'a) -> 'a
(** Reads a consistent state of an existing database without changing or creating any file. The
    function is run again if the file changes meanwhile, so it must do nothing but read. *)

val transaction : db -> (unit -> 'a) -> 'a
(** All or nothing: an exception undoes every write made meanwhile. Transactions nest. *)

val now : unit -> float
(** Milliseconds since 1970. *)

(** {1 Errors} *)

exception Error of string
(** What cannot be done, and why: a missing quest, an empty title, a closed database. *)

exception Storage of int * string
(** SQLite failed: its extended result code and message. *)

(** {1 Marks} *)

(** What deserves attention, as the marks above quest givers have it. *)
type marker = Questlog_engine.Marker.t =
  | Available  (** a yellow [!] *)
  | Repeatable  (** a blue [!] *)
  | Future  (** a gray [!]: deferred *)
  | Incomplete  (** a gray [?]: started or blocked *)
  | Complete  (** a yellow [?]: rewards are left to claim *)

val marker_id : marker -> string
(** Such as [attention.available]. *)

(** {1 Questlines}

    Quests with a common purpose. *)

module Questline : sig
  type t = Questlog_engine.Questline.t = {
    id : int;
    source_rumor_id : int option;
    title : string;
    description : string option;
    starts_at : float option;
    due_at : float option;  (** counts for its quests that have no deadline themselves *)
    created_at : float;
    updated_at : float;
    archived_at : float option;
    deleted_at : float option;
  }

  type stats = Questlog_engine.Questline.stats = {
    total : int;
    opened : int;
    in_progress : int;
    completed : int;
    abandoned : int;
    available : int;
    overdue : int;
  }
  (** How many of its quests stand where. *)

  val create :
    db -> ?now:float -> ?description:string -> ?starts_at:float -> ?due_at:float -> string -> t

  val update :
    db ->
    ?now:float ->
    ?title:string ->
    ?description:string option ->
    ?starts_at:float option ->
    ?due_at:float option ->
    ?archived_at:float option ->
    int ->
    t
  (** Changes what is given; [None] clears a field. *)

  val archive : db -> ?now:float -> int -> t

  val delete : db -> ?now:float -> int -> unit
  (** Hides it from everything but its row; its quests stay. *)

  val get : db -> ?now:float -> int -> t * stats

  val list : db -> ?now:float -> unit -> (t * stats) list
  (** The newest first. *)
end

(** {1 Quests} *)

module Quest : sig
  type t = Questlog_engine.Quest.t = {
    id : int;
    questline_id : int option;
    source_rumor_id : int option;
    spawned_by_quest_id : int option;
    spawned_from_repeatable_id : int option;
    spawned_for_at : float option;  (** the occurrence of the repeatable quest *)
    title : string;
    objective : string;
    outcome : string option;
    created_at : float;
    updated_at : float;
    started_at : float option;
    resolved_at : float option;
    success : bool option;  (** once resolved: whether it was finished rather than abandoned *)
    effort_seconds : float;
    estimate_seconds : float option;
    not_before_at : float option;
    due_at : float option;
    scheduled_start_at : float option;
    scheduled_end_at : float option;
    all_day : bool;
    deleted_at : float option;
  }

  type state = Questlog_engine.State.quest = Open | In_progress | Done | Abandoned

  type reward = Questlog_engine.Reward.t = {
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

  type detail = Questlog_engine.Detail.t = {
    quest : t;
    state : state;
    marker : marker option;
    effective_due_at : float option;  (** its own deadline, or else that of its questline *)
    available : bool;  (** neither resolved, deferred, blocked nor deleted *)
    tag_names : string list;
    rewards : reward list;
    unlocks : int list;
    unlocked_by : int list;
  }
  (** A quest with everything that surrounds it. *)

  (** {2 Taking on work} *)

  type new_reward = Questlog_engine.Reward.draft

  val reward : ?description:string -> ?quantity:float -> kind:string -> string -> new_reward

  type draft = Questlog_engine.Work.draft
  (** A quest to be created. *)

  val draft :
    ?questline:int ->
    ?due_at:float ->
    ?not_before_at:float ->
    ?scheduled:float * float ->
    ?all_day:bool ->
    ?estimate_seconds:float ->
    ?tags:string list ->
    ?rewards:new_reward list ->
    objective:string ->
    string ->
    draft

  val create :
    db ->
    ?now:float ->
    ?questline:int ->
    ?due_at:float ->
    ?not_before_at:float ->
    ?scheduled:float * float ->
    ?all_day:bool ->
    ?estimate_seconds:float ->
    ?tags:string list ->
    ?rewards:new_reward list ->
    objective:string ->
    string ->
    t
  (** Creates the quest that {!draft} describes. *)

  (** {2 Working on it} *)

  val start : db -> ?now:float -> int -> t
  (** Even while others block it; see {!blockers}. Nothing happens if it was started before. *)

  val finish : db -> ?now:float -> int -> outcome:string -> t
  val abandon : db -> ?now:float -> int -> outcome:string -> t

  val abandon_for : db -> ?now:float -> int -> outcome:string -> (draft * bool) list -> t * t list
  (** Gives up on a quest and takes on others in its place, all or nothing. Follow-ups with [true]
      become prerequisites of the abandoned quest. *)

  val log_effort : db -> ?now:float -> int -> float -> t
  (** Adds seconds to the effort. *)

  val revise : db -> ?now:float -> int -> string -> t
  (** Changes the objective. *)

  val plan :
    db ->
    ?now:float ->
    ?due_at:float option ->
    ?not_before_at:float option ->
    ?scheduled_start_at:float option ->
    ?scheduled_end_at:float option ->
    ?all_day:bool ->
    ?estimate_seconds:float option ->
    int ->
    t
  (** Changes the times that are given; [None] clears one. *)

  val join : db -> ?now:float -> int -> int option -> unit
  (** Moves it to a questline, or out of any. *)

  val delete : db -> ?now:float -> int -> unit

  (** {2 Tags and rewards} *)

  val tag : db -> ?now:float -> int -> string list -> unit
  (** Tags are the same if they differ only in case and spaces. *)

  val untag : db -> ?now:float -> int -> string list -> unit
  (** Spaces within a name have to be single ones here. *)

  val set_tags : db -> ?now:float -> int -> string list -> unit
  val add_reward : db -> ?now:float -> int -> new_reward -> reward

  val update_reward : db -> ?now:float -> int -> new_reward -> reward
  (** Takes the id of the reward, as the next two do. A claimed reward stays as it is. *)

  val claim_reward : db -> ?now:float -> int -> reward
  (** Of a finished quest, once. *)

  val remove_reward : db -> ?now:float -> int -> unit

  (** {2 Reading} *)

  type view = Questlog_engine.Detail.view =
    | All
    | One of int
    | Many of int list
    | Active  (** not resolved *)
    | Open  (** not started either *)
    | In_progress
    | Resolved
    | Available
    | Blocked  (** by quests that have to succeed first *)
    | Deferred
    | Due_within of float  (** not overdue, and due until this time *)
    | Overdue
    | Missed  (** the schedule has passed *)
    | Scheduled of float * float  (** the schedule touches this span *)

  val list :
    db ->
    ?now:float ->
    ?questline:int ->
    ?tags:string list ->
    ?include_deleted:bool ->
    view ->
    detail list
  (** The newest first. [tags] have to be there all. *)

  val get : db -> ?now:float -> int -> detail
end

(** {1 Prerequisites} *)

val add_unlock : db -> ?now:float -> from_quest:int -> to_quest:int -> unit -> unit
(** Has [to_quest] wait until [from_quest] is finished. Refuses circles. *)

val remove_unlock : db -> ?now:float -> from_quest:int -> to_quest:int -> unit -> unit

val set_unlocks : db -> ?now:float -> to_quest:int -> int list -> unit
(** Makes these quests the only prerequisites. *)

val blockers : db -> int -> int list
(** The quests that still have to succeed before this one. *)

(** {1 Rumors}

    What may need doing, before anybody commits to it. *)

module Rumor : sig
  type t = Questlog_engine.Rumor.t = {
    id : int;
    title : string;
    details : string option;
    created_at : float;
    updated_at : float;
    settled_at : float option;
    dismissed_at : float option;
    deleted_at : float option;
  }

  val capture : db -> ?now:float -> ?details:string -> string -> t
  val update : db -> ?now:float -> ?title:string -> ?details:string -> int -> t
  val dismiss : db -> ?now:float -> int -> t
  val reopen : db -> ?now:float -> int -> t
  val delete : db -> ?now:float -> int -> unit

  type settlement = Questlog_engine.Rumor.settlement = {
    rumor : t;
    questline : Questline.t option;
    quests : Quest.t list;
  }

  val settle :
    db -> ?now:float -> ?questline:string -> ?quests:Quest.draft list -> int -> settlement
  (** Turns a rumor into work: a questline with this title, quests in it, either or neither. *)

  val outputs : db -> int -> int list * int list
  (** The questlines and the quests that came of it. *)

  val get : db -> int -> t

  val list : db -> t list
  (** The newest first. *)
end

(** {1 Repeatable quests}

    Templates that become quests again and again. *)

module Repeatable : sig
  type t = Questlog_engine.Repeatable.t = {
    id : int;
    questline_id : int option;
    title : string;
    objective : string;
    tz : string option;
    rrule : string;
    anchor_at : float;
    not_before_offset_seconds : float option;
    due_offset_seconds : float option;
    scheduled_start_offset_seconds : float option;
    scheduled_end_offset_seconds : float option;
    all_day : bool;
    estimate_seconds : float option;
    created_at : float;
    updated_at : float;
    archived_at : float option;
    deleted_at : float option;
  }

  val create :
    db ->
    ?now:float ->
    ?questline:int ->
    ?tz:string ->
    ?not_before_offset:float ->
    ?due_offset:float ->
    ?start_offset:float ->
    ?end_offset:float ->
    ?all_day:bool ->
    ?estimate_seconds:float ->
    ?tags:string list ->
    ?rewards:Quest.new_reward list ->
    rrule:string ->
    anchor_at:float ->
    objective:string ->
    string ->
    t
  (** [rrule] knows [FREQ] (daily, weekly, monthly or yearly), [INTERVAL], [BYDAY], [COUNT] and
      [UNTIL]. Occurrences are counted from [anchor_at] and keep their local time in the zone [tz],
      an IANA name; without one, they are in UTC. Offsets are seconds from the occurrence. *)

  val update :
    db ->
    ?now:float ->
    ?title:string ->
    ?objective:string ->
    ?questline:int option ->
    ?tz:string option ->
    ?rrule:string ->
    ?anchor_at:float ->
    ?not_before_offset:float option ->
    ?due_offset:float option ->
    ?start_offset:float option ->
    ?end_offset:float option ->
    ?all_day:bool ->
    ?estimate_seconds:float option ->
    ?archived_at:float option ->
    int ->
    t
  (** Changes what is given; [None] clears a field. Quests that exist already stay as they are. *)

  val set_tags : db -> ?now:float -> int -> string list -> unit
  val set_rewards : db -> ?now:float -> int -> Quest.new_reward list -> unit
  val archive : db -> ?now:float -> int -> t
  val delete : db -> ?now:float -> int -> unit
  val get : db -> int -> t

  val list : db -> t list
  (** Neither archived nor deleted. *)

  val due : db -> ?now:float -> unit -> (t * float) list
  (** The occurrences until now that have no quest yet. *)

  val spawn : db -> ?now:float -> unit -> Quest.t list
  (** Creates the quests of all these occurrences. Doing it again creates none twice. *)
end

(** {1 Search} *)

type kind = Questlog_engine.Search.kind = Quest | Rumor

type hit = Questlog_engine.Search.hit = {
  kind : kind;
  id : int;
  title : string;
  snippet : string;
  marker : marker option;
}

val search : db -> ?now:float -> ?raw:bool -> string -> hit list
(** Quests, then rumors, that hold the words of a query, both in the order of their creation. [raw]
    takes it as an FTS5 expression. *)

(** {1 What is due}

    For programs that remind people. *)

type occasion = Questlog_engine.Due.kind =
  | Quest of int
  | Occurrence of int * float option  (** of a repeatable quest, whether it is a quest yet or not *)

type due_item = Questlog_engine.Due.item = {
  kind : occasion;
  title : string;
  due_at : float;
  overdue : bool;
  tags : string list;
}

type due = Questlog_engine.Due.answer = {
  items : due_item list;
  has_more : bool;
  released : bool option;
}

val due :
  db ->
  ?now:float ->
  ?within:string ->
  ?tags:string list ->
  ?limit:int ->
  ?claim:string ->
  unit ->
  due
(** What is overdue or due within a while such as ["15m"], ["2h"] or ["7d"], by deadline. [limit]
    defaults to 100. Items that a consumer names in [claim] are not given to it a second time. *)

val release_due : db -> consumer:string -> occasion -> bool
(** Has a consumer get an item again; tells whether it had claimed it. *)

(** {1 Webhooks} *)

module Hook : sig
  type t = {
    id : int;
    url : string;  (** without credentials, query and fragment, which may hold secrets *)
    header_names : string list;
    tag : string option;
    events : string list;
    min_gap : float;
    created_at : float;
    last_wake : float option;
    pending : int;
    failed : int;
  }

  val events : string list
  (** What a target can be told about, such as [quest.due]. *)

  val add :
    db ->
    ?now:float ->
    ?tag:string ->
    ?events:string list ->
    ?min_gap:float ->
    ?secret:string ->
    ?headers:string list ->
    string ->
    int * string
  (** Registers a target and answers its id and the secret that signs its requests. [tag] and
      [events] narrow down what it is told, [min_gap] is the least number of seconds between two
      requests. *)

  val remove : db -> int -> unit
  val list : db -> t list

  type delivery = Questlog_engine.Delivery.t = {
    id : string;
    target_id : int;
    events : string;  (** a JSON array *)
    status : string;  (** [pending], [delivered] or [failed] *)
    attempts : int;
    last_attempt_at : float option;
    http_status : int option;
    error_class : string option;
    next_attempt_at : float;
  }

  val deliveries : db -> ?all:bool -> unit -> delivery list
  (** What has not arrived, or with [all] everything on record. *)

  val label : db -> ?name:string -> unit -> string
  (** What the database is called in deliveries: the name of its file, unless one is given here,
      which is kept in the database. *)

  type report = {
    events : string list;  (** the ids of what was found *)
    sent : int;
    queued : int;
    retrying : int;
    failed : int;
  }

  val tick : db -> ?dry_run:bool -> ?claim:string -> ?within:string -> unit -> report
  (** One round: finds what happened, and sends it to the targets, waiting for their answers. As
      with any program that uses TLS, ignore [Sys.sigpipe], or a receiver that hangs up may end
      yours. *)

  val test : db -> int -> string * bool
  (** Sends a test event; answers the id of the delivery and whether it arrived. *)
end

(** {1 Tools for agents}

    The ones that the MCP server offers. JSON goes in and out as text. *)

type tool = { name : string; description : string; input_schema : string; read_only : bool }

val tools : tool list

val call_tool : db -> name:string -> string -> (string, string) result
(** What the tool answers. An [Error] is an answer as well, which tells the agent what to mend.
    Raises {!Error} for a name that is not in {!tools} and for text that is no JSON. *)
