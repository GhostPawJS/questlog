# @ghostpaw/questlog

A synchronous SQLite library that unifies tasks, calendar commitments, and recurring work.

## Use

Install in a consuming project with `npm install @ghostpaw/questlog` (Node 24+).

```ts
import { DatabaseSync } from 'node:sqlite';
import { initQuestlogTables, read, write } from '@ghostpaw/questlog';

const db = new DatabaseSync('questlog.sqlite');
db.exec('PRAGMA journal_mode = WAL; PRAGMA busy_timeout = 5000;');
initQuestlogTables(db);
const quest = write.createQuest(db, {
  title: 'Review release notes',
  objective: 'Check changes against the release.',
});
console.log(read.getQuestDetail(db, quest.id));
db.close();
```

Library callers open and close their own SQLite connections.
CLI reads and read-only MCP tools open existing databases read-only.
Writes and `ghostpaw-questlog migrate` use WAL and create or upgrade the schema.
For file-backed databases, enable WAL and set `busy_timeout = 5000` on each
connection as shown above to reduce contention and wait up to five seconds for locks.

The tool facade lives in `core/tool*.ml` and is exported as `tools` from the package root.
Use `tools.questlogTools` or `tools.getQuestlogToolByName('search_questlog')`;
call a tool's `handler(db, input)`. Results contain `ok`, `outcome`, `summary`,
and `entities`. Outcomes are `success`, `no_op`, `needs_clarification`, or `error`;
successes include `data`, clarification results include `clarification`, and
errors include `error`. Optional `warnings` and `next` give further guidance.

## Layout

The engine is written once in OCaml and built twice: natively for the binary
and with Melange for the npm package.

- `core/`: all behavior and no platform code: storage and domain model (`schema`, `quest`, `questline`, `rumor`, `repeatable`, `recurrence`, `tag`, `reward`, `unlock`, `detail`, `work`, `due`, `search`), webhooks (`hook`, `tick`, `delivery`), tools (`tool`, `tool_*`, `tools`, `guides`), surfaces (`cli`, `commands`, `manual`, `mcp`, `skill`).
- `native/`, `js/`: the platform modules `core/` relies on (`Db`, `Text`, `Num`, `Json`, `Zones`, `Http`, `Host`, …), same names and interfaces on both sides. `native/` binds the SQLite in `vendor/sqlite/` and libcurl; `js/` binds `node:sqlite` and `fetch` and adds the JavaScript API in `js/entry/`.
- `lib/`: the public OCaml library `ghostpaw-questlog` (module `Questlog`), documented in `questlog.mli`. The engine below it is `ghostpaw-questlog.engine` and may change at any time.
- `bin/`: the native command line.
- `types/`: TypeScript declarations of the npm package. `src/demo/`: the browser demo.
- `native/unicode_data.ml` and `native/zones_data.ml` are generated from Node's tables by `scripts/unicode/` and `scripts/zones/`.
- `scripts/npm/`: npm bundle; `scripts/release/`: Linux and macOS binaries; `scripts/sea/`: Windows binary, smoke test, startup benchmark.
- `scripts/surfaces/`: generates `SKILL.md`, `skills/questlog/`, directory manifests and MCP Bundle metadata. Run `npm run surfaces`; do not edit outputs by hand.
- `scripts/guard/`: size, API, consumer and startup guards; `scripts/bench/`: benchmarks.
- `docs/`: usage and entity guides; `.github/workflows/`: CI and releases.

## Contribute

Use Node 24 and opam with OCaml 5.4 (`opam install dune melange.6.0.1-54`, and
hunt at the commit named in `.github/actions/ocaml/action.yml`). Linux needs the
headers of libcurl.

`npm run check` is the single gate: build, types, lint, tests on both builds,
OCaml suites, zero runtime dependencies, generated-surface drift, gzip size
budgets (`budgets.json`), the public API snapshot (`api-surface.json`), a packed
consumer install and cold-start budgets. It needs nothing but this machine.

Use `node:test` and `node:assert` with `*.test.ts` in `test/`. `npm run test:native`
runs the command-line tests against the native binary. `npm run test:hunt` runs
`test/hunt/` and `test/library/`: properties that compare the engine with plain
reference versions, a model of all writes, rules and time zones, cost limits and
query plans, several domains, and the binary under crashes and crowds. A failing
property prints its seed; `HUNT_SEED` repeats it and `HUNT_COUNT` runs more cases.
`test/recorded_library.json`, `test/recorded_tools.json` and
`test/surface/recorded_cli.json` hold complete answers of release 0.15.0, which
the tests next to them replay. `test/parity/` compares two builds, for example
this one and a published release, on the same random input; each file says how.
Both builds must print and store the same bytes.

Assert real behavior; preserve existing assertions and coverage, without skips or
exclusions. Keep zero runtime dependencies. Do not change public exports, tool
names or input fields, CLI flags, or database schemas incompatibly. Keep
synchronous APIs synchronous. Update budgets and the API snapshot
(`npm run budgets:update`) only on purpose, and say why in the commit message.
Add changes under `Unreleased` in `CHANGELOG.md`.

Maintainers release with `npm run release:patch` or `npm run release:minor`.
These commands increment the version, create a tag, and push commits and tags;
the tag triggers CI verification and npm publication with provenance.
Leave review changes uncommitted; do not run release or deployment commands during a sweep.
