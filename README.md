<a href="https://questlog.ghostpaw.dev/"><img src="https://raw.githubusercontent.com/GhostPawJS/questlog/main/.github/social-preview.png" alt="GhostPaw questlog: Your agent said it was done. Was it?" width="100%"></a>

# @ghostpaw/questlog

[![npm](https://img.shields.io/npm/v/@ghostpaw/questlog?style=flat-square&labelColor=0a1119&color=62e6f2&label=npm)](https://www.npmjs.com/package/@ghostpaw/questlog) [![CI](https://img.shields.io/github/actions/workflow/status/GhostPawJS/questlog/ci.yml?branch=main&style=flat-square&labelColor=0a1119&label=CI)](https://github.com/GhostPawJS/questlog/actions/workflows/ci.yml) [![site](https://img.shields.io/badge/site-questlog.ghostpaw.dev-62e6f2?style=flat-square&labelColor=0a1119)](https://questlog.ghostpaw.dev/) [![runtime deps](https://img.shields.io/badge/runtime_deps-0-7af0b4?style=flat-square&labelColor=0a1119)](package.json) [![MCP Registry](https://img.shields.io/badge/MCP_Registry-io.github.GhostPawJS%2Fquestlog-b39dff?style=flat-square&labelColor=0a1119)](https://registry.modelcontextprotocol.io/v0.1/servers/io.github.GhostPawJS%2Fquestlog/versions/latest) [![node](https://img.shields.io/badge/node-%E2%89%A524-93a5b9?style=flat-square&labelColor=0a1119)](https://nodejs.org) [![license](https://img.shields.io/npm/l/@ghostpaw/questlog?style=flat-square&labelColor=0a1119&color=93a5b9)](LICENSE)

**Agent tasks as quests that finish only with a written outcome.**

```bash
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh
```

A unified task and calendar model for Node.js, built on SQLite.

Questlog treats tasks, events, deadlines, recurring commitments, and loose intake as one coherent data model instead of separate systems. It ships as a single prebundled blob with zero runtime dependencies, designed for two audiences at once: human developers working directly in code, and LLM agents operating through a structured tool facade.

## MCP server

Every client below starts the same stdio server: `ghostpaw-questlog mcp`.
For npm-based environments, use `npx -y @ghostpaw/questlog mcp` (Node 24+).
Data lives in `~/.ghostpaw/questlog.db` unless the `GHOSTPAW_QUESTLOG_DB`
environment variable (absolute path) or `--db <path>` says otherwise.

**Claude Code**

```bash
claude mcp add ghostpaw-questlog -- ghostpaw-questlog mcp
```

or as a plugin, which also installs the skill:

```bash
/plugin marketplace add GhostPawJS/questlog
/plugin install ghostpaw-questlog@ghostpaw-questlog
```

**Codex CLI** (`~/.codex/config.toml`)

```toml
[mcp_servers.ghostpaw-questlog]
command = "ghostpaw-questlog"
args = ["mcp"]
```

**Cursor** (`.cursor/mcp.json`), **Claude Desktop** (`claude_desktop_config.json`)
or a project `.mcp.json`:

```json
{
  "mcpServers": {
    "ghostpaw-questlog": {
      "command": "ghostpaw-questlog",
      "args": ["mcp"]
    }
  }
}
```

Claude Desktop users can also install `server.mcpb` from the
[latest GitHub release](https://github.com/GhostPawJS/questlog/releases/latest).
A Dockerfile is included for container hosts:
`docker build -t ghostpaw-questlog . && docker run -i --rm -v questlog:/data ghostpaw-questlog`.

The server speaks MCP 2026-07-28 (stateless, `server/discover`) and the
initialize-based revisions 2025-11-25, 2025-06-18, 2025-03-26 and 2024-11-05.


## Running inside sandboxed agent harnesses

For writes and migrations, keep the database and its parent directory inside a writable root,
including SQLite's `-wal` and
`-shm` side files. A default DB under `~/.ghostpaw` outside those roots can fail
with `SQLITE_CANTOPEN` or `EPERM` (often exit 70; directory creation failures
may exit 2), even when normal shell permissions allow access. Put the DB inside the workspace with `--db ./state/questlog.db`,
or set `GHOSTPAW_QUESTLOG_DB="$PWD/state/questlog.db"` for CLI/MCP use.

To use an external DB directory, add it when starting the OpenAI Codex CLI
(replace `<dir-with-db>` with its absolute path):

```sh
codex exec --sandbox workspace-write --add-dir <dir-with-db> "Run the GhostPaw CLI"
```

Alternatively, set `sandbox_workspace_write.writable_roots` in
`~/.codex/config.toml` before starting the session:

```toml
[sandbox_workspace_write]
writable_roots = ["/absolute/dir-with-db"]
```

## CLI

Install the [release binary](#install) for `ghostpaw-questlog` (`questlog` is an alias).

```bash
questlog add "Review release notes" --tag release --due 2030-01-02
questlog list --limit 10
questlog search release notes --limit 5
questlog show 1
questlog start 1
questlog done 1 --outcome "Reviewed changes"
questlog list --view quests.resolved --json
```

`add` accepts comma-separated tags (`--tag a,b`) and repeated `--tag` flags, `--objective` (defaults to the title),
`--questline <id>`, and `--due` as YYYY-MM-DD, DD.MM.YYYY, `today`, `tomorrow`,
`+3d`, an ISO date-time with timezone, or milliseconds since epoch. Date-only
values use local end of day.
`--objective` is the one flag that reads a file: `@path`, `@-` for stdin, and
`@@text` for a literal `@text` (help marks it `(@file, @- stdin, @@ literal @)`). Every
other value, including titles, `--outcome` and per-tool flags, is literal.
`list --tag work --tag urgent` requires all tags and supports quest views; unknown tags return an empty list.

`list` defaults to available quests; `list --help` lists all supported views.
Its `--limit` and `--offset` paginate text and JSON. JSON `data` includes `total`, `offset`, `limit`, and `hasMore`.
`search --fts` enables raw FTS5 syntax; search text is literal by default.
`search --limit` caps matches in both formats. `show` prints full quest detail.
Lists show local due dates, overdue markers, and recorded outcomes. Plain JSON
adds ISO UTC siblings for numeric timestamp fields ending in `At`.
`done` stores `--outcome` with the finished quest; without it the command prints a usage hint (`--outcome '...'`) and exits 2.

`drop <id> [--reason text]` (also `quest abandon <id>`) abandons a quest and records the reason; the default is "Abandoned via CLI."
Quest actions are `revise` and `abandon`. Create quests with `questlog add "<title>" --tag x`;
unsupported quest actions such as `create`, `new`, or `add` print this guidance and exit 2.
Top-level `--help` leads with add, list, start, done, due, and drop. Advanced commands
for rumors, unlocks, rewards, hooks, and repeatables remain available in its advanced section.

Revise a title with `questlog quest revise <id> --title "New title"`.
Count filtered quests with `questlog list --count-by tag|prefix`.
Find similar open quest titles with `questlog list --view quests.duplicates`.

Commands print text by default, including hooks, delivery views and each watch tick; `call` and direct tool commands return the raw tool result as JSON. Use `--json` for the full tool result
and `--compact` for compact JSON. `--db path` works before or after the command.
Each command accepts `--help`. Exit codes are 0 for success, 1 for invalid input
or a tool error, 2 for usage errors, and 3 when clarification is needed or a quest, delivery, or hook target is not found.
An empty `hook list` prints `No hooks` (`[]` with `--json`). Delivery text timestamps use local time; JSON retains UTC/epoch timestamps. `hook label` names the database, not an individual target.

`questlog skill --short` prints the compact cheat sheet; `questlog skill --list` lists guides.
ISO date-times without a zone (for example `2026-10-29T09:00`) use the local time zone.

The `call` command and the per-tool form still reach every tool and parameter:

```bash
questlog tools
questlog call capture_rumor '{"title":"Review release notes"}'
questlog search_questlog --query "release notes"
```

`questlog mcp` starts the stdio server.

The default database is `~/.ghostpaw/questlog.db`. Override it with `--db <path>`
or `GHOSTPAW_QUESTLOG_DB`; top-level help shows the selected path. New database
files are reported on stderr. The npm entry requires Node 24+ and exits 2 with
an installation hint on older Node versions, including for help and version.

CLI reads (`search`, `show`, `list`, `review`, `hook list` and `hook label` without
a name) and read-only MCP tools leave the database unchanged. A missing database
stays absent and the CLI exits 3. An outdated schema exits 1 with a migration hint.
`due` and `manage_hooks` can change state, so they always open for writing.

Writes and `ghostpaw-questlog migrate` use WAL and create or upgrade the schema.
An upgrade prints one line on stderr. Run `questlog migrate --json` to see the
SQLite schema versions before and after, for example `{"ok":true,"before":0,"after":64}`.

## Agent Skill

`SKILL.md` (repo root) and `skills/questlog/SKILL.md` follow the
[Agent Skills](https://agentskills.io) format and ship in the npm package.
Copy `skills/questlog/` into your agent's skills folder, or print it:

```bash
ghostpaw-questlog skill > SKILL.md
```

## Install

### Release binary (default)

Each line downloads the latest release asset, checks it against the release’s SHA256SUMS and installs it on the PATH (~/.local/bin on Linux/macOS; the Windows script adds its folder to the user PATH).

These lines never edit ~/.profile or other shell startup files: `export PATH` applies to the current shell only. To keep it in new shells, use the `~/.profile` line below.

linux-x64:

```sh
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh -s -- --target linux-x64 && export PATH="$HOME/.local/bin:$PATH"
```

linux-arm64:

```sh
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh -s -- --target linux-arm64 && export PATH="$HOME/.local/bin:$PATH"
```

darwin-arm64:

```sh
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh -s -- --target darwin-arm64 && export PATH="$HOME/.local/bin:$PATH"
```

darwin-x64:

```sh
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh -s -- --target darwin-x64 && export PATH="$HOME/.local/bin:$PATH"
```

windows-x64 (PowerShell; persistently adds its folder to the user PATH):

```powershell
irm https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.ps1 | iex
```

Pinned to a release:

```sh
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh -s -- --target linux-x64 --version 0.11.1 && export PATH="$HOME/.local/bin:$PATH"
```

Also adding ~/.local/bin to ~/.profile (edits ~/.profile once; skipped if it already mentions ~/.local/bin; zsh login shells read ~/.zprofile instead, so use that file name there):

```sh
curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh -s -- --target linux-x64 && { grep -qs '.local/bin' ~/.profile || echo 'export PATH="$HOME/.local/bin:$PATH"' >> ~/.profile; } && export PATH="$HOME/.local/bin:$PATH"
```

To skip the persistent Windows user PATH edit (the installer still installs and prints the folder to add):

```powershell
$env:GHOSTPAW_NO_MODIFY_PATH=1; irm https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.ps1 | iex
```

```text
$ ghostpaw-questlog --version
questlog 0.11.1 (binary, linux-x64)
```

Scripts that compare versions should use `--version --short` or `--version --json`.

Standalone binaries are available from [GitHub Releases](https://github.com/GhostPawJS/questlog/releases).

A session with the 0.9.1 linux-x64 binary against a fresh database:

![questlog 0.9.1: --version, three add calls, list, search, done with an outcome, and show](https://raw.githubusercontent.com/GhostPawJS/questlog/main/docs/assets/cli.png)

The same session as an [animated GIF](https://raw.githubusercontent.com/GhostPawJS/questlog/main/docs/assets/cli.gif).

Other release installers:

```sh
mise use -g github:GhostPawJS/questlog
ubi --project GhostPawJS/questlog --exe ghostpaw-questlog --in ~/.local/bin
eget GhostPawJS/questlog
```

For [aqua](https://aquaproj.github.io/docs/reference/registry-config/), define a
`github_release` package in `aqua.yaml`:

```yaml
registries:
  - name: questlog
    type: local
    path: questlog-registry.yaml
packages:
  - name: GhostPawJS/questlog@v0.8.0
    registry: questlog
```

`questlog-registry.yaml`:

```yaml
packages:
  - type: github_release
    repo_owner: GhostPawJS
    repo_name: questlog
    asset: ghostpaw-questlog-{{trimV .Version}}-{{.OS}}-{{.Arch}}.tar.gz
    format: tar.gz
    replacements: { amd64: x64 }
    overrides:
      - goos: windows
        asset: ghostpaw-questlog-{{trimV .Version}}-windows-{{.Arch}}.zip
        format: zip
    files:
      - name: ghostpaw-questlog
```

Install scripts verify SHA256SUMS. To verify a downloaded archive's
[build attestation](https://cli.github.com/manual/gh_attestation_verify):

```sh
gh attestation verify <archive> -R GhostPawJS/questlog
```

Set `GHOSTPAW_VERIFY=attestation` for attestation verification in `install.sh`.
Binaries are unsigned; macOS binaries carry an ad-hoc signature. For a browser
download on macOS, remove quarantine with
`xattr -d com.apple.quarantine /path/to/ghostpaw-questlog`.
Linux binaries after 0.15.0 are fully static and run on any distribution, Alpine
included; up to 0.15.0 they need glibc 2.28+. They know the time zones of the
world themselves. macOS binaries link only libraries that are part of macOS and
need macOS 13 or later.
See the [binary build workflow](.github/workflows/release-binaries.yml).

The Linux and macOS binaries are native code with SQLite built in, a few
megabytes each. The Windows binary embeds Node.js and is about 105 MB.

### npx / npm (for npm-based environments)

The [npm package](https://www.npmjs.com/package/@ghostpaw/questlog) requires Node 24+:

```sh
npx -y @ghostpaw/questlog --help
npm install -g @ghostpaw/questlog
```

### Library (for harnesses embedding it in code)

```sh
npm install @ghostpaw/questlog
```

```ts
import { initQuestlogTables, read, write } from '@ghostpaw/questlog';
```

See [library usage](#quick-start). The library uses built-in `node:sqlite` with zero runtime dependencies.

### OCaml library

The engine itself is an OCaml library with SQLite built in; webhooks need
libcurl. It works on the same files as the command line and the npm package. Pin
the repository with opam, or vendor it into a dune workspace, and use the library
`ghostpaw-questlog`:

```ocaml
let () =
  Questlog.with_open "work.db" (fun db ->
      let open Questlog in
      let shop = Quest.create db ~tags:[ "home" ] ~objective:"Buy oat milk" "Go shopping" in
      let cook = Quest.create db ~due_at:(now () +. 3_600_000.) ~objective:"Soup" "Cook" in
      add_unlock db ~from_quest:shop.id ~to_quest:cook.id ();
      ignore (Quest.finish db shop.id ~outcome:"Got everything");
      List.iter
        (fun (detail : Quest.detail) -> print_endline detail.quest.title)
        (Quest.list db Available))
```

`lib/questlog.mli` documents every function.

## Quick Start

```ts
import { DatabaseSync } from 'node:sqlite';
import { initQuestlogTables, read, write } from '@ghostpaw/questlog';

const db = new DatabaseSync(':memory:');
initQuestlogTables(db);

// Capture incoming work as a rumor before committing to shape
const rumor = write.captureRumor(db, {
  title: 'Legal says the vendor terms changed',
  details: 'Need to understand pricing delta and termination clause.',
});

// Settle the rumor into real work once the shape is clear
write.settleRumor(db, rumor.id, {
  settledAt: Date.now(),
  questline: {
    title: 'Vendor Renewal',
    description: 'Commercial, legal, and approval work.',
  },
  quests: [
    { title: 'Collect redlines', objective: 'Obtain the latest legal markup.' },
    { title: 'Review pricing delta', objective: 'Compare current vs. proposed cost.' },
  ],
});

// Drive the day from derived views, not from memory
const available = read.listAvailableQuests(db);
const dueSoon = read.listDueSoonQuests(db, 7 * 24 * 60 * 60 * 1000);
const results = read.searchQuestlog(db, 'vendor');
```

## Docs

The live demo runs the library in your browser against an in-memory SQLite database. Each view below opens a different part of it:

- [Dashboard](https://questlog.ghostpaw.dev/docs/): open, available, overdue and pending work
- [Intake](https://questlog.ghostpaw.dev/docs/#/intake): capture rumors and triage them into quests
- [Quests](https://questlog.ghostpaw.dev/docs/#/quests): start, block and finish quests with an outcome
- [Planning](https://questlog.ghostpaw.dev/docs/#/planning): questlines and scheduling
- [Search](https://questlog.ghostpaw.dev/docs/#/search): full-text search across the log

## The Model

Seven concepts, strict separation of concerns:

| Concept | Purpose |
|---|---|
| **Rumor** | Incoming signal that may or may not become real work |
| **Questline** | Shared context and rollup for a group of related quests |
| **Quest** | One concrete commitment with lifecycle, timing, and outcome |
| **Repeatable Quest** | Recurring template that spawns fresh quests on a schedule |
| **Unlock** | Hard prerequisite: quest B stays blocked until quest A succeeds |
| **Reward** | Descriptive outcome attached to completed work, with a claim lifecycle |
| **Tag** | Cross-cutting label for filtering and reporting |

The unified model means one entity type covers every temporal intention:

| What it looks like | What it actually is |
|---|---|
| A todo item | A quest with no temporal metadata |
| A deadline | A quest with `dueAt` |
| A calendar event | A quest with `scheduledStartAt` and `scheduledEndAt` |
| A recurring commitment | A repeatable quest with an RRULE |
| A completed action | A quest resolved via `finishQuest` |

State is derived, not toggled. A quest's availability comes from its lifecycle, timing fields, and unlock graph — computed at read time, never stored as a status flag.

### Lifecycle at a glance

Questlog computes WoW-style markers on every read. They change as work moves through its lifecycle:

&nbsp;

> **Intake**
>
> | | | |
> |:---:|---|---|
> | $\color{Goldenrod}{\textsf{❗}}$ | *Legal says the vendor terms changed* | `rumor · open` |
> | | &darr; &ensp; settle into questline + quests | |
>
> **Quest progression**
>
> | | | |
> |:---:|---|---|
> | $\color{Goldenrod}{\textsf{❗}}$ | *Review pricing delta* | `open · available` |
> | $\color{Gray}{\textsf{❓}}$ | *Review pricing delta* | `in progress` |
> | $\color{Goldenrod}{\textsf{❓}}$ | *Review pricing delta* | `done · reward unclaimed` |
> | &ensp; ✓ &ensp; | *Review pricing delta* | `done · reward claimed` |
>
> **Other markers**
>
> | | | |
> |:---:|---|---|
> | $\color{CornflowerBlue}{\textsf{❗}}$ | *Weekly standup notes* | `repeatable · due` |
> | $\color{Gray}{\textsf{❗}}$ | *Plan Q3 roadmap* | `open · deferred` |
> | $\color{Gray}{\textsf{❓}}$ | *Obtain finance approval* | `open · blocked` |

&nbsp;

Marker IDs are semantic strings (`attention.available`, `progress.complete`, ...) computed at read time, never stored. The `markers` namespace maps each to its symbol, color, label, and CSS class for consistent rendering across HTML, TTY, and plain text.

## Two Audiences

### Human developers

Use the `read` and `write` namespaces for direct-code access to every domain operation:

```ts
import { read, write } from '@ghostpaw/questlog';

write.createQuest(db, { title: 'Ship release notes', objective: 'Draft and publish.' });
write.startQuest(db, questId);
write.finishQuest(db, questId, 'Published to blog and changelog.');

const blocked = read.listBlockedQuests(db);
const overdue = read.listOverdueQuests(db);
```

See [HUMAN.md](docs/HUMAN.md) for the full human-facing guide with worked examples.

### LLM agents

Use the `tools`, `skills`, and `soul` namespaces for a structured runtime surface designed to minimize LLM cognitive load:

```ts
import { tools, skills, soul } from '@ghostpaw/questlog';

// 12 intent-shaped tools with JSON Schema inputs and structured results
const allTools = tools.questlogTools;
const searchTool = tools.getQuestlogToolByName('search_questlog')!;
const result = searchTool.handler(db, { query: 'vendor', mode: 'browse' });

// 25 reusable workflow skills for common multi-step scenarios
const allSkills = skills.questlogSkills;

// Thinking foundation for system prompts
const prompt = soul.renderQuestlogSoulPromptFoundation();
```

Every tool returns a discriminated result with `outcome: 'success' | 'no_op' | 'needs_clarification' | 'error'`, structured entities, next-step hints, and actionable recovery advice. No thrown exceptions to parse, no ambiguous prose.

See [LLM.md](docs/LLM.md) for the full AI-facing guide covering soul, tools, and skills.

## Tools

Twelve tools shaped around operator intent, not raw storage operations:

| Tool | What it does |
|---|---|
| `search_questlog` | Cross-entity full-text search |
| `review_questlog` | Filtered list views (available, overdue, due soon, ...) |
| `inspect_questlog_item` | Detailed inspection of any single entity |
| `capture_rumor` | Record incoming work before committing to shape |
| `shape_work` | Create quests, questlines, settle rumors into structure |
| `plan_quest` | Set timing: due dates, defer dates, scheduled windows |
| `run_quest` | Start, finish, abandon, log effort |
| `organize_work` | Move quests between questlines, manage questline lifecycle |
| `manage_repeatable` | Create and maintain recurring quest templates |
| `tag_work` | Classify quests and repeatables with tags |
| `reward_work` | Attach, update, claim, or remove rewards |
| `retire_work` | Soft-delete or archive things that should leave the active surface |

Each tool exports runtime metadata — name, description, JSON Schema, input descriptions, side-effect level — so agent harnesses can wire them without reading docs.

The `run_quest` tool refuses to start a quest with unmet unlock prerequisites and returns the blocking quests with inspection hints. Set `force: true` to start anyway with a warning. The library `startQuest` function remains permissive.

## Key Properties

- **Zero runtime dependencies.** Only `node:sqlite` (built into Node 24+).
- **Single prebundled blob.** One ESM + one CJS entry in `dist/`. No subpath exports, no code splitting.
- **Pure SQLite storage.** FTS5 full-text search, CHECK-constrained state transitions, trigger-maintained indexes. Bring your own `DatabaseSync` instance.
- **Derived state.** Availability, blocking, deferral, overdue, and markers are computed at read time from fields and relationships, never stored as flags.
- **Intention-shaped writes.** `captureRumor`, `settleRumor`, `startQuest`, `finishQuest`, `abandonQuest` — operations that say what happened, not generic CRUD.
- **RFC 5545 recurrence.** Standard RRULE strings for recurring work. No custom recurrence format.
- **WoW-style markers.** Semantic marker IDs (`attention.available`, `progress.complete`, ...) computed on every read, renderable to any channel.
- **One engine, tested twice.** The npm package and the native binary come from the same OCaml code and answer the same tests, next to properties and a model of all writes.

## Performance

CPU time per call in milliseconds on an Apple silicon MacBook in everyday use, with
Node 24.14 and 10,000 quests in a file, next to release 0.15.0 (`test/parity/speed.mjs`):

| Operation | 0.15.0 | npm package | OCaml library |
|---|---:|---:|---:|
| `createQuest` | 0.20 | 0.18 | 0.13 |
| `getQuestDetail` | 0.07 | 0.04 | 0.01 |
| `searchQuestlog`, one matching quest | 0.06 | 0.03 | 0.03 |
| `searchQuestlog`, about 2,300 matching quests | 6.2 | 5.5 | 3.5 |
| `listActiveQuests`, about 7,600 quests | 50 | 40 | 20 |
| `listOverdueQuests` | 77 | 9.5 | 5.9 |
| `listScheduledForDay` | 77 | 0.07 | 0.04 |
| `spawnDueRepeatableQuests` | 62 | 0.32 | 0.12 |
| `due` (tool) | 98 | 0.90 | 0.54 |
| `tick` | 203 | 8.0 | 5.7 |
| MCP `tools/call` search | 0.07 | 0.05 | 0.04 |

Whole commands, start included, on the same database:

| Command | 0.15.0 | npm package | native binary |
|---|---:|---:|---:|
| `--version` | 55 | 53 | 5.4 |
| `add` | 45 | 45 | 5.8 |
| `search` | 48 | 45 | 5.3 |
| `list --limit 20` | 173 | 144 | 44 |
| `due --within 7d` | 177 | 69 | 7.2 |
| `tick --dry-run` | 452 | 87 | 16 |

A list or library search returns every match, with a highlighted snippet in the
case of the search, so what matches the whole log pays for building all of it.

## Package Surface

```ts
import {
  initQuestlogTables,  // schema setup
  read,                // all query functions
  write,               // all mutation functions
  tools,               // LLM tool definitions + registry
  skills,              // LLM workflow skills + registry
  soul,                // thinking foundation for system prompts
  markers,             // marker derivation and lookup
} from '@ghostpaw/questlog';
```

All domain types are also available at the root for TypeScript consumers:

```ts
import type {
  QuestlogDb,
  QuestState,
  QuestDetail,
  CreateQuestInput,
  QuestlogSearchResult,
  QuestlogToolDefinition,
  QuestlogSkill,
  QuestlogSoul,
} from '@ghostpaw/questlog';
```

## Documentation

| Document | Audience |
|---|---|
| [HUMAN.md](docs/HUMAN.md) | Human developers using the low-level `read`/`write` API |
| [LLM.md](docs/LLM.md) | Agent builders wiring tools, skills, and soul into LLM systems |
| [docs/README.md](docs/README.md) | Architecture overview: model, invariants, lifecycle, markers |
| [docs/entities/](docs/entities/) | Per-entity manuals with exact public API listings |

## Development

```bash
npm install
npm run build         # npm package: Melange, then one bundle per entry
npm run build:native  # native command line
npm test              # node:test runner, on the npm package
npm run test:native   # command-line tests, on the native binary
npm run test:hunt     # OCaml test suites
npm run check         # everything, as before a release
```

The engine is written in OCaml; building it needs opam with OCaml 5.4, dune and
Melange, see [AGENTS.md](AGENTS.md).

The repo is pinned to **Node 24.14.0** via `.nvmrc` / `.node-version` / `.tool-versions` / `mise.toml` / Volta. Use whichever version manager you prefer.

### Support

If this package helps your project, consider sponsoring its maintenance:

[![GitHub Sponsors](https://img.shields.io/badge/Sponsor-EA4AAA?style=for-the-badge&logo=github&logoColor=white)](https://github.com/sponsors/Anonyfox)

---

**[Anonyfox](https://anonyfox.com) • [MIT License](LICENSE)**

## Webhooks

Configure opt-in outbound wakes with the release binary. No server or scheduler is started.
With no targets, tick makes no network calls. Targets and retry state live in the database.

```sh
questlog hook add https://example.org/wake --min-gap 60
questlog hook add https://example.org/team --tag work --events quest.due,quest.overdue --secret-stdin
questlog hook label work
questlog hook list
questlog tick --dry-run
questlog tick
questlog watch --interval 60
questlog hook test 1
questlog review deliveries
questlog show 12
questlog hook remove 1
```

Save the signing secret printed once by `hook add` (including its `--json` result).
`--secret-stdin` reads a supplied secret from standard input; there is no secret flag.
Secrets and custom header values are stored in the database. On POSIX, new database files
and their WAL/SHM siblings use mode 0600, and directories created for them use 0700.
Existing database permissions are preserved; Windows uses its existing access controls.

Prefer `--header-stdin` for real keys (one `Name: value` line per header), keeping
values out of shell history and process arguments:
`questlog hook add https://example.org/wake --header-stdin < /secure/headers.txt`.
Keep that file private (0600 on POSIX). Repeatable `--header "Name: value"` remains
available, but exposes values in process arguments.
Headers accompany every delivery and test. Header names are shown with values replaced by
`***`; values are never included in list, show, test, tick, watch, or tool output.
Names must be HTTP tokens; `host`, `content-length`, `content-type`, and `x-questlog-*`
are reserved (case insensitive). To change headers, remove the hook and add it again.
Use separate invocations for `--header-stdin` and `--secret-stdin`.
URL userinfo is rejected; use a custom header or query key instead.
`questlog show d_…` prints delivery status, attempts, HTTP status, next attempt,
redacted target URL, and event ids; add `--json` for JSON.

List output redacts URL userinfo and query strings. Removal deletes the target and its deliveries.
A target covers the database unless `--tag` restricts it to quests with that tag;
rumors have no tags and reach database targets only. `--events` defaults to all five events.
The label defaults to the database filename without directory or extension (`questlog` for memory).
Only use labels suitable for disclosure to the receiver.

For cron:

```cron
* * * * * questlog tick
```

Cron's PATH may need `$HOME/.local/bin/questlog tick --db /path/to/quests.db`.
`watch` repeats tick (default 60 seconds, minimum 5), finishing its current tick on SIGINT/SIGTERM.
Tick exits 0 after running even when deliveries need retrying. Dry runs roll back all changes,
including repeatable materialization, and make no network calls.

Events are detected from the model at tick time:

- `quest.due`: an unresolved, undeleted quest reaches its effective due time (own `due_at`, otherwise its undeleted questline's due time).
- `quest.overdue`: that effective deadline is strictly earlier than now and the quest remains unresolved.
- `quest.unblocked`: an unresolved quest is available, all active prerequisites have succeeded or been deleted, and at least one prerequisite succeeded after its unlock was installed. Occurrence time is the latest active prerequisite success or not-before time, whichever is later.
- `repeatable.spawned`: a concrete repeatable instance was created; occurrence time is its creation time. Tick first materializes due anchors through the existing spawn operation.
- `rumor.captured`: an undeleted rumor was created; occurrence time is its creation time, even if subsequently settled or dismissed.

Each type, entity and occurrence timestamp has a persistent unique event key. Repeated ticks
and restarts do not create another occurrence. Changes removed before any tick cannot be
reconstructed. Occurrences earlier than target creation are excluded, preventing backlog floods.
Tags are evaluated when assigning an event. Already assigned events retain their batch membership.

One POST batch per target per tick contains only identifiers, types, timestamps, and the DB label:

```json
{"type":"questlog.events","db":"work","deliveryId":"d_…","sentAt":"2026-10-28T10:00:00.000Z","events":[{"id":"e_…","type":"quest.due","questId":12,"occurredAt":"2026-10-28T09:59:00.000Z"}]}
```

Headers are `content-type: application/json`, `user-agent: questlog/<version>`,
`x-questlog-delivery: <deliveryId>`, `x-questlog-timestamp: <unix seconds>`, and
`x-questlog-signature: sha256=<hex HMAC-SHA256(secret, timestamp + "." + rawBody)>`.
No titles, objectives, details, or tag text are sent. `hook test` sends a logged `hook.test`
event immediately, ignoring the min gap. Add and test are CLI-only in the tool facade;
`manage_hooks` supports list, remove, tick (with `dry_run`), and deliveries.

2xx delivers the batch. Requests time out after 5 seconds. Other responses, timeouts, and
network errors retry after 30 seconds, 1 minute, 2 minutes, 4 minutes, and so on, capped
at 1 hour, plus less than 1 second jitter. The target's min gap also applies to retries.
Eight unsuccessful attempts mark a delivery failed. Retries retain the delivery id and events.
Pending batches wait behind retries. Only the last 500 delivered entries per target are kept;
pending and failed entries are retained. Transactions and two-minute leases prevent overlapping
ticks from claiming the same delivery. A crash after receipt but before recording success can
cause another request: receivers must dedupe by delivery id.

### Verifying a delivery

Compute HMAC-SHA256 over `timestamp + "." + rawBody` with the secret and compare in constant
time. Reject timestamps older than 5 minutes (and timestamps too far in the future), then
dedupe on `x-questlog-delivery`. Use durable deduplication storage in a production receiver.
This 15-line Node example uses an in-memory set:

```js
import { createHmac, timingSafeEqual } from 'node:crypto';
import { createServer } from 'node:http';
const secret = process.env.WEBHOOK_SECRET, seen = new Set();
createServer(async (req, res) => {
  const chunks = []; for await (const chunk of req) chunks.push(chunk);
  const rawBody = Buffer.concat(chunks), h = req.headers;
  const timestamp = h['x-questlog-timestamp'], id = h['x-questlog-delivery'];
  const age = Date.now() / 1000 - Number(timestamp);
  const expected = createHmac('sha256', secret).update(timestamp + '.').update(rawBody).digest();
  const signature = String(h['x-questlog-signature'] || '');
  const actual = Buffer.from(signature.slice(7), 'hex');
  if (!id || !/^\d+$/.test(timestamp) || age > 300 || age < -300 || !/^sha256=[a-f0-9]{64}$/.test(signature) || actual.length !== expected.length || !timingSafeEqual(actual, expected)) { res.writeHead(401).end(); return; }
  if (!seen.has(id)) { seen.add(id); console.log(JSON.parse(rawBody)); }
  res.writeHead(204).end();
}).listen(8080, '127.0.0.1');
```

Repeatables accept an optional IANA time zone, such as `Europe/Berlin`, via
`repeatableQuest.tz` in `manage_repeatable` create input. Zoned RRULEs retain local
wall-clock time across DST. Omitted or null zones keep existing UTC behavior.
Ambiguous local times use the earlier instant; nonexistent times move forward.

```sh
questlog repeatable create --title "Daily review" --objective "Review tasks" --rrule FREQ=DAILY --anchor-at 2026-03-28T00:02:00+01:00 --tz Europe/Berlin
questlog repeatable revise 1 --tz Europe/Berlin
questlog repeatable revise 1 --tz none
```

The facade accepts `action: "revise"` (or `"update"`) with
`repeatableQuestId` and `tz`; null clears the zone. Existing spawned quests are
unchanged. Invalid zones are rejected; the plain CLI exits 2.
Set `GHOSTPAW_OUTPUT=json` to select CLI JSON output as with `--json`.
Other values leave the default output unchanged.

When opening the default database, the CLI prints `using default db <path>` to stderr. Suppress this notice with `-q`, `--quiet`, or `GHOSTPAW_QUIET=1`.

### Due selection and consumer claims

`questlog due [--within 15m] [--tag work --tag team] [--limit 100] [--json]`
selects open overdue/due quests and recurring occurrences through the inclusive
horizon (default `0m`). Durations use integer `m`, `h`, or `d`; limits are 1–1000.
Tags require every named tag. JSON `data` contains `items` and `hasMore`.
Each item has `kind`, `key`, `questId` or `repeatableId` + `occurrenceAt`,
`title`, epoch-millisecond `dueAt`, `overdue`, and `tags`. Text prints one line per item: key, due status, local date/time (as in list/show),
then title and space-separated `#tags`, omitted when empty. For example:

```text
quest:1  overdue  1 Nov 2026 23:59  overdue one #ops #social
occurrence:1:1792796520000  overdue  24 Oct 2026 01:02  nightly
```

The occurrence example uses Europe/Berlin local time.
Recurring occurrences use the stored time zone and due offset (default zero),
and retain their occurrence key after materialization. Resolved/deleted instances are excluded.

`questlog due --claim worker` atomically records consumer-specific claims;
reruns return only unclaimed items. Other consumers are independent.
Release with `questlog due --release 12 --claim worker`, or
`questlog due --release occurrence:3:1792882920000 --claim worker` using an item's key.
Release only removes the mark; a subsequent due call selects it again if still open.
Claims on resolved/deleted items need no cleanup.

`questlog tick --claim worker [--within 2h]` claims up to 100 due items and sends
one `quest.due` event per new claim through normal webhook batching/retries.
Its payload adds the item fields above and `consumer`; this opt-in payload includes
titles and tags. Plain tick retains its existing behavior. Dry-run rolls claims back.
The MCP/tool `due` accepts `within`, `tags`, `limit`, `claim`, and `release`;
it is marked as writing state because claim/release persist marks.

### Historical work and CLI preflights

```sh
questlog add "Review report" --due tomorrow --tag work --tag review
questlog add "Past work" --created-at 2026-10-01T00:00:00Z
questlog start 1 --at 2026-10-02T00:00:00Z
questlog done 1 --at 2026-10-05T00:00:00Z --outcome 'Completed'
questlog show rumor:1
questlog list --view rumors.open
questlog list --count --tag work
```

`createQuest(db, input)` accepts optional `now` or `createdAt` in epoch
milliseconds. `createdAt` takes precedence and must be an integer >= 1e12;
future values are accepted. Creation, start, and resolution timestamps must
remain chronological. `shape_work` accepts top-level `now` for creation,
settlement, and dismissal; nested creation times and explicit event times take
precedence. `run_quest` accepts `now` as a fallback for `startedAt` and
`resolvedAt`. All numeric tool timestamps use epoch milliseconds. Use ISO strings for dates before 2001 in calendar input fields.

`show` accepts plain quest ids or `kind:id`: quest, rumor, questline,
repeatable_quest (alias repeatable), using `inspect_questlog_item`.
`list --view rumors` shows open rumors; `rumors.open` is a CLI alias. Invalid
views list valid choices. `list --count` prints the filtered total before
pagination; `--json` prints `{ "total": N }`. Use `--count-by` separately.
`-q` aliases `--quiet` globally or after a command. `done` requires
`--outcome '...'`; omission exits 2. Invalid `call` inputs print an error result
and exit 2. `manage_repeatable` action `spawn_due` defaults `now` to the current
time, matching `preview_due`. For tool calls, nest creation data under `quest`
or `questline`, and tagging targets under `target`; validation errors show the
expected shape.

### Calendar inputs in tools and CLI

`dueAt`, `scheduledStartAt`, and `scheduledEndAt` accept integer epoch
milliseconds (>= 1e12), ISO datetime with Z/offset, YYYY-MM-DD, `today`,
`tomorrow`, `+Nd` or `+Nh` (also yesterday, negative offsets and DD.MM.YYYY).
Numeric seconds are rejected: use epoch ms or ISO. Output remains epoch ms.
`tz` is an optional top-level IANA zone; it selects the local date for relative
days and defaults to TZ/process local time. As in Affinity, calendar days map
to UTC midnight, with dueAt at UTC 23:59:59.999; hour offsets add elapsed hours.

```sh
questlog call shape_work '{"action":"create_quest","tz":"Europe/Berlin","quest":{"title":"Review report","objective":"Check report","dueAt":"2026-11-12","scheduledStartAt":"2026-11-12T09:00:00+01:00","scheduledEndAt":"2026-11-12T10:00:00+01:00"}}'
questlog add "Review report" --due tomorrow --tz Europe/Berlin
```

Create input is nested: `{action:"create_quest", quest:{title:string,
objective:string, dueAt?:number|string, scheduledStartAt?:number|string,
scheduledEndAt?:number|string, tags?:string[], allDay?:boolean}, tz?:string}`.
Validation errors include the full nested schema with field types.
