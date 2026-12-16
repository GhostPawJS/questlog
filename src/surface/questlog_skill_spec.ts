import { questlogSkills } from '../skills/skill_registry.ts';
import { questlogSoulTraits } from '../soul.ts';
import { reviewQuestlogTool } from '../tools/review_questlog_tool.ts';
import { questlogMcpInstructions } from './questlog_mcp_instructions.ts';
import { questlogSurfaceTools } from './questlog_surface_tools.ts';

export const questlogSkillSpec = {
	name: 'questlog',
	cheatSheet: [
		'## Install',
		'',
		'Linux/macOS:',
		'',
		'```sh',
		'curl -fsSL https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.sh | sh',
		'```',
		'',
		'Installs `~/.local/bin/ghostpaw-questlog` after checking SHA256SUMS.',
		'',
		'Windows x64 (PowerShell):',
		'',
		'```powershell',
		'irm https://raw.githubusercontent.com/GhostPawJS/questlog/main/install.ps1 | iex',
		'```',
		'',
		'Run tools as `ghostpaw-questlog ...`; use `~/.local/bin/ghostpaw-questlog` if it is not on PATH.',
		'',
		'`questlog` and `ghostpaw-questlog` are the same binary.',
		'',
		'- `questlog search <words>` before `add` to avoid duplicates.',
		'- `ghostpaw-questlog add "Write the report" --tag work --due tomorrow`; `questlog add "Review report" --due tomorrow --tag work --tag review` creates timing and tags together.',
		`- \`questlog list [--view <view>]\`: ${reviewQuestlogTool.inputSchema.properties?.view?.enum?.join(', ')}.`,
		'- `questlog start 12 [--force]` starts a quest. Backfill with `questlog add "Past work" --created-at 2026-10-01T00:00:00Z`, `start <id> --at 2026-10-02T00:00:00Z`, then `done <id> --at 2026-10-05T00:00:00Z --outcome "Completed"`. Library: createQuest input now or createdAt; tool: shape_work now or quest.createdAt. Explicit timestamps take precedence over now. createdAt requires integer epoch milliseconds >= 1e12; future values are accepted.',
		'- `questlog done 12 --outcome "Report sent"`',
		'- `questlog search "release"`',
		'- `questlog show 12` or `questlog show rumor:1`; kind:id supports quest, rumor, questline, repeatable_quest (alias repeatable), via inspect_questlog_item.',
		'- `questlog list --view quests.available`',
		'- `questlog quest revise <id> --title "New title"`: revise a quest title.',
		'- `questlog list --count-by tag|prefix`: count filtered quests. `questlog list --count [--tag work]` prints a filtered total before pagination; with --json it prints {total}. Rumor views: rumors or its CLI alias rumors.open.',
		'- `questlog list --view quests.duplicates`: review open quests with similar titles.',
		'- Use `--json` on any plain command, or set `GHOSTPAW_OUTPUT=json`. `list --limit N --offset M` paginates both formats; JSON data includes total, offset, limit, hasMore.',
		'- Calendar inputs: dueAt/scheduledStartAt/scheduledEndAt accept epoch ms >= 1e12 (seconds rejected), ISO datetime, YYYY-MM-DD, today, tomorrow, +Nd/+Nh. Optional top-level tz selects relative local days; calendar days use UTC midnight, dueAt UTC end of day. Nest create fields under quest: {title:string, objective:string, dueAt?:number|string, scheduledStartAt?:number|string, scheduledEndAt?:number|string}. CLI: add TITLE --due tomorrow --tz Europe/Berlin.',
		'- Repeatables: `repeatable create --title TITLE --objective OBJECTIVE --rrule FREQ=DAILY --anchor-at ISO --tz Europe/Berlin`; `repeatable revise <id> --tz <zone|none>`. Facade create uses `repeatableQuest.tz`; update/revise uses `tz` (null clears). Zoned recurrence keeps wall-clock time across DST; no tz keeps UTC behavior.',
		'- Exit codes: 0 ok / 1 error / 2 usage (including missing done --outcome and invalid call input) / 3 needs input or item not found.',
		'- Database: `~/.ghostpaw/questlog.db`; override with `--db` or `GHOSTPAW_QUESTLOG_DB`. Default opens print `using default db <path>` to stderr; suppress with `-q` or `--quiet` or `GHOSTPAW_QUIET=1`. Use one database per project. CLI and MCP reads open it read-only. Missing databases stay absent (CLI exit 3). For an outdated schema (exit 1), run `questlog migrate`. Writes and migrations use WAL. `migrate --json` reports both schema versions.',
		'- `questlog --version` prints the installed version; `questlog skill --short` prints this cheat sheet.',
		'- `questlog skill --list` lists guides; `questlog skill webhooks` reads one.',
		'- Webhooks: `questlog hook add <url>`, `questlog tick --dry-run`, `questlog watch`. Read `questlog skill webhooks` for events, signing, verification, and cron setup.',
		'- `questlog due [--within 15m] [--tag x] [--claim worker]`: due/overdue quests and occurrences; `--claim` returns each item once per consumer; `due --release <key> --claim worker` unclaims; `tick --claim worker` sends `quest.due` webhooks.',
	].join('\n'),
	description:
		'Use the release binary ghostpaw-questlog to manage local tasks, calendar commitments, and recurring work. Use when planning, executing, reviewing, or organizing work.',
	license: 'MIT',
	compatibility:
		'Release binary ghostpaw-questlog (no runtime needed); MCP stdio via ghostpaw-questlog mcp.',
	bin: 'ghostpaw-questlog',
	packageName: '@ghostpaw/questlog',
	server: 'ghostpaw-questlog',
	about: `${questlogMcpInstructions}

## Running inside sandboxed agent harnesses

For writes and migrations, keep the database and its parent directory inside a writable root,
including SQLite's \`-wal\` and
\`-shm\` side files. A default DB under \`~/.ghostpaw\` outside those roots can fail
with \`SQLITE_CANTOPEN\` or \`EPERM\` (often exit 70; directory creation failures
may exit 2), even when normal shell permissions allow access. Put the DB inside the workspace with \`--db ./state/questlog.db\`,
or set \`GHOSTPAW_QUESTLOG_DB="$PWD/state/questlog.db"\` for CLI/MCP use.

To use an external DB directory, add it when starting the OpenAI Codex CLI
(replace \`<dir-with-db>\` with its absolute path):

\`\`\`sh
codex exec --sandbox workspace-write --add-dir <dir-with-db> "Run the GhostPaw CLI"
\`\`\`

Alternatively, set \`sandbox_workspace_write.writable_roots\` in
\`~/.codex/config.toml\` before starting the session:

\`\`\`toml
[sandbox_workspace_write]
writable_roots = ["/absolute/dir-with-db"]
\`\`\`
`,
	tools: questlogSurfaceTools,
	workflows: questlogSkills,
	principles: questlogSoulTraits.map((trait) => trait.principle),
};
