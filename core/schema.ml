(** The tables, indexes and triggers, and the upgrade of files that older releases made.

    SQLite keeps these statements as they are written, and so every file has them letter by letter
    as the TypeScript releases wrote them. *)

let work =
  [
    {|
    CREATE TABLE IF NOT EXISTS rumors (
      id            INTEGER PRIMARY KEY,
      title         TEXT    NOT NULL,
      details       TEXT,
      created_at    INTEGER NOT NULL,
      updated_at    INTEGER NOT NULL,
      settled_at    INTEGER,
      dismissed_at  INTEGER,
      deleted_at    INTEGER,
      CHECK(length(trim(title)) > 0),
      CHECK(settled_at IS NULL OR dismissed_at IS NULL)
    )
  |};
    {|CREATE INDEX IF NOT EXISTS idx_rumors_open ON rumors(settled_at, dismissed_at, deleted_at)|};
    {|CREATE INDEX IF NOT EXISTS idx_rumors_created_at_active ON rumors(created_at DESC, id DESC) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS questlines (
      id              INTEGER PRIMARY KEY,
      source_rumor_id INTEGER REFERENCES rumors(id),
      title           TEXT    NOT NULL,
      description     TEXT,
      starts_at       INTEGER,
      due_at          INTEGER,
      created_at      INTEGER NOT NULL,
      updated_at      INTEGER NOT NULL,
      archived_at     INTEGER,
      deleted_at      INTEGER,
      CHECK(length(trim(title)) > 0),
      CHECK(due_at IS NULL OR starts_at IS NULL OR due_at >= starts_at)
    )
  |};
    {|CREATE INDEX IF NOT EXISTS idx_questlines_due_at ON questlines(due_at)|};
    {|CREATE INDEX IF NOT EXISTS idx_questlines_deleted_at ON questlines(deleted_at)|};
    {|CREATE INDEX IF NOT EXISTS idx_questlines_source_rumor_id ON questlines(source_rumor_id) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_questlines_created_at_active ON questlines(created_at DESC, id DESC) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS repeatable_quests (
      id                             INTEGER PRIMARY KEY,
      questline_id                   INTEGER REFERENCES questlines(id),
      title                          TEXT    NOT NULL,
      objective                      TEXT    NOT NULL,
      rrule                          TEXT    NOT NULL,
      anchor_at                      INTEGER NOT NULL,
      not_before_offset_seconds      INTEGER,
      due_offset_seconds             INTEGER,
      scheduled_start_offset_seconds INTEGER,
      scheduled_end_offset_seconds   INTEGER,
      all_day                        INTEGER NOT NULL DEFAULT 0 CHECK(all_day IN (0, 1)),
      estimate_seconds               INTEGER CHECK(estimate_seconds IS NULL OR estimate_seconds >= 0),
      created_at                     INTEGER NOT NULL,
      updated_at                     INTEGER NOT NULL,
      archived_at                    INTEGER,
      deleted_at                     INTEGER,
      CHECK(length(trim(title)) > 0),
      CHECK(length(trim(objective)) > 0),
      CHECK(scheduled_end_offset_seconds IS NULL OR scheduled_start_offset_seconds IS NOT NULL),
      CHECK(
        scheduled_end_offset_seconds IS NULL
        OR scheduled_end_offset_seconds >= scheduled_start_offset_seconds
      )
    )
  |};
  ]

let search_and_hooks =
  [
    {|CREATE INDEX IF NOT EXISTS idx_repeatable_quests_deleted_at ON repeatable_quests(deleted_at)|};
    {|CREATE INDEX IF NOT EXISTS idx_repeatable_quests_archived_at ON repeatable_quests(archived_at)|};
    {|CREATE INDEX IF NOT EXISTS idx_repeatable_quests_active_anchor ON repeatable_quests(anchor_at) WHERE deleted_at IS NULL AND archived_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS quests (
      id                         INTEGER PRIMARY KEY,
      questline_id               INTEGER REFERENCES questlines(id),
      source_rumor_id            INTEGER REFERENCES rumors(id),
      spawned_by_quest_id        INTEGER REFERENCES quests(id),
      spawned_from_repeatable_id INTEGER REFERENCES repeatable_quests(id),
      spawned_for_at             INTEGER,
      title                      TEXT    NOT NULL,
      objective                  TEXT    NOT NULL,
      outcome                    TEXT,
      created_at                 INTEGER NOT NULL,
      updated_at                 INTEGER NOT NULL,
      started_at                 INTEGER,
      resolved_at                INTEGER,
      success                    INTEGER CHECK(success IN (0, 1) OR success IS NULL),
      effort_seconds             INTEGER NOT NULL DEFAULT 0 CHECK(effort_seconds >= 0),
      estimate_seconds           INTEGER CHECK(estimate_seconds IS NULL OR estimate_seconds >= 0),
      not_before_at              INTEGER,
      due_at                     INTEGER,
      scheduled_start_at         INTEGER,
      scheduled_end_at           INTEGER,
      all_day                    INTEGER NOT NULL DEFAULT 0 CHECK(all_day IN (0, 1)),
      deleted_at                 INTEGER,
      CHECK(length(trim(title)) > 0),
      CHECK(length(trim(objective)) > 0),
      CHECK(
        (resolved_at IS NULL AND success IS NULL AND outcome IS NULL)
        OR (resolved_at IS NOT NULL AND success IS NOT NULL AND outcome IS NOT NULL)
      ),
      CHECK(started_at IS NULL OR started_at >= created_at),
      CHECK(resolved_at IS NULL OR resolved_at >= created_at),
      CHECK(resolved_at IS NULL OR started_at IS NULL OR resolved_at >= started_at),
      CHECK(scheduled_end_at IS NULL OR scheduled_start_at IS NOT NULL),
      CHECK(scheduled_end_at IS NULL OR scheduled_end_at >= scheduled_start_at),
      CHECK(not_before_at IS NULL OR due_at IS NULL OR not_before_at <= due_at),
      CHECK(
        (spawned_from_repeatable_id IS NULL AND spawned_for_at IS NULL)
        OR (spawned_from_repeatable_id IS NOT NULL AND spawned_for_at IS NOT NULL)
      )
    )
  |};
    {|CREATE INDEX IF NOT EXISTS idx_quests_deleted_at ON quests(deleted_at)|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_questline_id ON quests(questline_id)|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_source_rumor_id ON quests(source_rumor_id)|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_spawned_by_quest_id ON quests(spawned_by_quest_id)|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_repeatable_anchor ON quests(spawned_from_repeatable_id, spawned_for_at)|};
    {|CREATE UNIQUE INDEX IF NOT EXISTS idx_quests_repeatable_anchor_unique ON quests(spawned_from_repeatable_id, spawned_for_at) WHERE spawned_from_repeatable_id IS NOT NULL AND spawned_for_at IS NOT NULL AND deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_due_at ON quests(due_at) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_not_before_at ON quests(not_before_at) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_scheduled_window ON quests(scheduled_start_at, scheduled_end_at) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_lifecycle ON quests(started_at, resolved_at, success) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quests_created_at_active ON quests(created_at DESC, id DESC) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS quest_unlocks (
      id            INTEGER PRIMARY KEY,
      from_quest_id INTEGER NOT NULL REFERENCES quests(id),
      to_quest_id   INTEGER NOT NULL REFERENCES quests(id),
      created_at    INTEGER NOT NULL,
      deleted_at    INTEGER,
      CHECK(from_quest_id <> to_quest_id)
    )
  |};
    {|CREATE UNIQUE INDEX IF NOT EXISTS idx_quest_unlocks_pair_unique ON quest_unlocks(from_quest_id, to_quest_id) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quest_unlocks_to_quest_id ON quest_unlocks(to_quest_id) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS quest_rewards (
      id          INTEGER PRIMARY KEY,
      quest_id    INTEGER NOT NULL REFERENCES quests(id),
      kind        TEXT    NOT NULL,
      name        TEXT    NOT NULL,
      description TEXT,
      quantity    REAL CHECK(quantity IS NULL OR quantity >= 0),
      created_at  INTEGER NOT NULL,
      claimed_at  INTEGER,
      deleted_at  INTEGER,
      CHECK(length(trim(kind)) > 0),
      CHECK(length(trim(name)) > 0)
    )
  |};
    {|CREATE INDEX IF NOT EXISTS idx_quest_rewards_quest_id ON quest_rewards(quest_id) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quest_rewards_claimed_at ON quest_rewards(claimed_at) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS repeatable_quest_rewards (
      id                  INTEGER PRIMARY KEY,
      repeatable_quest_id INTEGER NOT NULL REFERENCES repeatable_quests(id),
      kind                TEXT    NOT NULL,
      name                TEXT    NOT NULL,
      description         TEXT,
      quantity            REAL CHECK(quantity IS NULL OR quantity >= 0),
      created_at          INTEGER NOT NULL,
      deleted_at          INTEGER,
      CHECK(length(trim(kind)) > 0),
      CHECK(length(trim(name)) > 0)
    )
  |};
    {|CREATE INDEX IF NOT EXISTS idx_repeatable_quest_rewards_repeatable_quest_id ON repeatable_quest_rewards(repeatable_quest_id) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS tags (
      id              INTEGER PRIMARY KEY,
      name            TEXT    NOT NULL,
      normalized_name TEXT    NOT NULL,
      created_at      INTEGER NOT NULL,
      deleted_at      INTEGER,
      CHECK(length(trim(name)) > 0),
      CHECK(length(trim(normalized_name)) > 0)
    )
  |};
    {|CREATE UNIQUE INDEX IF NOT EXISTS idx_tags_normalized_name_unique ON tags(normalized_name) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS quest_tags (
      quest_id    INTEGER NOT NULL REFERENCES quests(id),
      tag_id      INTEGER NOT NULL REFERENCES tags(id),
      created_at  INTEGER NOT NULL,
      deleted_at  INTEGER,
      PRIMARY KEY (quest_id, tag_id, created_at)
    )
  |};
    {|CREATE UNIQUE INDEX IF NOT EXISTS idx_quest_tags_unique ON quest_tags(quest_id, tag_id) WHERE deleted_at IS NULL|};
    {|CREATE INDEX IF NOT EXISTS idx_quest_tags_tag_id ON quest_tags(tag_id) WHERE deleted_at IS NULL|};
    {|
    CREATE TABLE IF NOT EXISTS repeatable_quest_tags (
      repeatable_quest_id INTEGER NOT NULL REFERENCES repeatable_quests(id),
      tag_id              INTEGER NOT NULL REFERENCES tags(id),
      created_at          INTEGER NOT NULL,
      deleted_at          INTEGER,
      PRIMARY KEY (repeatable_quest_id, tag_id, created_at)
    )
  |};
    {|CREATE UNIQUE INDEX IF NOT EXISTS idx_repeatable_quest_tags_unique ON repeatable_quest_tags(repeatable_quest_id, tag_id) WHERE deleted_at IS NULL|};
    {|
    CREATE VIRTUAL TABLE IF NOT EXISTS quests_fts USING fts5(
      title,
      objective,
      outcome,
      content=quests,
      content_rowid=id
    )
  |};
    {|
    CREATE TRIGGER IF NOT EXISTS quests_fts_insert
    AFTER INSERT ON quests
    WHEN new.deleted_at IS NULL
    BEGIN
      INSERT INTO quests_fts(rowid, title, objective, outcome)
      VALUES (new.id, new.title, new.objective, COALESCE(new.outcome, ''));
    END
  |};
    {|
    CREATE TRIGGER IF NOT EXISTS quests_fts_update
    AFTER UPDATE OF title, objective, outcome, deleted_at ON quests
    BEGIN
      INSERT INTO quests_fts(quests_fts, rowid, title, objective, outcome)
      VALUES ('delete', old.id, old.title, old.objective, COALESCE(old.outcome, ''));
      INSERT INTO quests_fts(rowid, title, objective, outcome)
      SELECT new.id, new.title, new.objective, COALESCE(new.outcome, '')
      WHERE new.deleted_at IS NULL;
    END
  |};
    {|
    CREATE VIRTUAL TABLE IF NOT EXISTS rumors_fts USING fts5(
      title,
      details,
      content=rumors,
      content_rowid=id
    )
  |};
    {|
    CREATE TRIGGER IF NOT EXISTS rumors_fts_insert
    AFTER INSERT ON rumors
    WHEN new.deleted_at IS NULL
    BEGIN
      INSERT INTO rumors_fts(rowid, title, details)
      VALUES (new.id, new.title, COALESCE(new.details, ''));
    END
  |};
    {|
    CREATE TRIGGER IF NOT EXISTS rumors_fts_update
    AFTER UPDATE OF title, details, deleted_at ON rumors
    BEGIN
      INSERT INTO rumors_fts(rumors_fts, rowid, title, details)
      VALUES ('delete', old.id, old.title, COALESCE(old.details, ''));
      INSERT INTO rumors_fts(rowid, title, details)
      SELECT new.id, new.title, COALESCE(new.details, '')
      WHERE new.deleted_at IS NULL;
    END
  |};
    {|
 CREATE TABLE IF NOT EXISTS hook_targets (
 id INTEGER PRIMARY KEY AUTOINCREMENT, url TEXT NOT NULL, secret TEXT NOT NULL,
 tag TEXT, events TEXT NOT NULL, min_gap INTEGER NOT NULL, created_at INTEGER NOT NULL,
 last_wake INTEGER, lease_until INTEGER, claim TEXT);
 CREATE TABLE IF NOT EXISTS hook_events (
 id TEXT PRIMARY KEY, occurred_at INTEGER NOT NULL, event TEXT NOT NULL);
 CREATE TABLE IF NOT EXISTS hook_assignments (
 target_id INTEGER NOT NULL REFERENCES hook_targets(id) ON DELETE CASCADE,
 event_id TEXT NOT NULL REFERENCES hook_events(id), delivery_id TEXT,
 PRIMARY KEY(target_id, event_id));
 CREATE TABLE IF NOT EXISTS hook_deliveries (
 id TEXT PRIMARY KEY, target_id INTEGER NOT NULL REFERENCES hook_targets(id) ON DELETE CASCADE,
 events TEXT NOT NULL, status TEXT NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
 last_attempt_at INTEGER, http_status INTEGER, error_class TEXT,
 next_attempt_at INTEGER NOT NULL);
 CREATE INDEX IF NOT EXISTS idx_hook_deliveries_target ON hook_deliveries(target_id, status, next_attempt_at);
 CREATE TABLE IF NOT EXISTS hook_settings (id INTEGER PRIMARY KEY CHECK(id = 1), label TEXT NOT NULL);
 |};
  ]

let due =
  [
    {|CREATE TABLE IF NOT EXISTS due_claims (
 consumer TEXT NOT NULL, item_key TEXT NOT NULL, claimed_at INTEGER NOT NULL,
 PRIMARY KEY (consumer, item_key));
 CREATE INDEX IF NOT EXISTS idx_quests_due_selection ON quests(COALESCE(due_at, spawned_for_at), id)
 WHERE deleted_at IS NULL AND resolved_at IS NULL;
 CREATE INDEX IF NOT EXISTS idx_questlines_due_selection ON questlines(due_at) WHERE deleted_at IS NULL;|};
  ]

let objects =
  [
    "rumors";
    "idx_rumors_open";
    "idx_rumors_created_at_active";
    "questlines";
    "idx_questlines_due_at";
    "idx_questlines_deleted_at";
    "idx_questlines_source_rumor_id";
    "idx_questlines_created_at_active";
    "repeatable_quests";
    "idx_repeatable_quests_deleted_at";
    "idx_repeatable_quests_archived_at";
    "idx_repeatable_quests_active_anchor";
    "quests";
    "idx_quests_deleted_at";
    "idx_quests_questline_id";
    "idx_quests_source_rumor_id";
    "idx_quests_spawned_by_quest_id";
    "idx_quests_repeatable_anchor";
    "idx_quests_repeatable_anchor_unique";
    "idx_quests_due_at";
    "idx_quests_not_before_at";
    "idx_quests_scheduled_window";
    "idx_quests_lifecycle";
    "idx_quests_created_at_active";
    "quest_unlocks";
    "idx_quest_unlocks_pair_unique";
    "idx_quest_unlocks_to_quest_id";
    "quest_rewards";
    "idx_quest_rewards_quest_id";
    "idx_quest_rewards_claimed_at";
    "repeatable_quest_rewards";
    "idx_repeatable_quest_rewards_repeatable_quest_id";
    "tags";
    "idx_tags_normalized_name_unique";
    "quest_tags";
    "idx_quest_tags_unique";
    "idx_quest_tags_tag_id";
    "repeatable_quest_tags";
    "idx_repeatable_quest_tags_unique";
    "quests_fts";
    "quests_fts_insert";
    "quests_fts_update";
    "rumors_fts";
    "rumors_fts_insert";
    "rumors_fts_update";
    "hook_targets";
    "hook_events";
    "hook_assignments";
    "hook_deliveries";
    "idx_hook_deliveries_target";
    "hook_settings";
    "due_claims";
    "idx_quests_due_selection";
    "idx_questlines_due_selection";
  ]

let c_count = Db.col 0 "count"

let count db sql =
  Option.value ~default:0 (Db.one db sql [] (fun row -> Db.int row c_count))

let has_column db table column =
  count db
    ("SELECT count(*) AS count FROM pragma_table_info('" ^ table ^ "') WHERE name = '" ^ column
   ^ "'")
  = 1

let installed =
  "SELECT (SELECT count(*) FROM sqlite_master WHERE name IN ('"
  ^ Text.concat "','" objects
  ^ "')) + (SELECT count(*) FROM pragma_table_info('repeatable_quests') WHERE name = 'tz') + \
     (SELECT count(*) FROM pragma_table_info('hook_targets') WHERE name = 'headers') AS count"

let is_current db = count db installed = List.length objects + 2

let install db =
  Db.atomically db (fun () ->
      List.iter (Db.exec db) work;
      if not (has_column db "repeatable_quests" "tz") then
        Db.exec db "ALTER TABLE repeatable_quests ADD COLUMN tz TEXT";
      List.iter (Db.exec db) search_and_hooks;
      if not (has_column db "hook_targets" "headers") then
        Db.exec db "ALTER TABLE hook_targets ADD COLUMN headers TEXT NOT NULL DEFAULT '{}'";
      List.iter (Db.exec db) due)

(** Creates or upgrades the schema; where nothing is missing, that costs one quick query. *)
let ensure db = if not (is_current db) then install db
