// Compares random sessions of library calls (read, write, hooks), their results, the requests they
// send and the rows they leave, with the last TypeScript release:
//   node test/parity/library.mjs <built checkout of 0.15.0> [seed] [sessions] [calls]
// RECORD=<file> keeps the calls and the answers of the release, for test/recorded_library.test.ts.
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';
import { perform, steady } from './perform.mjs';

const [reference, seed = '1', sessions = '50', calls = '120'] = process.argv.slice(2);
const load = (path) => import(pathToFileURL(path).href);
const libraries = [await load(join(reference, 'dist/index.js')), await load('dist/index.js')];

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
const maybe = (fields, odds = 0.25) =>
	Object.fromEntries(
		Object.entries(fields)
			.filter(() => chance(odds))
			.map(([name, make]) => [name, make()]),
	);

// The clock stands still during a call, at whole seconds, which leaves the jitter of retries apart.
let clock = Date.parse('2026-03-20T08:00:00Z');
Date.now = () => clock;
const HOUR = 3_600_000;
// Clocks such as performance.now have fractions of milliseconds.
const fraction = () => (chance(0.1) ? pick([0.5, 0.123, 1 / 3, 0.700000001]) : 0);
const time = () => clock + int(-480, 480) * HOUR + int(0, 3) * 1000 + fraction();
const words = [
	'Review',
	'release',
	'notes',
	'ship',
	'docs:',
	'Größe',
	'東京',
	'é',
	'a-b',
	'"q"',
	'😀',
	"it's",
];
const title = () =>
	chance(0.02)
		? pick(['', '  ', ' x '])
		: Array.from({ length: int(1, 4) }, () => pick(words)).join(' ');
const clearable = (make) => () => (chance(0.2) ? null : make());
const tags = () =>
	some(3, () => pick(['Work', ' home ', 'Ops', 'deep  focus', 'é', 'zeta', 'a b', '']));
const zone = () =>
	pick([
		'Europe/Berlin',
		'America/Sao_Paulo',
		'Australia/Lord_Howe',
		'America/New_York',
		'UTC',
		'No/Where',
		null,
	]);
const seconds = () => (chance(0.05) ? -600 : int(0, 9) * 600);
const homes = {
	quest: 'quests',
	questline: 'questlines',
	repeatable: 'repeatable_quests',
	rumor: 'rumors',
	reward: 'quest_rewards',
	hook: 'hook_targets',
};
let current;
const idOf = (kind) => () => {
	const live = kind !== 'hook' && chance(0.95) ? 'WHERE deleted_at IS NULL' : '';
	const rows = chance(0.03)
		? []
		: current.prepare(`SELECT id FROM ${homes[kind]} ${live} ORDER BY id DESC LIMIT 12`).all();
	return rows.length ? pick(rows).id : pick([0, -1, 999]);
};
const [questId, lineId, repeatId, rumorId, rewardId, hookId] = [
	'quest',
	'questline',
	'repeatable',
	'rumor',
	'reward',
	'hook',
].map(idOf);
const reward = () => ({
	kind: pick(['xp', 'item', ' ']),
	name: pick(['Gold', 'Potion', '']),
	...maybe({ description: clearable(title), quantity: clearable(() => int(-1, 50)), now: time }),
});
const quest = () => ({
	title: title(),
	objective: title(),
	...maybe(
		{
			createdAt: time,
			now: time,
			questlineId: clearable(lineId),
			sourceRumorId: clearable(rumorId),
			spawnedByQuestId: clearable(questId),
			tags,
			rewards: () => some(2, reward),
			dueAt: clearable(time),
			notBeforeAt: clearable(time),
			scheduledStartAt: clearable(time),
			scheduledEndAt: clearable(time),
			allDay: () => chance(0.5),
			estimateSeconds: clearable(seconds),
		},
		0.2,
	),
});
const questline = () => ({
	title: title(),
	...maybe({
		description: clearable(title),
		now: time,
		dueAt: clearable(time),
		startsAt: clearable(time),
		sourceRumorId: clearable(rumorId),
	}),
});
const rule = () =>
	`FREQ=${pick(['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY', 'HOURLY'])}${pick(['', ';INTERVAL=2', ';INTERVAL=0', ';BYDAY=MO,WE', ';COUNT=3', ';UNTIL=20260401T000000Z'])}`;
const offsets = Object.fromEntries(
	[
		'notBeforeOffsetSeconds',
		'dueOffsetSeconds',
		'scheduledStartOffsetSeconds',
		'scheduledEndOffsetSeconds',
		'estimateSeconds',
	].map((name) => [name, clearable(seconds)]),
);
const times = { archivedAt: clearable(time), now: time };
const filters = () =>
	maybe({ questlineId: lineId, tagNames: tags, includeDeleted: () => chance(0.5) });
const at = () => (chance(0.4) ? [time()] : []);
const lists = [
	'Active',
	'Available',
	'Blocked',
	'Deferred',
	'InProgress',
	'MissedScheduled',
	'Open',
	'Overdue',
	'Resolved',
];

/** Weight, then the namespace, the function and its arguments after the database. */
const makers = [
	[4, () => ['write', 'createQuest', quest()]],
	[2, () => ['write', 'startQuest', questId(), ...at()]],
	[2, () => ['write', 'finishQuest', questId(), title(), ...at()]],
	[1, () => ['write', 'abandonQuest', questId(), title(), ...at()]],
	[
		1,
		() => [
			'write',
			'abandonQuestAndSpawnFollowups',
			questId(),
			title(),
			some(2, () => ({ ...quest(), ...maybe({ unlocksParent: () => chance(0.8) }) })),
			...at(),
		],
	],
	[1, () => ['write', 'logQuestEffort', questId(), int(-1, 5) * 60, ...at()]],
	[
		2,
		() => [
			'write',
			'planQuestTime',
			questId(),
			maybe({
				notBeforeAt: clearable(time),
				dueAt: clearable(time),
				scheduledStartAt: clearable(time),
				scheduledEndAt: clearable(time),
				allDay: () => chance(0.5),
				estimateSeconds: clearable(seconds),
				now: time,
			}),
		],
	],
	[1, () => ['write', 'reviseQuestObjective', questId(), title(), ...at()]],
	[1, () => ['write', 'softDeleteQuest', questId(), ...at()]],
	[2, () => ['write', 'createQuestline', questline()]],
	[
		1,
		() => [
			'write',
			'updateQuestline',
			lineId(),
			maybe({
				title,
				description: clearable(title),
				startsAt: clearable(time),
				dueAt: clearable(time),
				...times,
			}),
		],
	],
	[1, () => ['write', 'archiveQuestline', lineId(), ...at()]],
	[0.3, () => ['write', 'softDeleteQuestline', lineId(), ...at()]],
	[2, () => ['write', 'moveQuestToQuestline', questId(), lineId(), ...at()]],
	[1, () => ['write', 'detachQuestFromQuestline', questId(), ...at()]],
	[
		2,
		() => [
			'write',
			'createRepeatableQuest',
			{
				title: title(),
				objective: title(),
				rrule: rule(),
				anchorAt: time(),
				...maybe({
					questlineId: clearable(lineId),
					tz: zone,
					tags,
					rewards: () => some(2, reward),
					allDay: () => chance(0.5),
					now: time,
					...offsets,
				}),
			},
		],
	],
	[
		1,
		() => [
			'write',
			'updateRepeatableQuest',
			repeatId(),
			maybe({
				title,
				objective: title,
				rrule: rule,
				anchorAt: time,
				tz: zone,
				questlineId: clearable(lineId),
				allDay: () => chance(0.5),
				...times,
				...offsets,
			}),
		],
	],
	[0.5, () => ['write', 'archiveRepeatableQuest', repeatId(), ...at()]],
	[0.3, () => ['write', 'softDeleteRepeatableQuest', repeatId(), ...at()]],
	[1, () => ['write', 'spawnDueRepeatableQuests', time()]],
	[2, () => ['write', 'addQuestReward', questId(), reward()]],
	[1, () => ['write', 'updateQuestReward', rewardId(), reward()]],
	[1, () => ['write', 'claimQuestReward', rewardId(), ...at()]],
	[1, () => ['write', 'removeQuestReward', rewardId(), ...at()]],
	[1, () => ['write', 'replaceRepeatableQuestRewards', repeatId(), some(2, reward), ...at()]],
	[
		2,
		() => [
			'write',
			'captureRumor',
			{ title: title(), ...maybe({ details: clearable(title), now: time }) },
		],
	],
	[1, () => ['write', 'updateRumor', rumorId(), maybe({ title, details: title, now: time }, 0.6)]],
	[1, () => ['write', 'dismissRumor', rumorId(), ...at()]],
	[1, () => ['write', 'reopenRumor', rumorId(), ...at()]],
	[
		1,
		() => [
			'write',
			'settleRumor',
			rumorId(),
			maybe({ questline, quests: () => some(3, quest), settledAt: time }, 0.6),
		],
	],
	[0.3, () => ['write', 'softDeleteRumor', rumorId(), ...at()]],
	[1, () => ['write', 'tagQuest', questId(), tags(), ...at()]],
	[1, () => ['write', 'untagQuest', questId(), tags(), ...at()]],
	[1, () => ['write', 'replaceQuestTags', questId(), tags(), ...at()]],
	[1, () => ['write', 'replaceRepeatableQuestTags', repeatId(), tags(), ...at()]],
	[3, () => ['write', 'addUnlock', questId(), questId(), ...at()]],
	[1, () => ['write', 'removeUnlock', questId(), questId(), ...at()]],
	[1, () => ['write', 'replaceUnlocks', questId(), some(3, questId), ...at()]],
	[3, () => ['read', `list${pick(lists)}Quests`, ...(chance(0.8) ? [filters(), ...at()] : [])]],
	[1, () => ['read', 'listDueSoonQuests', int(0, 20) * 24 * HOUR, filters(), ...at()]],
	[
		1,
		() => [
			'read',
			'listScheduledForDay',
			clock - int(0, 9) * 24 * HOUR,
			clock + int(0, 9) * 24 * HOUR,
			filters(),
			...at(),
		],
	],
	[1, () => ['read', 'listScheduledNow', filters(), ...at()]],
	[1, () => ['read', 'listDueRepeatableQuestAnchors', time()]],
	[1, () => ['read', 'listQuestlines', ...at()]],
	[1, () => ['read', 'listRumors']],
	[1, () => ['read', 'getQuestDetail', questId(), ...at()]],
	[1, () => ['read', 'getQuestlineDetail', lineId(), ...at()]],
	[1, () => ['read', 'getRumorDetail', rumorId()]],
	[1, () => ['read', 'getRumorOutputs', rumorId()]],
	[
		1,
		() => [
			'read',
			'searchQuestlog',
			pick([title(), pick(words), 'rel*', '"release notes"', 'ship OR notes', '']),
			...(chance(0.5) ? [{ fts: chance(0.5) }] : []),
		],
	],
	[
		0.7,
		() => [
			'hooks',
			'addHook',
			{
				url: pick([
					'https://a.example/hook?key=1',
					'http://b.example:8080',
					'ftp://c.example',
					'https://u:p@d.example',
					'nope',
					'https://E.example/ä b',
				]),
				...maybe(
					{
						tag: () => pick(['Work', ' home ', '']),
						events: () => pick([['quest.due'], ['quest.overdue', 'rumor.captured'], ['nope'], []]),
						minGap: () => pick([0, 5, 3600, -1, 1.5]),
						secret: () => pick(['s3cret', ' ']),
						now: time,
					},
					0.3,
				),
			},
		],
	],
	[0.15, () => ['hooks', 'removeHook', hookId()]],
	[0.5, () => ['hooks', 'hookLabel', ...(chance(0.3) ? [pick(['desk', ' ', 'Größe'])] : [])]],
	[1, () => ['hooks', 'listHooks']],
	[
		1,
		() => [
			'hooks',
			'listDeliveries',
			...(chance(0.7) ? [maybe({ includeDelivered: () => true, questId }, 0.4)] : []),
		],
	],
	[
		4,
		() => [
			'hooks',
			'tickQuestlog',
			maybe(
				{
					now: () => clock + int(0, 5) * 1000,
					dryRun: () => true,
					claim: () => pick(['bot', 'cron', ' ', '']),
					within: () => pick(['1h', '7d', 'x']),
					timeoutMs: () => pick([1, 9000]),
				},
				0.2,
			),
		],
	],
	[1, () => ['hooks', 'testHook', hookId(), {}]],
];
const total = makers.reduce((sum, [weight]) => sum + weight, 0);
const draw = () => {
	let left = random() * total;
	for (const [weight, make] of makers) {
		left -= weight;
		if (left < 0) return make();
	}
	return makers[0][1]();
};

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
	'hook_targets',
	'hook_events',
	'hook_assignments',
	'hook_deliveries',
	'hook_settings',
];
const recorded = [];
let compared = 0;
let differences = 0;
const outcomes = {};
for (let session = 0; session < Number(sessions); session++) {
	const databases = libraries.map(({ initQuestlogTables }) => {
		const db = new DatabaseSync(':memory:');
		initQuestlogTables(db);
		return db;
	});
	[current] = databases;
	const history = [];
	const record = [];
	recorded.push(record);
	let differs = false;
	const same = (a, b, what) => {
		compared++;
		if (a === b || differs) return;
		differs = true;
		if (++differences > 8) return;
		let from = 0;
		while (a?.[from] === b?.[from]) from++;
		console.log(
			`session ${session}: ${what}\n  expected …${a?.slice(Math.max(0, from - 100), from + 200)}\n  received …${b?.slice(Math.max(0, from - 100), from + 200)}`,
		);
	};
	for (let call = 0; call < Number(calls) && !differs; call++) {
		clock += pick([0, 1000, 7000, 61_000, 3_607_000, 90_001_000]);
		const [space, name, ...args] = process.env.RECORD ? JSON.parse(JSON.stringify(draw())) : draw();
		const answers = [201, 500, 404, 'TimeoutError', 'AbortError', 'TypeError', 204];
		const plan = Array.from({ length: 6 }, () => (chance(0.6) ? 200 : pick(answers)));
		const results = [];
		for (const [index, library] of libraries.entries()) {
			results.push(await perform(library, databases[index], [space, name, ...args], plan));
		}
		const failed = results[0].startsWith('["') && /Error: /.test(results[0]);
		const key = `${name}${failed ? ' !' : ''}`;
		outcomes[key] = (outcomes[key] ?? 0) + 1;
		history.push(`${name}(${JSON.stringify(args).slice(1, -1)})`);
		// Known defects of 0.15.0: equal tags, and half of a refused set of reward templates.
		if (/UNIQUE constraint failed: (repeatable_)?quest_tags/.test(results[0])) break;
		if (name === 'replaceRepeatableQuestRewards' && results[0].includes('Reward ')) break;
		record.push([clock, [space, name, ...args], plan, results[0]]);
		same(results[0], results[1], history.at(-1).slice(0, 700));
		if (call % 10 === 9 || differs)
			for (const table of tables) {
				const rows = databases.map((db) =>
					db.prepare(`SELECT * FROM ${table} ORDER BY rowid`).all().map(steady),
				);
				if (table.startsWith('hook_')) for (const list of rows) list.sort();
				same(
					rows[0].join('\n'),
					rows[1].join('\n'),
					`${table} after ${history.slice(-10).join('\n').slice(0, 3000)}`,
				);
			}
	}
	for (const db of databases) db.close();
}
if (process.env.RECORD) writeFileSync(process.env.RECORD, `${JSON.stringify(recorded)}\n`);
if (process.env.OUTCOMES) console.log(outcomes);
console.log(`${compared} comparisons in ${sessions} sessions, ${differences} sessions differ`);
process.exitCode = differences ? 1 : 0;
