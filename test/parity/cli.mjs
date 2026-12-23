// Runs the same command lines against two CLIs and reports every difference in stdout, stderr and
// exit code. A native candidate reads the shared clock through a library that `dune build @clock`
// makes and FROZEN_CLOCK=_build/default/test/frozen_clock.so names.
// Usage: node test/parity/cli.mjs <candidate> <reference.js> [seed] [commands]
// RECORD=<file> adds the session to what test/surface/recorded_cli.test.ts replays.
import { spawnSync } from 'node:child_process';
import { existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { differences, neutral } from './database.mjs';

const [candidate, reference] = process.argv.slice(2, 4).map((path) => resolve(path));
const [seed = '1', commands = '6'] = process.argv.slice(4);
const root = mkdtempSync(join(tmpdir(), 'questlog-parity-'));
let state = Number(seed) * 2654435761 + 1;
const random = () => {
	state = (Math.imul(state ^ (state >>> 15), 0x2c1b3c6d) + 0x9e3779b9) >>> 0;
	return ((state ^ (state >>> 13)) >>> 0) / 4294967296;
};
const pick = (list) => list[Math.floor(random() * list.length)];

// Both processes see the same clock, which advances by a few hours per command.
let clock = 1_780_000_000_000;
const frozen = new URL('./frozen_clock.mjs', import.meta.url).pathname;
const command = (file) =>
	file.endsWith('.js') ? [process.execPath, ['--import', frozen, file]] : [file, []];
function run(file, name, args, input, env) {
	const cwd = join(root, name);
	const [bin, prefix] = command(file);
	const result = spawnSync(bin, [...prefix, ...args], {
		cwd,
		input: input ?? '',
		encoding: 'utf8',
		env: {
			PATH: process.env.PATH,
			HOME: cwd,
			TZ: process.env.TZ ?? 'Europe/Berlin',
			QUESTLOG_TEST_NOW: String(clock),
			DYLD_INSERT_LIBRARIES: process.env.FROZEN_CLOCK ?? '',
			LD_PRELOAD: process.env.FROZEN_CLOCK ?? '',
			...env,
		},
	});
	return { stdout: result.stdout, stderr: result.stderr, status: result.status ?? result.signal };
}
const scrub = (text, name) => neutral(text, join(root, name));

const words =
	'deploy tuesday Café api: Server likes coffee tea ÜBER python node sqlite memory the a user Maria: München 42 v2.1 naïve release staging'.split(
		' ',
	);
const title = () =>
	Array.from({ length: 1 + Math.floor(random() * 5) }, () => pick(words)).join(' ');
const id = () => String(1 + Math.floor(random() * 9));
const maybe = (chance, ...args) => (random() < chance ? args : []);
const output = () =>
	pick([[], [], [], ['--json'], ['--json', '--compact'], ['--compact'], ['-q'], ['--no-json']]);
const day = () =>
	pick([
		'today',
		'tomorrow',
		'+3d',
		'+0d',
		'+12h',
		'-5h',
		'2026-07-14',
		'14.07.2026',
		'2026-02-30',
		'31.12.1999',
		'2026-10-25T02:30',
		'2026-03-29T02:30',
		'2026-08-01T10:00:05.25+02:00',
		'2026-08-01T10:00Z',
		'2026-08-01T25:00',
		'soon',
		'5',
		'1799999999999',
		'+99999999999d',
		'',
	]);
const moment = () =>
	pick(['2026-05-01T10:00:00Z', '1779999999000', '2026-05-01', '17', 'nope', '1 May 2026', '']);
const views = [
	'deliveries',
	'questlines',
	'quests.active',
	'quests.available',
	'quests.blocked',
	'quests.deferred',
	'quests.due_soon',
	'quests.in_progress',
	'quests.missed_scheduled',
	'quests.duplicates',
	'quests.open',
	'quests.overdue',
	'quests.resolved',
	'quests.scheduled_for_day',
	'quests.scheduled_now',
	'repeatables.due_anchors',
	'rumors',
];
const zones = [
	'Europe/Berlin',
	'America/New_York',
	'Asia/Kolkata',
	'Bad/Zone',
	'none',
	'+02:00',
	'',
];
const tool = (name, input) => ['call', name, JSON.stringify(input)];
const steps = [
	() => [
		'add',
		title(),
		...maybe(0.5, '--due', day()),
		...maybe(0.4, '--tag', pick(['work', 'home', 'work,review', ' Deep Focus ', ','])),
		...maybe(0.2, '--tag', 'x'),
		...maybe(0.2, '--objective', pick(['why not', '@note.txt', '@none.txt', '@@at', '@'])),
		...maybe(0.15, '--tz', pick(zones)),
		...maybe(0.1, '--questline', pick(['1', '7', 'x'])),
		...maybe(0.15, '--created-at', moment()),
	],
	() => ['list', ...maybe(0.5, '--view', pick(views)), ...maybe(0.2, '--tag', 'work')],
	() => [
		'list',
		'--view',
		pick(['quests.open', 'quests.resolved', 'rumors.open', 'available', 'questlines']),
		...maybe(0.3, '--limit', pick(['2', '1', '0', '-1', 'x'])),
		...maybe(0.3, '--offset', pick(['1', '0', '99', '-1'])),
		...maybe(0.3, '--count'),
		...maybe(0.3, '--count-by', pick(['tag', 'prefix', 'x'])),
	],
	() => ['review', pick([...views, 'duplicates', 'x'])],
	() => ['start', id(), ...maybe(0.2, '--at', moment()), ...maybe(0.2, '--force')],
	() => ['done', id(), ...maybe(0.8, '--outcome', title()), ...maybe(0.2, '--at', moment())],
	() => ['drop', id(), ...maybe(0.5, '--reason', title())],
	() => ['quest', 'abandon', id()],
	() => ['quest', 'revise', id(), '--title', pick([title(), ' '])],
	() => ['show', pick([id(), `quest:${id()}`, 'x', '1:2:3', 'thing:1', 'quest:'])],
	() => ['search', title(), ...maybe(0.2, '--limit', '2'), ...maybe(0.1, '--fts')],
	() => ['search', pick(words)],
	() => [
		'due',
		...maybe(0.6, '--within', pick(['15m', '2d', '7d', '0m', 'x', '60d'])),
		...maybe(0.2, '--tag', 'work'),
		...maybe(0.2, '--claim', pick(['a', 'b'])),
		...maybe(0.1, '--release', id()),
		...maybe(0.2, '--limit', '2'),
	],
	() => [
		'repeatable',
		'create',
		'--title',
		title(),
		'--objective',
		title(),
		'--rrule',
		pick(['FREQ=DAILY', 'FREQ=WEEKLY;BYDAY=MO,TH', 'FREQ=MONTHLY;INTERVAL=2', 'x']),
		'--anchor-at',
		pick(['2026-05-20', '1779999999000', 'x', '2026-05-29T10:00+02:00']),
		...maybe(0.5, '--tz', pick(zones)),
	],
	() => ['repeatable', 'revise', pick(['1', '2', '9']), ...maybe(0.9, '--tz', pick(zones))],
	() => tool('capture_rumor', { title: title(), ...(random() < 0.5 ? { details: title() } : {}) }),
	() => tool('manage_repeatable', { action: 'spawn_due' }),
	() => tool('organize_work', { action: 'link_unlock', fromQuestId: +id(), toQuestId: +id() }),
	() =>
		tool('shape_work', {
			action: 'create_questline',
			questline: { title: title(), description: 'd' },
		}),
	() => ['tag_work', '--action', 'tag', '--target', `{"kind":"quest","id":${id()}}`, '--tags', 'a'],
	() => ['tick', '--dry-run'],
	() => ['tick', ...maybe(0.3, '--claim', 'a', '--within', '3d')],
	() => ['hook', 'label', ...maybe(0.3, title())],
];

const tools = [
	'manage_hooks',
	'search_questlog',
	'review_questlog',
	'inspect_questlog_item',
	'capture_rumor',
	'shape_work',
	'plan_quest',
	'run_quest',
	'organize_work',
	'manage_repeatable',
	'tag_work',
	'reward_work',
	'retire_work',
	'due',
];
const plain =
	'due repeatable drop quest tick review add list done search show start hook watch migrate mcp skill tools describe call'.split(
		' ',
	);
const fixed = [
	[],
	['--help'],
	['-h'],
	['help'],
	['help', 'add'],
	['--version'],
	['-v'],
	['--version', '--json'],
	['--json', '--version'],
	['--version', '--short'],
	['--short'],
	['tools'],
	['tools', '--json'],
	['skill'],
	['skill', '--short'],
	['skill', '--list'],
	['skill', 'webhooks'],
	['skill', 'nope'],
	['skill', 'a', 'b'],
	['skill', ''],
	['migrate', 'x'],
	['migrate'],
	['migrate', '--json'],
	['migrate', '-j', '-q'],
	...plain
		.flatMap((name) => [[name], [name, '--help'], [name, '-h', 'x']])
		.filter((args) => !(args.length === 1 && (args[0] === 'mcp' || args[0] === 'watch'))),
	...tools.flatMap((name) => [
		['describe', name],
		[name],
		[name, '--help'],
		['call', name, '{}'],
		['call', name, '{"action":"nope"}'],
	]),
	['nope'],
	['lst'],
	['serch', 'x'],
	['--nope'],
	['list', '--nope'],
	['list', '--limt', '3'],
	['list', '--limit'],
	['list', '--limit=2'],
	['list', '--limit', '1.5'],
	['list', '--limit', 'abc'],
	['list', '--no-count'],
	['list', '--no-limit'],
	['list', '--count=maybe'],
	['list', '--countBy', 'tag'],
	['list', 'x'],
	['list', '--view', 'rumors', '--tag', 'x'],
	['list', '--count', '--count-by', 'tag'],
	['--db'],
	['--db', '--json'],
	['--db', ''],
	['list', '--db', 'missing.db'],
	['list', '--db', 'missing.db', '--json'],
	['list', '--db', 'note.txt'],
	['add', 'x', '--db', 'note.txt/a/b.db'],
	['add', 'x', '--db', 'note.txt'],
	['add', 'x', '--db', ':memory:'],
	['list', '--db', ':memory:'],
	['add', 'x', '--db', 'deep/er/new.db', '-q'],
	['add'],
	['add', 'a', '--title', 'b'],
	['add', '--title', 'only flag'],
	['add', ''],
	['add', '--', '--dash title'],
	['add', 'x', '--due'],
	['quest', 'create', 'x'],
	['quest', 'revise', '1'],
	['quest', 'revise', '1', '--title', 'New name'],
	['done', '1'],
	['done', '999', '--outcome', 'x'],
	['show', '999'],
	['show', 'd_nope'],
	['show', 'd_nope', '--help'],
	['show', 'repeatable:99'],
	['show'],
	['show', '1', '2'],
	['repeatable', 'nope'],
	['repeatable', 'create'],
	['repeatable', 'revise', '1'],
	['due', '--release', '1'],
	['due', '--release', '1', '--claim', 'a'],
	['search'],
	['search', '"', '--fts'],
	['search', '***'],
	['call', 'nope'],
	['call', 'search_questlog', 'nope'],
	['call', 'search_questlog', '{'],
	['call', 'search_questlog', '[1]'],
	['call', 'search_questlog', 'null'],
	['call', 'search_questlog', '"x"'],
	['call', 'search_questlog', '{}', 'x'],
	['call', 'Search-Questlog', '{"query":"deploy","limit":1}', '--compact'],
	['call', 'search_questlog', '{"query":"\\"","fts":true}'],
	['call', 'search_questlog', '{"query":"","fts":true}'],
	['call', 'inspect_questlog_item', '{"target":{"kind":"quest","id":999}}'],
	['call', 'run_quest', '{"action":"finish"}'],
	['call', 'run_quest', '{"action":"finish","questId":1}'],
	['call', 'shape_work', '{"action":"create_quest"}'],
	['call', 'shape_work', '{"action":"create_quest","quest":{"title":"t"}}'],
	[
		'call',
		'shape_work',
		'{"action":"create_quest","tz":"Bad/Zone","quest":{"title":"t","objective":"o","dueAt":"today"}}',
	],
	[
		'call',
		'shape_work',
		'{"action":"create_quest","quest":{"title":"t","objective":"o","dueAt":5}}',
	],
	['search_questlog', '--query', 'deploy'],
	['search-questlog', '--query', 'deploy', '--limit', '2'],
	['search_questlog', '--nope', '1'],
	['search_questlog', 'x'],
	['search_questlog', '--query'],
	['search_questlog', '--query', 'x', '--fts'],
	['search_questlog', '--query=x', '--fts', 'maybe'],
	['search_questlog', '--query', 'x', '--limit', 'x'],
	['shape_work', '--action', 'create_quest', '--quest', '{"title":"a","objective":"b"}'],
	['shape_work', '--action', 'create_quest', '--quest', '{bad'],
	['tag_work', '--action', 'tag'],
	['hook', 'nope'],
	['hook', 'list'],
	['hook', 'list', '--json'],
	['hook', 'add'],
	['hook', 'add', 'nope'],
	['hook', 'add', 'ftp://x/y'],
	['hook', 'add', 'http://a:b@x/y'],
	['hook', 'add', 'http://x/y', '--events', 'nope'],
	['hook', 'add', 'http://x/y', '--events', 'quest.due,rumor.captured', '--tag', ' '],
	['hook', 'add', 'http://x/y', '--min-gap', '-1'],
	['hook', 'add', 'http://x/y', '--header', 'nope'],
	['hook', 'add', 'http://x/y', '--header', 'Host: x'],
	['hook', 'add', 'http://x/y', '--secret-stdin', '--header-stdin'],
	['hook', 'remove'],
	['hook', 'remove', 'x'],
	['hook', 'remove', '7'],
	['hook', 'test', '7'],
	['hook', 'label'],
	['hook', 'label', ' '],
	['hook', 'label', 'Büro'],
	['hook', 'label', '--json'],
	['hook', 'list', '--db', 'missing.db'],
	['watch', '--interval', '3'],
	['watch', '--interval', 'x'],
	['watch', '--nope'],
];
const withInput = [
	[['call', 'search_questlog', '-'], '{"query":"deploy"}'],
	[['call', 'search_questlog'], '{"query":"deploy"}'],
	[['call', 'search_questlog'], ''],
	[['call', 'review_questlog'], '{"view":"quests.open"}'],
	[['add', 'piped', '--objective', '@-'], 'from\nstdin'],
	[['hook', 'add', 'https://x.example/a?key=1', '--secret-stdin', '--json'], 'shh\r\n'],
	[['hook', 'add', 'https://x.example:443/b', '--secret-stdin', '--tag', 'Work'], 'shh'],
	[['hook', 'add', 'https://x.example/b', '--secret-stdin'], '\n'],
	[['hook', 'add', 'https://x.example/b', '--header-stdin'], 'Bad'],
	[['hook', 'list'], ''],
	[['hook', 'list', '--json'], ''],
	[['tick', '--dry-run'], ''],
	[['hook', 'remove', '1'], ''],
	[['hook', 'remove', '2', '--json'], ''],
];

let total = 0;
let failures = 0;
const statuses = {};
const record = [];
function compare(args, input, env) {
	const a = run(candidate, 'a', args, input, env);
	const b = run(reference, 'b', args, input, env);
	const [out, err] = [scrub(b.stdout, 'b'), scrub(b.stderr, 'b')];
	record.push([clock, args, input ?? '', env ?? {}, { code: b.status, out, err }]);
	statuses[b.status] = (statuses[b.status] ?? 0) + 1;
	total++;
	clock += Math.floor(random() * 4e7);
	for (const key of ['stdout', 'stderr', 'status']) {
		const [left, right] = [a[key], b[key]].map((value, index) =>
			typeof value === 'string' ? scrub(value, index ? 'b' : 'a') : value,
		);
		if (left === right) continue;
		failures++;
		if (failures > 25) return;
		const l = String(left).split('\n');
		const r = String(right).split('\n');
		const at = l.findIndex((line, index) => line !== r[index]);
		console.log(
			`✗ ${JSON.stringify(args)}${input ? ` < ${JSON.stringify(input)}` : ''} [${key}]\n  new: ${JSON.stringify((l[at] ?? '<missing>').slice(0, 400))}\n  old: ${JSON.stringify((r[at] ?? '<missing>').slice(0, 400))}`,
		);
		return;
	}
}
for (const name of ['a', 'b']) {
	mkdirSync(join(root, name));
	writeFileSync(join(root, name, 'note.txt'), 'from a file\nwith two lines');
}
if (commands === 'fixed') {
	for (let n = 0; n < 6; n++) compare(steps[0]());
	compare(tool('capture_rumor', { title: 'A rumor' }));
	for (const args of fixed) compare(args);
	for (const [args, input] of withInput) compare(args, input);
	const env = { GHOSTPAW_OUTPUT: 'json' };
	for (const args of [
		['list'],
		['show', '1'],
		['skill'],
		['tools', '-h'],
		['add', '--', 'y'],
		['hook', 'list'],
		[],
	])
		compare(args, '', env);
	compare(['list'], '', { GHOSTPAW_QUIET: '1' });
	compare(['add', 'x'], '', { GHOSTPAW_QUESTLOG_DB: 'env.db' });
	compare(['add', 'x'], '', { GHOSTPAW_QUESTLOG_DB: 'note.txt/x/y.db' });
	compare(['list'], '', { GHOSTPAW_QUESTLOG_DB: 'note.txt' });
	compare(['list'], '', { GHOSTPAW_QUESTLOG_DB: '' });
} else
	for (let n = 0; n < Number(commands); n++)
		compare([...pick(n < 9 ? steps.slice(0, 1) : steps)(), ...output()]);
for (const problem of differences(
	join(root, 'a/.ghostpaw/questlog.db'),
	join(root, 'b/.ghostpaw/questlog.db'),
)) {
	failures++;
	console.log(`✗ database ${problem}`);
}
rmSync(root, { recursive: true });
const { RECORD } = process.env;
if (RECORD) {
	const sessions = existsSync(RECORD) ? JSON.parse(readFileSync(RECORD, 'utf8')) : [];
	writeFileSync(RECORD, `${JSON.stringify([...sessions, record])}\n`);
}
console.log(`${total} commands, ${failures} differences, exit codes ${JSON.stringify(statuses)}`);
process.exitCode = failures ? 1 : 0;
