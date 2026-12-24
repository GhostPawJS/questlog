# Changelog

All notable changes to this project are documented in this file.
The format follows Keep a Changelog 1.1.0. Dates use YYYY-MM-DD.

## [Unreleased]

### Added

- An OCaml library, `ghostpaw-questlog`, with the module `Questlog`.

### Changed

- The engine is written in OCaml. The npm package is transpiled from it and keeps its API, types, `node:sqlite` storage and zero runtime dependencies. Commands, output, MCP replies and stored data are unchanged but for the points below.
- The Linux and macOS binaries are native executables of a few megabytes with SQLite built in and start in about 10 ms. Linux binaries are static and also run on Alpine and other musl systems. The Windows binary still embeds Node.js.
- Lists, reviews, `due` and `tick` are many times faster on large databases.
- `show rumor:1`, `show questline:1` and `show repeatable:1` print the item itself.
- The npm library refuses numbers given as text in input objects, which its types never allowed.
- Where the npm library or a tool expects a list, anything else is refused before anything is written, texts included. 0.15.0 ignored some of it, took the letters of a text for entries, or lost the old entries. `tagQuest`, `replaceUnlocks` and `replaceRepeatableQuestRewards` still take other iterables, such as a `Set`. What stood for no list still does: `null` for `replaceUnlocks`, and `null`, `false`, `0` or `''` for optional lists such as the `tags` of a new quest.
- The functions of the npm library refuse times given as text or objects, such as a `Date`. Reads, `spawnDueRepeatableQuests`, `tickQuestlog` and `testHook` also refuse big integers.
- Tools answer big integers in their input with `invalid_input`. 0.15.0 threw or took them. `manageHooksTool.handler` now always answers with a promise, as its type says, also for input it refuses.
- Tool inputs that cannot be decoded are reported as invalid input instead of an internal error.
- `watch` ends when nobody reads its output any more.
- The native binaries send webhooks through libcurl and, like the npm package, use no proxy. They take a final answer that follows an interim one, such as `100 Continue`. They also accept answers with bare line feeds or very long headers. In host names outside ASCII they only fold case and full-width letters, and they do not check names that begin with `xn--`.
- An empty `TZ` counts as none instead of failing.
- The bare `*ToolHandler` functions of tools that write answer an unknown action or target kind with an error. Whole numbers beyond 2^53 are refused as ids instead of not being found.
- The native binaries follow a rule in `TZ`, such as `EST5EDT,M3.2.0,M11.1.0`, for the times they print, and read a bare offset, such as `+05`, as hours east of UTC.
- Where the native binaries order names by the alphabet, as in `list --count-by tag`, symbols, emoji and some scripts come after the letters.
- Building from source needs opam with OCaml 5.4, dune and Melange.

### Fixed

- Lists and `tick` work with more than 32,766 quests instead of failing with "too many SQL variables".
- Creating or tagging with names that differ only in case or blanks no longer fails with a constraint error.
- A refused change to the rewards of a repeatable quest leaves the old ones in place.
- A search that contains a zero byte finds what the words around it match instead of failing.
- Following a repeatable quest beyond the year 9999, for example up to a time in microseconds, is refused instead of creating quests without end.
- The FTS query `*` is answered as an invalid query instead of an internal error.
- A time or effort beyond 2^53 is refused before it is written. 0.15.0 often stored it and could not read that table afterwards.
- A day that a time zone skipped no longer yields two occurrences at the same instant.

## [0.15.0] - 2026-12-22

### Added

- `ghostpaw-questlog migrate` creates or upgrades the database schema; `--json` prints `{"ok":true,"before":N,"after":M}`. Write commands report an actual schema upgrade with one stderr line.

### Fixed

- CLI reads and read-only MCP tools open the database read-only through a verified snapshot: no directory or file creation, no WAL switch, no `-wal`/`-shm` files and no schema initialization, so reads also work on read-only files and directories. A missing database stays absent (exit 3); an outdated schema exits 1 with a `ghostpaw-questlog migrate` hint. The MCP server opens the database per call.

## [0.14.2] - 2026-11-12

- Trim CLI help wording and consolidate CLI helpers and module loading; the CLI bundle stays within its existing size budget.

- Fix CLI abandonment with `quest abandon <id> [--reason text]` and the discoverable `drop` alias.
- Explain unsupported quest actions with available actions and the tagged `add` command.
- Lead default CLI help with the core flow and group specialized commands under Advanced.

## [0.14.1] - 2026-11-10

### Changed

- Document writable database roots for sandboxed agent harnesses in the README and generated agent skill.

- Accept calendar strings and zones for planning inputs, reject numeric seconds, and show typed nested quest creation shapes.

## [0.14.0] - 2026-11-09

### Added

- Historical quest creation with `createdAt`, tool creation `now`, and CLI `add --created-at`, `start --at`, and `done --at`; lifecycle tools also accept `now` as an event-time fallback.
- CLI `show kind:id`, including rumors and repeatables; `-q` for quiet output; filtered `list --count` totals and the `rumors.open` view alias.

### Fixed

- Missing `done --outcome` and invalid tool call inputs exit 2 with recovery guidance.
- `spawn_due` defaults to the current time, matching `preview_due`.
- Tool timestamp descriptions specify epoch milliseconds; flat shaping and tagging errors show the expected nested input shape. CLI help includes due and tags examples and valid view names.

## [0.13.0] - 2026-11-05

### Added

- `quest revise <id> --title` and plan_quest `revise_title` revise a quest title; the search index follows.
- `list --count-by tag|prefix` counts filtered quests by tag or title prefix.
- `review duplicates` (view `quests.duplicates`) groups open quests with similar titles.
- Repeatables take an optional IANA time zone (`--tz`, tool input `tz`); recurrence then follows local wall-clock time across DST changes. Repeatables without one keep the current behavior. `repeatable revise <id> --tz <zone|none>` sets or clears it.
- `questlog due [--within <dur>] [--tag x] [--limit N] [--claim <consumer>]` lists due and overdue quests and repeatable occurrences (in their time zone); `--claim` returns each item once per consumer and `due --release <key> --claim <consumer>` unclaims. Tool: `due`.
- `tick --claim <consumer>` emits a `quest.due` webhook event for each newly claimed item; plain `tick` is unchanged.
- `list --offset`; list JSON carries `total`, `offset`, `limit` and `hasMore`.
- `GHOSTPAW_OUTPUT=json` makes JSON the CLI output format.
- Without `--db` or `GHOSTPAW_QUESTLOG_DB`, the CLI prints `using default db <path>` on stderr; `--quiet` or `GHOSTPAW_QUIET=1` suppresses it.

### Fixed

- `list --limit` and `--offset` now bound `--json` output too.

## [0.12.0] - 2026-11-04

### Added

- Repeatable `list --tag` filters quests by all given tags; combines with `--view` and `--limit` (tool input: `filters.tagNames`).
- `questlog start <id> [--force]` starts a quest through `run_quest`.
- Opt-in raw FTS5 search syntax through CLI `--fts` and tool input `fts`.

### Changed

- Search escapes its input by default: punctuation such as `:` and `-` matches literally, and input wrapped in double quotes is searched as one phrase. Pass `--fts` (tool: `fts: true`) for FTS5 operators.
- Remove landing page sources and the automated site deployment workflow; retain the demo build tooling. Demo fonts can be supplied through `DOCS_FONT_DIR`.

### Fixed

- `search 'instagram-desk:'` and similar queries no longer fail with `no such column`; invalid `--fts` queries exit 2.
- A `--db` path whose parent cannot be created reports `Cannot create database directory <dir>: <reason>` and exits 2.

## [0.11.3] - 2026-10-30

### Fixed
- `manage_hooks` removal returns a `not_found` error naming a missing hook id, and its CLI exits 3, matching `hook remove`.

## [0.11.2] - 2026-10-29

### Fixed
- CLI validation names rejected enum, boolean, JSON, and hook min-gap values while preserving header/secret redaction.
- Missing quests and deliveries exit 3, consistent with missing hook targets; empty hook lists print `No hooks`.
- Delivery text timestamps use local time; JSON timestamps remain unchanged.

### Documentation
- Prefer `--header-stdin` for real keys to avoid exposing values in process arguments and shell history.

## [0.11.1] - 2026-10-28

### Security

- CLI values are literal by default, including a leading `@`. Before this release any CLI flag value starting with `@` was read from a file. Only `add --objective` is file-capable now: `@path` reads the file as UTF-8, `@-` reads stdin and `@@text` passes a literal `@text`. An empty path or an unreadable file exits 2 and names the path, without file contents or the OS error text. Help marks it `(@file, @- stdin, @@ literal @)`.

## [0.11.0] - 2026-10-28

### Added
- Custom webhook headers via repeatable `--header` or `--header-stdin`, with redacted inspection.
- Delivery inspection with `show d_…` and a compact `skill --short` cheat sheet.

### Changed
- README and site add a labelled install line that also adds ~/.local/bin to ~/.profile, and a pinned line on the site.
- Hook commands, delivery views (`list --view deliveries`, `review deliveries`, `show d_…`) and watch ticks print text by default; `--json` selects JSON. `call` and direct tool commands stay JSON, since they return the raw tool result.
- Zone-free ISO date-times use the local time zone. Skill guides use runnable commands and parameter tables include nested fields.

### Fixed
- Tool help, missing-title examples, precise webhook validation, and exit 3 for missing hook remove/test targets.

### Security
- New database files and WAL/SHM siblings use private POSIX permissions; created directories use 0700. Existing DB modes are preserved.
- Webhook URLs reject userinfo; custom header values remain private in stored configuration and delivery output.


## [0.10.1] - 2026-10-28

### Added

- Machine-friendly `--version --short` and `--version --json` CLI output.
- `GHOSTPAW_NO_MODIFY_PATH=1` Windows installer opt-out for persistent user PATH changes.

### Notes

- The v0.10.0 tag stopped at the size gate and was not published; 0.10.1 is the first published release with webhooks.

## [0.10.0] - 2026-10-28

### Added

- Opt-in signed outbound event webhooks with persistent deduplication, tag and event filters, batched delivery, retries, and delivery review.
- `hook` management, one-shot `tick`, signal-aware `watch`, and a webhook verification guide.
- Async webhook library namespace and `manage_hooks` tool support across CLI and MCP.

## [0.9.2] - 2026-10-27

### Changed

- Embed workflow guides in the CLI with guide listing and help.
- Expand skill parameter tables and include schema-checked call examples.
- Validate nested and action-specific tool input before execution, with recovery shapes.
- Release binary installation is the default in the README and generated skill, with explicit installer targets.
- Human CLI version output includes the binary, npm, or library variant.
- `add` accepts a positional title and rejects giving the title twice.
- Flag values may start with dashes unless they look like a long flag.

## [0.9.1] - 2026-10-27

### Changed

- `show <id>` prints `tags : -` for a quest without tags, like other empty fields.
- The skill cheat sheet starts with the `npx -y @ghostpaw/questlog <command>` fallback for machines without install.sh, and says to run `search` before `add` to avoid duplicates.
- The Node version error names common ways to install Node 24+.

## [0.9.0] - 2026-10-27

### Added

- `questlog` bin alias next to `ghostpaw-questlog`; install.sh and install.ps1 create it unless another `questlog` command is already in the install directory.
- `show <id>` prints every quest field on its own line (objective, state, tags, due, created, started, finished, outcome) and `show --json` returns full detail.
- Plain-command JSON adds an ISO 8601 `<field>Iso` next to each epoch-ms `<field>At`. `call` and MCP output are unchanged.
- `list` prints `due 28 Oct` and `!overdue` for open quests past their due date.
- `--due` accepts YYYY-MM-DD, DD.MM.YYYY, `today`, `tomorrow` and `+3d` (local end of day) as well as ISO date-times; `--tag a,b` splits on commas.
- `--help` prints the resolved database path and the `--db` / `GHOSTPAW_QUESTLOG_DB` overrides; a new database file is reported as `created <path>` on stderr.
- The bundled skill starts with a cheat sheet of the plain commands, exit codes and database location; MCP and `call` usage moved to an appendix.
- Unknown commands suggest the closest match (`Unknown command: lsit. Did you mean list?`, exit 2).

### Fixed

- The npm CLI exits 2 with `questlog needs Node 24+ (found X)` on Node below 24, before loading `node:sqlite`. Before, Node 20 printed help and then failed on the first command with ERR_UNKNOWN_BUILTIN_MODULE.
- Compact quest detail includes `outcome` and `resolvedAt` once a quest is resolved, so `done --outcome` text shows in `show`, `list --view quests.resolved` and their JSON.

## [0.8.0] - 2026-10-27

### Added

- Standalone binaries for Linux, macOS and Windows, checksum-verifying install scripts, and release build and install checks (2026-10-27).

### Fixed

- `run_quest` `finish`, `abandon` and `abandon_and_spawn_followups` without an `outcome` return `needs_clarification` (`missing_required_choice`, `missing: ["outcome"]`) instead of a TypeError; `done <id>` without `--outcome` prints the question and exits 3 (2026-10-27).

## [0.7.0] - 2026-10-27

### Added

- Plain CLI commands `add`, `list`, `done`, `search`, and `show`, with command help, short text output, and optional full tool JSON (2026-10-27).

## [0.6.2] - 2026-10-24

### Changed

- The homepage and MCP Registry website URL now point to ghostpaw.dev.

## [0.6.1] - 2026-10-24

### Changed

- Search no longer scans the quests table and probes the full-text index once per row. The full-text index now drives the join, which takes a search over 10,000 quests from hundreds of milliseconds to well under a millisecond for selective queries. Results and ordering are unchanged, and no schema change or migration is needed.

## [0.6.0] - 2026-10-24

### Added

- MCP stdio server and public MCP entry, CLI, and Agent Skill generated from the tool registry.
- Directory manifests, Dockerfile, and MCP Bundle packaging.
- Size, API, consumer, startup, and ratchet guards with benchmark fixtures.
- Contributor and usage guidance, including caller-managed SQLite WAL and a 5000 ms busy timeout (2026-10-24).
- Release history reconstructed from version tags and commits (2026-10-24).

### Changed

- run_quest refuses to start a blocked quest unless force is true; the library startQuest is unchanged.
- CI verifies that the package has no runtime dependencies (2026-10-24).

### Fixed

- Performance regression test uses the best of three equivalent workloads with the existing 750 ms limit to tolerate transient contention (2026-10-24).
- README root type example uses the exported `QuestDetail` type (2026-10-24).

## [0.5.1] - 2026-04-06

### Fixed

- Switch npm publishing to GitHub OIDC trusted publishing and correct workflow syntax.

## [0.5.0] - 2026-04-03

### Added

- `updateRumor` and the `update_rumor` tool action for enriching rumor details.

## [0.4.0] - 2026-04-02

### Changed

- Expand quest schemas in `shape_work` and clarify the tool description.

## [0.3.0] - 2026-04-02

### Changed

- Flatten tool `oneOf` schemas into merged objects with an action discriminator.

## [0.2.0] - 2026-04-02

### Added

- Interactive demo and build, watch, and serve scripts.

### Fixed

- Improve tool input schema compatibility across providers.

## [0.1.0] - 2026-03-21

### Added

- Initial SQLite task and calendar model with quests, questlines, rumors, recurrence, tags, rewards, and unlocks.
- Semantic markers, structured tool facade, workflow skills, and usage documentation.
- ESM and CommonJS bundles with TypeScript declarations and native Node test execution.

[Unreleased]: https://github.com/GhostPawJS/questlog/compare/v0.15.0...HEAD
[0.15.0]: https://github.com/GhostPawJS/questlog/compare/v0.14.2...v0.15.0
[0.14.2]: https://github.com/GhostPawJS/questlog/compare/v0.14.1...v0.14.2
[0.14.1]: https://github.com/GhostPawJS/questlog/compare/v0.14.0...v0.14.1
[0.14.0]: https://github.com/GhostPawJS/questlog/compare/v0.13.0...v0.14.0
[0.13.0]: https://github.com/GhostPawJS/questlog/compare/v0.12.0...v0.13.0
[0.12.0]: https://github.com/GhostPawJS/questlog/compare/v0.11.3...v0.12.0
[0.11.3]: https://github.com/GhostPawJS/questlog/compare/v0.11.2...v0.11.3
[0.11.2]: https://github.com/GhostPawJS/questlog/compare/v0.11.1...v0.11.2
[0.11.1]: https://github.com/GhostPawJS/questlog/compare/v0.11.0...v0.11.1
[0.11.0]: https://github.com/GhostPawJS/questlog/compare/v0.10.1...v0.11.0
[0.10.1]: https://github.com/GhostPawJS/questlog/compare/v0.10.0...v0.10.1
[0.10.0]: https://github.com/GhostPawJS/questlog/compare/v0.9.2...v0.10.0
[0.9.2]: https://github.com/GhostPawJS/questlog/compare/v0.9.1...v0.9.2
[0.9.1]: https://github.com/GhostPawJS/questlog/compare/v0.9.0...v0.9.1
[0.9.0]: https://github.com/GhostPawJS/questlog/compare/v0.8.0...v0.9.0
[0.8.0]: https://github.com/GhostPawJS/questlog/compare/v0.7.0...v0.8.0
[0.7.0]: https://github.com/GhostPawJS/questlog/compare/v0.6.2...v0.7.0
[0.6.2]: https://github.com/GhostPawJS/questlog/compare/v0.6.1...v0.6.2
[0.6.1]: https://github.com/GhostPawJS/questlog/compare/v0.6.0...v0.6.1
[0.6.0]: https://github.com/GhostPawJS/questlog/compare/v0.5.1...v0.6.0
[0.5.1]: https://github.com/GhostPawJS/questlog/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/GhostPawJS/questlog/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/GhostPawJS/questlog/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/GhostPawJS/questlog/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/GhostPawJS/questlog/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/GhostPawJS/questlog/releases/tag/v0.1.0
