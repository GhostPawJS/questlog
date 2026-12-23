import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { closeSync, existsSync, mkdtempSync, openSync, readFileSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { isNative, program } from '../support/cli.ts';
import {
	commandInput,
	editDistance,
	enrichPlainJson,
	formatPlainDate,
	parsePlainDue,
	renderSkillMarkdown,
} from '../support/core.ts';

function capture(args: string[], env = process.env, executable = process.execPath) {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-capture-'));
	const out = join(dir, 'stdout');
	const err = join(dir, 'stderr');
	const stdout = openSync(out, 'w');
	const stderr = openSync(err, 'w');
	try {
		const { NODE_TEST_CONTEXT: _context, ...childEnv } = env;
		const child = spawnSync(executable, args, {
			stdio: ['ignore', stdout, stderr],
			env: childEnv,
		});
		assert.ifError(child.error);
		return {
			status: child.status,
			stdout: readFileSync(out, 'utf8'),
			stderr: readFileSync(err, 'utf8'),
		};
	} finally {
		closeSync(stdout);
		closeSync(stderr);
		rmSync(dir, { recursive: true, force: true });
	}
}

const cli = (args: string[], env = process.env) =>
	capture([...program.slice(1), ...args], env, program[0]);

test('version guard rejects old Node before importing CLI modules', { skip: isNative }, () => {
	const old = "Object.defineProperty(process.versions, 'node', { value: '20.19.0' })";
	const child = capture(['--import', `data:text/javascript,${old}`, ...program.slice(1), 'list']);
	assert.equal(child.status, 2);
	assert.equal(
		child.stderr,
		'questlog needs Node 24+ (found 20.19.0). Install Node 24+ (e.g. via nvm, mise or your package manager) or put it first on PATH.\n',
	);
});

test('local due dates, date formatting, tags and usage errors', () => {
	const now = new Date(2026, 9, 27, 12).getTime();
	const end = new Date(2026, 9, 28, 23, 59, 59, 999).getTime();
	for (const value of ['2026-10-28', '28.10.2026', 'tomorrow', '+1d'])
		assert.equal(parsePlainDue(value, now), end);
	assert.equal(parsePlainDue('today', now), new Date(2026, 9, 27, 23, 59, 59, 999).getTime());
	assert.equal(parsePlainDue('2026-10-28T12:30:00+02:00'), Date.parse('2026-10-28T10:30:00Z'));
	const { quest } = commandInput('add', { title: 'T', due: '1000000000000' });
	assert.equal((quest as { dueAt: number }).dueAt, 1e12);
	for (const value of ['bad', '2026-02-30', '31.04.2026'])
		assert.throws(() => parsePlainDue(value), /Invalid --due/);
	assert.equal(formatPlainDate(end, false, now), '28 Oct');
	assert.equal(
		formatPlainDate(new Date(2026, 9, 28, 12, 30).getTime(), true, now),
		'28 Oct 2026 12:30',
	);
	assert.deepEqual(
		(commandInput('add', { title: 'Tags', tag: [' a,b, ', 'c'] }).quest as { tags: string[] }).tags,
		['a', 'b', 'c'],
	);
});

test('plain JSON recursively adds ISO siblings without changing tool data', () => {
	const original = { quest: { createdAt: 0, dueAt: null, nested: [{ resolvedAt: 1000 }] } };
	assert.deepEqual(enrichPlainJson(original), {
		quest: {
			createdAt: 0,
			createdAtIso: '1970-01-01T00:00:00.000Z',
			dueAt: null,
			nested: [{ resolvedAt: 1000, resolvedAtIso: '1970-01-01T00:00:01.000Z' }],
		},
	});
	assert.equal('createdAtIso' in original.quest, false);
	assert.equal(editDistance('lsit', 'list'), 2);
	assert.ok(editDistance('abcdefgh', 'list') > 3);
});

test('skill opens with binary installation and keeps npm in the final fallback', () => {
	const markdown = renderSkillMarkdown();
	const lines = markdown.split('\n');
	assert.match(markdown, /# questlog\n\n## Install/);
	const fallback = markdown.indexOf('## Without the binary');
	assert.ok(fallback > markdown.indexOf('## Appendix'));
	assert.doesNotMatch(markdown.slice(markdown.indexOf('# questlog'), fallback), /npx|npm|Node/);
	assert.match(markdown.slice(fallback), /npx -y @ghostpaw\/questlog/);
	assert.ok(lines.includes('- `questlog search <words>` before `add` to avoid duplicates.'));
	assert.ok(
		lines.indexOf('- `questlog search <words>` before `add` to avoid duplicates.') <
			lines.findIndex((line) => line.startsWith('- `ghostpaw-questlog add')),
	);
});

test('installer aliases preserve unrelated commands and package exposes both names', () => {
	const pkg = JSON.parse(readFileSync('package.json', 'utf8'));
	assert.equal(pkg.bin.questlog, pkg.bin['ghostpaw-questlog']);
	assert.match(readFileSync('install.sh', 'utf8'), /ln -sf "\$BIN" "\$DIR\/questlog"/);
	assert.match(readFileSync('install.sh', 'utf8'), /readlink/);
	assert.match(readFileSync('install.ps1', 'utf8'), /Get-FileHash \$AliasPath/);
});

test('help resolves database options and opening reports creation once', async () => {
	const { mkdtempSync, rmSync } = await import('node:fs');
	const { tmpdir } = await import('node:os');
	const { join, resolve } = await import('node:path');
	const dir = mkdtempSync(join(tmpdir(), 'questlog-plain-'));
	try {
		const db = join(dir, 'work.db');
		const run = (args: string[]) =>
			cli([...args], {
				...process.env,
				TZ: 'Europe/Berlin',
				GHOSTPAW_QUESTLOG_DB: db,
			});
		const help = run(['--help']);
		assert.equal(help.status, 0, help.stderr);
		assert.match(help.stdout, new RegExp(`Database: ${db}`));
		assert.match(help.stdout, /GHOSTPAW_QUESTLOG_DB/);
		assert.match(
			run(['--db', 'relative.db', '--help']).stdout,
			new RegExp(`Database: ${resolve('relative.db')}`),
		);
		assert.equal(run(['add', 'First quest']).stderr, `created ${db}\n`);
		assert.equal(run(['list']).stderr, '');
		assert.equal(run(['--db', ':memory:', 'list']).stderr, '');
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('shell installer creates and refreshes its alias but preserves unrelated files', async () => {
	const { writeFileSync, readlinkSync, unlinkSync } = await import('node:fs');
	const dir = mkdtempSync(join(tmpdir(), 'questlog-alias-'));
	try {
		const source = readFileSync('install.sh', 'utf8');
		const start = source.indexOf('if { [ ! -e "$DIR/questlog" ]');
		const end = source.indexOf('\nfi', start) + 3;
		assert.ok(start > 0);
		const script = `say() { printf '%s\\n' "$*" >&2; }\n${source.slice(start, end)}`;
		const run = () =>
			capture(['-c', script], { ...process.env, DIR: dir, BIN: 'ghostpaw-questlog' }, '/bin/sh');
		writeFileSync(join(dir, 'ghostpaw-questlog'), 'binary');
		assert.equal(run().status, 0);
		assert.equal(readlinkSync(join(dir, 'questlog')), 'ghostpaw-questlog');
		assert.equal(run().status, 0);
		unlinkSync(join(dir, 'questlog'));
		writeFileSync(join(dir, 'questlog'), 'unrelated');
		assert.match(run().stderr, /Skipping/);
		assert.equal(readFileSync(join(dir, 'questlog'), 'utf8'), 'unrelated');
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('add accepts a positional title or --title and rejects both', () => {
	for (const args of [['My title'], ['--title', 'My title']]) {
		const result = cli(['--db', ':memory:', 'add', ...args, '--json']);
		assert.equal(result.status, 0, result.stderr);
		assert.equal(JSON.parse(result.stdout).data.quest.title, 'My title');
	}
	const both = cli(['--db', ':memory:', 'add', 'My title', '--title', 'Other']);
	assert.equal(both.status, 2);
	assert.match(both.stderr, /give the title once: either as the first argument or with --title/);
});

test('shell installer validates explicit targets and permits Rosetta', () => {
	const source = readFileSync('install.sh', 'utf8');
	const setup = source.slice(0, source.indexOf('if [ -z "$VERSION" ]'));
	const script = `uname() { case "$1" in -s) printf '%s\\n' "$TEST_OS" ;; -m) printf '%s\\n' "$TEST_ARCH" ;; esac; }\n${setup}\nprintf '%s\\n' "$OS-$ARCH"`;
	for (const [os, arch, detected] of [
		['Linux', 'x86_64', 'linux-x64'],
		['Linux', 'aarch64', 'linux-arm64'],
		['Darwin', 'arm64', 'darwin-arm64'],
		['Darwin', 'x86_64', 'darwin-x64'],
	] as const) {
		const env = { ...process.env, TEST_OS: os, TEST_ARCH: arch };
		const run = (...args: string[]) =>
			capture(['-c', script, 'install.sh', ...args], env, '/bin/sh');
		assert.equal(run().stdout.trim(), detected);
		assert.equal(run('--target', detected as string).stdout.trim(), detected);
		const wrong = detected === 'linux-x64' ? 'linux-arm64' : 'linux-x64';
		assert.match(
			run('--target', wrong).stderr,
			new RegExp(`this machine is ${detected}; use the ${detected} install line`),
		);
		assert.match(
			run('--target', 'unknown').stderr,
			/linux-x64, linux-arm64, darwin-arm64, darwin-x64/,
		);
		if (detected === 'darwin-arm64')
			assert.equal(run('--target', 'darwin-x64').stdout.trim(), 'darwin-x64');
	}
});

test('delivery text uses local time across winter and summer including ISO event timestamps', () => {
	const code = `
import { textOutput } from ${JSON.stringify(new URL('../support/core.ts', import.meta.url).href)};
const nextAttemptAt = Date.parse('2026-10-29T08:00:00Z');
const createdAt = Date.parse('2026-07-01T07:00:00Z');
console.log(textOutput({ nextAttemptAt, createdAt, events: [{ occurredAt: '2026-07-01T07:00:00Z' }] }));
`;
	const result = capture(['--no-warnings', '--input-type=module', '-e', code], {
		...process.env,
		TZ: 'Europe/Berlin',
	});
	assert.equal(result.status, 0, result.stderr);
	assert.match(result.stdout, /nextAttemptAt: 29\/10\/2026, 9:00:00 CET/);
	assert.match(result.stdout, /createdAt: 01\/07\/2026, 9:00:00 CEST/);
	assert.match(result.stdout, /occurredAt: 01\/07\/2026, 9:00:00 CEST/);
	assert.doesNotMatch(result.stdout, /2026-07-01T/);
});

test('list tags filter quests with AND semantics before the display limit', () => {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-tags-'));
	try {
		const db = join(dir, 'nested', 'deeper', 'work.db');
		const run = (args: string[]) => cli(['--db', db, ...args]);
		for (const args of [
			['add', 'First', '--tag', 'work'],
			['add', 'Both', '--tag', 'work', '--tag', 'urgent'],
			['add', 'Other', '--tag', 'home'],
		]) {
			const result = run(args);
			assert.equal(result.status, 0, result.stderr);
		}
		assert.ok(existsSync(db));
		const titles = (args: string[]) => {
			const result = run(['list', '--json', ...args]);
			assert.equal(result.status, 0, result.stderr);
			return JSON.parse(result.stdout)
				.data.items.map((item: { title: string }) => item.title)
				.sort();
		};
		assert.deepEqual(titles(['--tag', ' WORK ']), ['Both', 'First']);
		assert.deepEqual(titles(['--tag', 'work', '--tag', 'urgent']), ['Both']);
		assert.deepEqual(titles(['--view', 'quests.open', '--tag', 'urgent']), ['Both']);
		assert.deepEqual(titles(['--tag', 'missing']), []);
		assert.equal(titles(['--tag', 'work', '--limit', '1']).length, 1);
		const limited = run(['list', '--tag', 'urgent', '--limit', '1']);
		assert.equal(limited.status, 0, limited.stderr);
		assert.match(limited.stdout, /Both/);
		assert.doesNotMatch(limited.stdout, /First|Other/);
		const capped = run(['list', '--tag', 'work', '--limit', '1']);
		assert.equal(capped.status, 0, capped.stderr);
		assert.equal((capped.stdout.match(/First|Both/g) ?? []).length, 1);
		assert.doesNotMatch(capped.stdout, /Other/);
		for (const view of ['rumors', 'questlines', 'deliveries', 'repeatables.due_anchors']) {
			const result = run(['list', '--view', view, '--tag', 'work']);
			assert.equal(result.status, 2);
			assert.match(result.stderr, /--tag requires a quest view/);
		}
		assert.match(run(['list', '--help']).stdout, /Require every tag.*AND/);
		const invalidDir = join(db, 'nested');
		const invalid = cli(['--db', join(invalidDir, 'work.db'), 'migrate']);
		assert.equal(invalid.status, 2);
		assert.equal(
			invalid.stderr,
			`Cannot create database directory ${invalidDir}: a path component is not a directory\n`,
		);
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('help after positionals at one and two levels never opens a database', () => {
	for (const command of [
		['add', 'x'],
		['hook', 'remove', '3'],
	]) {
		for (const flag of ['--help', '-h']) {
			const result = cli(['--db', '/unavailable/help.db', ...command, flag]);
			assert.equal(result.status, 0, result.stderr);
			assert.match(result.stdout, command[0] === 'hook' ? /questlog hook.*remove/s : /Usage:/);
			assert.equal(result.stderr, '');
		}
	}
});

test('literal search, raw FTS and start work through the CLI', () => {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-search-'));
	try {
		const db = join(dir, 'work.db');
		const run = (...args: string[]) => cli(['--db', db, ...args]);
		for (const title of [
			'instagram-desk: note',
			'agentpreneur: German WoW price visible',
			'-leading',
			'alpha',
			'beta',
		]) {
			const added = run('add', '--', title);
			assert.equal(added.status, 0, added.stderr);
		}
		for (const query of [
			'instagram-desk:',
			'agentpreneur: German WoW price visible',
			'"agentpreneur:"',
			'German WoW',
			'-leading',
		]) {
			const result = run('search', '--json', '--', query);
			assert.equal(result.status, 0, result.stderr);
			assert.equal(JSON.parse(result.stdout).data.returnedCount, 1);
		}
		const raw = run('search', 'alpha OR beta', '--fts', '--json');
		assert.equal(raw.status, 0, raw.stderr);
		assert.equal(JSON.parse(raw.stdout).data.returnedCount, 2);
		const invalid = run('search', 'desk:', '--fts');
		assert.equal(invalid.status, 2);
		assert.match(invalid.stdout + invalid.stderr, /Invalid FTS query: "desk:"/);
		const started = run('start', '1');
		assert.equal(started.status, 0, started.stderr);
		assert.match(started.stdout, /id 1/);
		assert.equal(
			JSON.parse(run('show', '1', '--json').stdout).data.item.detail.state,
			'in_progress',
		);
		assert.equal(run('start', '999').status, 3);
		assert.match(run('--help').stdout, /start/);
		assert.deepEqual(commandInput('start', { id: 1, force: true }), {
			action: 'start',
			questId: 1,
			force: true,
		});
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('list pagination bounds text and JSON after filtering', () => {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-page-'));
	try {
		const db = join(dir, 'work.db');
		const run = (args: string[], env = process.env) => cli(['--db', db, ...args], env);
		for (const title of ['One', 'Two', 'Three']) assert.equal(run(['add', title]).status, 0);
		const full = JSON.parse(run(['list', '--json']).stdout).data.items;
		for (const envJson of [false, true]) {
			const result = run(
				['list', '--limit', '1', '--offset', '1', ...(envJson ? [] : ['--json'])],
				{ ...process.env, GHOSTPAW_OUTPUT: envJson ? 'json' : '' },
			);
			assert.equal(result.status, 0, result.stderr);
			const data = JSON.parse(result.stdout).data;
			assert.deepEqual(data.items, full.slice(1, 2));
			assert.deepEqual([data.total, data.offset, data.limit, data.hasMore], [3, 1, 1, true]);
		}
		const text = run(['list', '--limit', '1', '--offset', '1']);
		assert.match(text.stdout, new RegExp(full[1].title));
		assert.equal(text.stdout.trim().split('\n').length, 1);
		const end = JSON.parse(run(['list', '--json', '--offset', '3']).stdout).data;
		assert.deepEqual(end.items, []);
		assert.equal(end.hasMore, false);
		assert.equal(run(['list', '--offset', '-1']).status, 2);
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('default database notice uses stderr and respects explicit selection and quiet', () => {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-notice-'));
	try {
		const env = {
			...process.env,
			HOME: dir,
			GHOSTPAW_QUESTLOG_DB: '',
			GHOSTPAW_QUIET: '',
			GHOSTPAW_OUTPUT: '',
		};
		const run = (args: string[], overrides = {}) => cli([...args], { ...env, ...overrides });
		const db = join(dir, '.ghostpaw', 'questlog.db');
		run(['migrate']);
		const normal = run(['list']);
		assert.equal(normal.stderr, `using default db ${db}\n`);
		for (const quiet of [run(['list', '--quiet']), run(['list'], { GHOSTPAW_QUIET: '1' })]) {
			assert.equal(quiet.stdout, normal.stdout);
			assert.equal(quiet.stderr, '');
		}
		assert.equal(run(['list', '--db', db]).stderr, '');
		assert.equal(run(['list'], { GHOSTPAW_QUESTLOG_DB: db }).stderr, '');
		for (const args of [
			['help'],
			['--version'],
			['tools'],
			['describe', 'review_questlog'],
			['skill'],
			['list', '--help'],
			['hook', '--help'],
		])
			assert.equal(run(args).stderr, '');
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('drop and quest abandon record facade outcomes with optional reasons', () => {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-drop-'));
	try {
		const run = (...args: string[]) => cli(['--db', join(dir, 'work.db'), ...args]);
		for (const prefix of [['drop'], ['quest', 'abandon']]) {
			for (const reason of [undefined, 'No longer needed']) {
				assert.equal(run('add', 'Disposable').status, 0);
				const items = JSON.parse(run('list', '--json').stdout).data.items;
				const id = String(items.find((item: { title: string }) => item.title === 'Disposable').id);
				const result = run(...prefix, id, ...(reason ? ['--reason', reason] : []), '--json');
				assert.equal(result.status, 0, result.stderr);
				const data = JSON.parse(result.stdout).data;
				assert.equal(data.action, 'abandon');
				assert.equal(data.quest.success, false);
				assert.equal(data.quest.outcome, reason ?? 'Abandoned via CLI.');
				const stored = JSON.parse(run('show', id, '--json').stdout);
				assert.match(JSON.stringify(stored), new RegExp(reason ?? 'Abandoned via CLI.'));
			}
			assert.equal(run(...prefix, '99999').status, 3);
			assert.equal(run(...prefix).status, 2);
			assert.match(run(...prefix, '--help').stdout, /--reason/);
		}
	} finally {
		rmSync(dir, { recursive: true, force: true });
	}
});

test('unknown quest actions recommend tagged add before parsing flags or opening a database', () => {
	for (const action of ['create', 'new', 'add', 'typo']) {
		const result = cli([
			'--db',
			'/missing/questlog/work.db',
			'quest',
			action,
			'Title',
			'--tag',
			'x',
		]);
		assert.equal(result.status, 2);
		assert.match(result.stderr, /Available quest actions: revise, abandon/);
		assert.match(result.stderr, /questlog add "<title>" --tag x/);
		assert.doesNotMatch(result.stderr, /Unknown flag/);
	}
});

test('default help leads with core flow and retains advanced command discovery', () => {
	const result = cli(['--help']);
	assert.equal(result.status, 0);
	const [core, advanced] = result.stdout.split('Advanced:');
	assert.ok(core && advanced);
	let previous = -1;
	for (const command of ['add', 'list', 'start', 'done', 'due', 'drop']) {
		const index = core.search(new RegExp(`  ${command}(?: |\\n)`));
		assert.ok(index > previous, command);
		previous = index;
	}
	for (const command of [
		'Rumors',
		'Unlocks',
		'rewards',
		'hook',
		'repeatable',
		'tools',
		'describe',
		'call',
	]) {
		assert.ok(advanced.includes(command), command);
	}
	assert.doesNotMatch(core, /shape_work|reward_work|repeatable|hook/);
	assert.match(cli(['quest', '--help']).stdout, /abandon/);
});
