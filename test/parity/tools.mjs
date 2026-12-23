// Compares random sessions of tool calls, their results and the rows they leave, with the last
// TypeScript release: node test/parity/tools.mjs <built checkout of 0.15.0> [seed] [sessions] [calls]
// With LIBRARY=dist/index.js, the npm package is compared instead of the native engine;
// with BARE=1 too, its handlers that trust their input.
// RECORD=<file> only keeps the calls and the answers of the release, for test/recorded_tools.test.ts.
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';
import { handlerOf } from '../handlers.mjs';

const [reference, seed = '1', sessions = '50', calls = '80'] = process.argv.slice(2);
const { initQuestlogTables, tools } = await import(
	pathToFileURL(join(reference, 'dist/index.js')).href
);
let state = Number(seed) * 2654435761;
const random = () => {
	state = (state + 0x6d2b79f5) | 0;
	let t = Math.imul(state ^ (state >>> 15), 1 | state);
	t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
	return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const int = (low, high) => low + Math.floor(random() * (high - low + 1));
const pick = (list) => list[int(0, list.length - 1)];
const chance = (odds) => random() < odds;
const some = (max, make) => Array.from({ length: int(0, max) }, make);
/** Keeps each optional field only sometimes. */
const maybe = (fields, odds = 0.25) =>
	Object.fromEntries(
		Object.entries(fields)
			.filter(() => chance(odds))
			.map(([name, make]) => [name, make()]),
	);

const HOUR = 3_600_000;
let clock = Date.parse('2026-03-20T08:00:00Z');
if (process.env.RECORD) Date.now = () => clock;
const start = Date.now();
// Results may hold the time of the call, or whole hours from it; no other time lies in this window.
const WINDOW = 1_200_000;
const isNow = (value) => {
	const rest = (((value - start) % HOUR) + HOUR) % HOUR;
	return value > 1e12 && rest < WINDOW;
};
const steady = (value) => {
	if (typeof value === 'number' && isNow(value))
		return `now+${Math.floor((value - start) / HOUR)}h`;
	if (typeof value === 'string')
		return value
			.replace(/e_claim_[0-9a-f]{32}/g, 'e_claim')
			.replace(/(?<!\d)1\d{12}(?!\d)/g, (digits) => steady(Number(digits)))
			.replace(/\d{4}-\d\d-\d\dT[\d:.]+Z/g, (iso) => steady(Date.parse(iso)));
	if (Array.isArray(value)) return value.map(steady);
	if (value && typeof value === 'object')
		return Object.fromEntries(Object.entries(value).map(([name, item]) => [name, steady(item)]));
	return value;
};

const around = (days) => {
	const time =
		start + int(-days * 24, days * 24) * HOUR + pick([0, int(WINDOW + 1000, HOUR - 1000)]);
	return isNow(time) ? time + WINDOW + 5000 : time;
};
const time = () => around(20);
const words = [
	'Review',
	'release',
	'notes',
	'ship',
	'the',
	'docs:',
	'ops:',
	'Größe',
	'東京',
	'fix',
	'bug',
	'é',
	'a-b',
	'"q"',
	'😀',
	"it's",
	'ß',
];
const title = () =>
	chance(0.02)
		? pick(['', '  ', ' x '])
		: Array.from({ length: int(1, 5) }, () => pick(words)).join(' ');
const tag = () =>
	pick([
		'Work',
		'work',
		' home ',
		'Ops',
		'deep  focus',
		'Deep Focus',
		'é',
		'É',
		'zeta',
		'Zeta',
		'a b',
		'ä',
		'',
	]);
const tags = () => some(3, tag);
const calendar = () =>
	pick([
		time,
		time,
		time,
		() => 'today',
		() => 'tomorrow',
		() => 'yesterday',
		() => `${pick(['+', '-'])}${int(0, 40)}${pick(['d', 'h'])}`,
		() => new Date(time()).toISOString(),
		() => new Date(time()).toISOString().slice(0, 10),
		() => new Date(time()).toISOString().slice(0, 16).replace('T', ' '),
		() =>
			`${new Date(time()).toISOString().slice(0, 19)}${pick(['+02:00', '.1234567Z', '-05:30', '', 'Z', '+25:00'])}`,
		() => `${String(int(1, 32)).padStart(2, '0')}.${String(int(1, 13)).padStart(2, '0')}.2026`,
		() =>
			pick([
				'2026-02-30',
				'soon',
				'',
				' today ',
				5,
				1e11,
				'1700000000',
				String(time()),
				'+99999999999d',
				null,
			]),
	])();
const zone = () =>
	pick([
		'Europe/Berlin',
		'Europe/Berlin',
		'America/Sao_Paulo',
		'Australia/Lord_Howe',
		'America/New_York',
		'Pacific/Apia',
		'UTC',
		'Asia/Kolkata',
		'No/Where',
		'',
		'+05:30',
	]);
const reward = () => ({
	kind: pick(['xp', 'item', ' ']),
	name: pick(['Gold', 'Potion', '']),
	...maybe({ description: title, quantity: () => int(-1, 50) }),
});
const seconds = () => (chance(0.05) ? -600 : int(0, 9) * 600);
const quest = () => ({
	title: title(),
	objective: title(),
	...maybe({
		createdAt: () => (chance(0.1) ? 5 : time()),
		now: time,
		questlineId: lineId,
		tags,
		rewards: () => some(2, reward),
		dueAt: calendar,
		notBeforeAt: time,
		scheduledStartAt: calendar,
		scheduledEndAt: calendar,
		allDay: () => chance(0.5),
		estimateSeconds: seconds,
	}),
});
const questline = () => ({
	title: title(),
	...maybe({ description: title, now: time, dueAt: calendar, startsAt: time }),
});
const rule = () =>
	`FREQ=${pick(['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY', 'DAILY', 'WEEKLY', 'MONTHLY', 'HOURLY'])}${pick(['', ';INTERVAL=2', ';INTERVAL=0', ';BYDAY=MO,WE', ';COUNT=3', ';UNTIL=20270101T000000Z'])}`;
const offsets = {
	notBeforeOffsetSeconds: seconds,
	dueOffsetSeconds: seconds,
	scheduledStartOffsetSeconds: seconds,
	scheduledEndOffsetSeconds: seconds,
	allDay: () => chance(0.5),
	estimateSeconds: seconds,
};
const repeatable = () => ({
	title: title(),
	objective: title(),
	rrule: rule(),
	anchorAt: time(),
	...maybe({
		questlineId: lineId,
		tz: () => pick([zone(), null]),
		tags,
		rewards: () => some(2, reward),
		now: time,
		...offsets,
	}),
});
const homes = {
	quest: 'quests',
	questline: 'questlines',
	repeatable_quest: 'repeatable_quests',
	rumor: 'rumors',
	reward: 'quest_rewards',
};
let current;
/** Mostly something that is there, sometimes hidden already, rarely nothing. */
const idOf = (kind) => () => {
	const live = chance(0.9) ? 'WHERE deleted_at IS NULL' : '';
	const rows = chance(0.04)
		? []
		: current.prepare(`SELECT id FROM ${homes[kind]} ${live} ORDER BY id DESC LIMIT 12`).all();
	return rows.length ? pick(rows).id : pick([0, -1, 999]);
};
const questId = idOf('quest');
const lineId = idOf('questline');
const repeatId = idOf('repeatable_quest');
const rumorId = idOf('rumor');
const target = (kinds, kind = pick(kinds)) => ({ kind, id: idOf(kind)() });
const all = ['quest', 'questline', 'repeatable_quest', 'rumor'];
const views = tools.reviewQuestlogTool.inputSchema.properties.view.enum;

const makers = {
	capture_rumor: () => ({ title: title(), ...maybe({ details: title, now: time }) }),
	shape_work: () => ({
		...maybe({ now: time, tz: zone }, 0.15),
		...pick([
			() => ({ action: 'create_quest', quest: quest() }),
			() => ({ action: 'create_quest', quest: quest() }),
			() => ({ action: 'create_questline', questline: questline() }),
			() => ({ action: 'attach_quest_to_questline', questId: questId(), questlineId: lineId() }),
			() => ({ action: 'detach_quest_from_questline', questId: questId() }),
			() => ({ action: 'dismiss_rumor', rumorId: rumorId(), ...maybe({ dismissedAt: time }) }),
			() => ({ action: 'reopen_rumor', rumorId: rumorId() }),
			() => ({
				action: 'settle_rumor',
				rumorId: rumorId(),
				...maybe({ questline, quests: () => some(3, quest), settledAt: time }, 0.6),
			}),
			() => ({
				action: 'update_rumor',
				rumorId: rumorId(),
				...maybe({ title, details: title }, 0.6),
			}),
		])(),
	}),
	plan_quest: () => ({
		questId: questId(),
		...maybe({ now: time, tz: zone }, 0.15),
		...pick([
			() => ({ action: 'revise_title', title: title() }),
			() => ({ action: 'revise_objective', objective: title() }),
			() => ({
				action: 'set_time',
				...maybe({
					notBeforeAt: time,
					dueAt: calendar,
					scheduledStartAt: calendar,
					scheduledEndAt: calendar,
					allDay: () => chance(0.5),
					estimateSeconds: seconds,
				}),
			}),
		])(),
	}),
	run_quest: () => ({
		questId: questId(),
		...maybe({ now: time }),
		...pick([
			() => ({ action: 'start', ...maybe({ startedAt: time, force: () => chance(0.7) }) }),
			() => ({ action: 'log_effort', effortSeconds: seconds() }),
			() => ({
				action: 'finish',
				...maybe({ outcome: title }, 0.9),
				...maybe({ resolvedAt: time }),
			}),
			() => ({ action: 'abandon', ...maybe({ outcome: title }, 0.9) }),
			() => ({
				action: 'abandon_and_spawn_followups',
				outcome: title(),
				followups: some(2, () => ({
					title: title(),
					objective: title(),
					...maybe({ tags, dueAt: time, unlocksParent: () => true, questlineId: lineId }),
				})),
			}),
		])(),
	}),
	organize_work: () => ({
		...maybe({ now: time, tz: zone }, 0.15),
		...pick([
			() => ({ action: 'add_unlock', fromQuestId: questId(), toQuestId: questId() }),
			() => ({ action: 'add_unlock', fromQuestId: questId(), toQuestId: questId() }),
			() => ({ action: 'remove_unlock', fromQuestId: questId(), toQuestId: questId() }),
			() => ({ action: 'replace_unlocks', fromQuestIds: some(3, questId), toQuestId: questId() }),
			() => ({
				action: 'archive_questline',
				questlineId: lineId(),
				...maybe({ archivedAt: time }),
			}),
			() => ({
				action: 'set_questline_fields',
				questlineId: lineId(),
				...maybe({ title, description: title, startsAt: time, dueAt: calendar, archivedAt: time }),
			}),
		])(),
	}),
	manage_repeatable: () => ({
		...pick([
			() => ({ action: 'create', repeatableQuest: repeatable() }),
			() => ({ action: 'create', repeatableQuest: repeatable() }),
			() => ({ action: 'preview_due', ...maybe({ now: time }) }),
			() => ({ action: 'spawn_due', ...maybe({ now: time }) }),
			() => ({ action: 'archive', repeatableQuestId: repeatId(), ...maybe({ archivedAt: time }) }),
			() => ({
				action: 'update',
				repeatableQuestId: repeatId(),
				...maybe(
					{
						title,
						objective: title,
						rrule: rule,
						anchorAt: time,
						tz: () => pick([zone(), null]),
						questlineId: lineId,
						archivedAt: time,
						now: time,
						...offsets,
					},
					0.2,
				),
			}),
			() => ({ action: 'revise', repeatableQuestId: repeatId(), tz: pick([zone(), null]) }),
		])(),
	}),
	tag_work: () => ({
		action: pick(['add', 'remove', 'replace']),
		target: target(['quest', 'quest', 'repeatable_quest']),
		tagNames: tags(),
		...maybe({ now: time }),
	}),
	reward_work: () =>
		pick([
			() => ({ action: 'add', target: target(['quest']), reward: reward() }),
			() => ({ action: 'update', target: target(['reward']), reward: reward() }),
			() => ({ action: 'remove', target: target(['reward']), ...maybe({ now: time }) }),
			() => ({ action: 'claim', target: target(['reward']), ...maybe({ claimedAt: time }) }),
			() => ({
				action: 'replace_repeatable_template',
				target: target(['repeatable_quest']),
				rewards: some(2, reward),
			}),
		])(),
	retire_work: () => ({ action: 'hide', target: target(all), ...maybe({ deletedAt: time }) }),
	due: () =>
		maybe({
			within: () => pick(['0m', '15m', '2h', '7d', '30d', 'x']),
			tags,
			limit: () => pick([1, 2, 5, 1000, 0, 2000]),
			claim: () => pick(['bot', 'cron', ' ']),
			release: () => pick([String(questId()), `quest:${questId()}`, 'x', `occurrence:1:${time()}`]),
		}),
	search_questlog: () => ({
		query: pick([
			title,
			() => pick(words),
			() => pick(['rel*', '"release notes"', 'ship OR fix', 'title:ship', '"', 'AND', '(', '']),
		])(),
		...maybe({
			fts: () => chance(0.6),
			limit: () => int(0, 5),
			kinds: () => pick([['quest'], ['rumor'], ['quest', 'rumor'], []]),
			mode: () => pick(['browse', 'identify_one']),
		}),
	}),
	review_questlog: () => ({
		view: pick(views),
		...maybe({
			now: time,
			countBy: () => pick(['tag', 'prefix']),
			filters: () =>
				maybe(
					{ questlineId: lineId, tagNames: tags, includeDeleted: () => chance(0.5), dayAt: time },
					0.35,
				),
		}),
	}),
	inspect_questlog_item: () => ({
		target: target(all),
		...maybe({ detailLevel: () => pick(['compact', 'full']), now: time }, 0.5),
	}),
	manage_hooks: () =>
		pick([
			() => ({ action: 'list' }),
			() => ({ action: 'deliveries' }),
			() => ({ action: 'remove', ...maybe({ id: () => int(-1, 3) }, 0.8) }),
			() => ({ action: 'tick', dry_run: true }),
			() => ({
				action: 'tick',
				...maybe({ claim: () => pick(['bot', 'cron']), within: () => pick(['1h', '7d']) }),
			}),
		])(),
};
/** Now and then an input that no schema allows. */
const spoil = (input) => {
	const names = Object.keys(input);
	if (names.length === 0) return input;
	const name = pick(names);
	return pick([
		() => Object.fromEntries(Object.entries(input).filter(([key]) => key !== name)),
		() => ({ ...input, [name]: pick([null, 1.5, 'x', [], {}, true, [1, 'a'], { kind: 'x' }]) }),
		() =>
			input[name] && typeof input[name] === 'object' && !Array.isArray(input[name])
				? { ...input, [name]: spoil(input[name]) }
				: input,
	])();
};
const names = Object.keys(makers);
const weighted = [
	...names,
	'shape_work',
	'shape_work',
	'shape_work',
	'manage_repeatable',
	'run_quest',
	'capture_rumor',
	'organize_work',
];

const folder = mkdtempSync(join(tmpdir(), 'questlog-parity-'));
const tables = [
	'quests',
	'questlines',
	'rumors',
	'repeatable_quests',
	'tags',
	'quest_tags',
	'repeatable_quest_tags',
	'quest_rewards',
	'repeatable_quest_rewards',
	'quest_unlocks',
	'due_claims',
	'hook_events',
];
const rows = (db) =>
	tables.map((name) => {
		const found = steady(
			db
				.prepare(`SELECT * FROM ${name} ORDER BY rowid`)
				.all()
				.map((row) => ({ ...row })),
		);
		// Events of one moment and those of claims have ids that no two runs share.
		return (
			name === 'hook_events'
				? found.map((row) => JSON.stringify(row)).sort()
				: found.map((row) => JSON.stringify(row))
		).join();
	});
const library = process.env.LIBRARY;
const [program, ...given] = library
	? [process.execPath, '--no-warnings', 'test/calls.mjs', library]
	: ['_build/default/test/calls.exe'];
let compared = 0;
let differences = 0;
let defects = 0;
const outcomes = {};
const recorded = [];
for (let session = 0; session < Number(sessions); session++) {
	const db = new DatabaseSync(':memory:');
	initQuestlogTables(db);
	current = db;
	const lines = [];
	const expected = [];
	for (let call = 0; call < Number(calls); call++) {
		const name = pick(weighted);
		let input = makers[name]();
		if (chance(0.06) && !process.env.BARE) input = spoil(input);
		input = JSON.parse(JSON.stringify(input));
		lines.push(`${name}\t${JSON.stringify(input)}`);
		let answer;
		try {
			clock += 1000;
			for (const start = Date.now(); !process.env.RECORD && Date.now() === start; );
			const result = await handlerOf(tools, name)(db, input);
			answer = JSON.stringify(result);
			const key = `${name} ${result.outcome}${result.error ? ` ${result.error.code}` : ''}`;
			outcomes[key] = (outcomes[key] ?? 0) + 1;
			if (result.error?.code === 'system_error')
				outcomes[result.error.message] = (outcomes[result.error.message] ?? 0) + 1;
		} catch (error) {
			answer = `!${error.message}`;
		}
		expected.push(answer);
	}
	if (process.env.RECORD) {
		recorded.push(lines.map((line, index) => [...line.split('\t'), expected[index]]));
		continue;
	}
	const file = join(folder, `${session}.db`);
	const run = spawnSync(program, [...given, file], {
		input: `${lines.join('\n')}\n`,
		encoding: 'utf8',
		maxBuffer: 1 << 30,
	});
	const received = run.stdout.split('\n');
	let differs = false;
	const same = (a, b, what) => {
		compared++;
		if (a === b || differs) return;
		differs = true;
		differences++;
		if (differences > 12) return;
		let at = 0;
		while (a[at] === b?.[at]) at++;
		console.log(
			`session ${session}: ${what.slice(0, 600)}\n  expected …${a.slice(Math.max(0, at - 100), at + 200)}\n  received …${b?.slice(Math.max(0, at - 100), at + 200)}`,
		);
	};
	// 0.15.0 fails on equal tags, keeps half of a refused set of reward templates, and lets the
	// database or a later check complain about values of the wrong type.
	const isDefect = (line, answer, call) =>
		/UNIQUE constraint failed: (repeatable_)?quest_tags|cannot be bound/.test(line) ||
		(call.includes('"replace_repeatable_template"') && line.includes('"Reward ')) ||
		(line.startsWith('{"ok":false') &&
			/: expected (a|an) (number|string|value|integer)/.test(answer));
	// Events of the same moment are in the order of their ids, which hold the time of the call.
	const sortEvents = (answer) => {
		answer.data?.events?.sort((a, b) => (JSON.stringify(a) < JSON.stringify(b) ? -1 : 1));
		return answer;
	};
	const text = (line) =>
		line?.startsWith('{')
			? JSON.stringify(sortEvents(steady(JSON.parse(line))))
			: steady(line ?? '');
	for (const [index, line] of expected.entries()) {
		if (isDefect(line, received[index] ?? '', lines[index])) {
			defects++;
			differs = true;
		}
		same(text(line), text(received[index]), lines[index]);
	}
	const other = new DatabaseSync(file);
	const stored = rows(other);
	for (const [index, table] of rows(db).entries()) same(table, stored[index], tables[index]);
	other.close();
	db.close();
}
rmSync(folder, { recursive: true });
if (process.env.RECORD) writeFileSync(process.env.RECORD, `${JSON.stringify(recorded)}\n`);
if (process.env.OUTCOMES) console.log(outcomes);
console.log(
	`${compared} comparisons in ${sessions} sessions, ${differences} sessions differ, ${defects} calls met a known defect of 0.15.0`,
);
process.exitCode = differences ? 1 : 0;
