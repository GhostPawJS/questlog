// Gives every argument and every field of every npm function and tool all kinds of odd values, and
// compares what is returned and stored with the last TypeScript release:
//   node test/parity/odd_inputs.mjs <built checkout of 0.15.0> [part of a name]
// Each object is also given as a proxy and as an instance that inherits all its fields.
// The new build may refuse more, and then has to leave the data alone. It must not return, change
// or accept anything that the release did not.
import crypto from 'node:crypto';
import { copyFileSync, mkdtempSync, rmSync } from 'node:fs';
import { syncBuiltinESMExports } from 'node:module';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';

const [reference, part = ''] = process.argv.slice(2);
const DAY = 86_400_000;
const NOW = 1.8e12;
Date.now = () => NOW;
// The same random numbers for both, so that ids and the jitter of retries are the same.
let drawn = 0;
crypto.randomBytes = (size) => Buffer.alloc(size, ++drawn % 251);
syncBuiltinESMExports();
const load = (path) => import(pathToFileURL(path).href);
const libraries = [await load(join(reference, 'dist/index.js')), await load('dist/index.js')];
const folder = mkdtempSync(join(tmpdir(), 'questlog-odd-'));

const seeds = libraries.map((library, side) => {
	const path = join(folder, `seed${side}.db`);
	const db = new DatabaseSync(path);
	const { write, hooks } = library;
	const now = NOW - 10 * DAY;
	library.initQuestlogTables(db);
	write.captureRumor(db, { title: 'R1', details: 'dd', now });
	write.captureRumor(db, { title: 'R2', now });
	const line = { title: 'L1', description: 'x', startsAt: now, dueAt: NOW + DAY, sourceRumorId: 1 };
	write.createQuestline(db, { ...line, now });
	write.createQuestline(db, { title: 'L2', now });
	const reward = { kind: 'k', name: 'n', quantity: 1 };
	write.createRepeatableQuest(db, {
		title: 'P1',
		objective: 'o',
		rrule: 'FREQ=DAILY',
		anchorAt: NOW - 2 * DAY,
		dueOffsetSeconds: 60,
		notBeforeOffsetSeconds: 5,
		scheduledStartOffsetSeconds: 1,
		scheduledEndOffsetSeconds: 9,
		estimateSeconds: 7,
		tz: 'Europe/Berlin',
		questlineId: 1,
		tags: ['a'],
		rewards: [reward],
		now,
	});
	const quest = (title, more = {}) =>
		write.createQuest(db, { title, objective: `obj ${title}`, now, ...more });
	quest('Q1', {
		questlineId: 1,
		tags: ['a', 'b'],
		rewards: [{ ...reward, description: 'z' }],
		estimateSeconds: 5,
		notBeforeAt: now,
		dueAt: NOW - DAY,
		scheduledStartAt: now,
		scheduledEndAt: NOW,
		sourceRumorId: 1,
	});
	quest('Q2');
	quest('Q3', { dueAt: NOW + DAY, rewards: [reward] });
	quest('Q4');
	write.startQuest(db, 2, now + 1);
	write.finishQuest(db, 3, 'done', now + 2);
	write.addUnlock(db, 1, 4, now);
	write.addUnlock(db, 2, 1, now);
	hooks.addHook(db, { url: 'http://127.0.0.1:9/x', secret: 's', now, minGap: 0 });
	const id = 'd_0';
	db.prepare(
		`INSERT INTO hook_deliveries(id, target_id, events, status, next_attempt_at)
		VALUES (?, 1, ?, 'failed', ?)`,
	).run(id, JSON.stringify([{ id: 'e_0', type: 'quest.due', questId: 1 }]), now);
	db.close();
	return path;
});

const tables = [
	...['rumors', 'questlines', 'repeatable_quests', 'quests', 'quest_unlocks', 'quest_rewards'],
	...['repeatable_quest_rewards', 'tags', 'quest_tags', 'repeatable_quest_tags', 'hook_targets'],
	...['hook_events', 'hook_assignments', 'hook_deliveries', 'hook_settings', 'due_claims'],
];
const show = (value) =>
	JSON.stringify(value, (_, item) => {
		if (item === undefined) return '(undefined)';
		if (typeof item === 'bigint') return `${item}n`;
		return Number.isNaN(item) ? 'NaN' : item;
	}) ?? 'undefined';
const dump = (db) =>
	tables
		.map((table) => {
			const statement = db.prepare(`SELECT * FROM ${table}`);
			statement.setReadBigInts(true);
			return `${table} ${show(statement.all())}`;
		})
		.join('\n');

async function answer(side, call) {
	const path = join(folder, 'work.db');
	copyFileSync(seeds[side], path);
	const db = new DatabaseSync(path);
	db.exec('PRAGMA journal_mode=MEMORY; PRAGMA synchronous=OFF');
	sent = [];
	const before = `${dump(db)}\nsent []`;
	drawn = 0;
	let isAccepted = true;
	let result;
	try {
		const value = await call(libraries[side], db);
		result = show(value);
		// Tools tell their errors.
		if (value?.ok === false) isAccepted = false;
	} catch (error) {
		isAccepted = false;
		result = String(error);
	}
	const after = `${dump(db)}\nsent ${show(sent)}`;
	const isOpen = db.isTransaction;
	db.close();
	return { isAccepted, result, after, isChanged: before !== after, isOpen };
}

/** Shows where two answers part. */
function tell(name, old, now) {
	const kind = old.isAccepted === now.isAccepted && old.result === now.result ? 'after' : 'result';
	let start = 0;
	while (start < old[kind].length && old[kind][start] === now[kind][start]) start++;
	const cut = ({ isAccepted, isChanged, [kind]: text }) =>
		`${isAccepted ? 'accepted' : 'refused'}${isChanged ? ', changed' : ''}: …${text.slice(Math.max(0, start - 50), start + 110)}`;
	console.log(`${name}\n  old ${cut(old)}\n  new ${cut(now)}`);
}

// What the calls have sent.
let sent = [];

const counts = { same: 0, refused: 0, kept: 0, wrong: 0 };
const wrong = new Map();

// What the types allow must not be refused either.
async function compare(name, call, isValid = false) {
	if (!name.includes(part)) return;
	const old = await answer(0, call);
	const now = await answer(1, call);
	const isSame = old.after === now.after && old.isOpen === now.isOpen;
	if (isSame && old.isAccepted === now.isAccepted && (!old.isAccepted || old.result === now.result))
		counts.same++;
	else if (!now.isAccepted && !now.isChanged && !now.isOpen && !(isValid && old.isAccepted))
		counts[old.isAccepted ? 'refused' : 'kept']++;
	else {
		counts.wrong++;
		const at = name.lastIndexOf('=');
		const values = wrong.get(name.slice(0, at)) ?? [];
		wrong.set(name.slice(0, at), [...values, name.slice(at + 1)]);
		if (part) tell(name, old, now);
	}
}

// Functions, because some can be used only once.
const values = {
	null: () => null,
	undefined: () => undefined,
	0: () => 0,
	'-1': () => -1,
	1.5: () => 1.5,
	"''": () => '',
	"'  '": () => '  ',
	"'1'": () => '1',
	"'abc'": () => 'abc',
	NaN: () => Number.NaN,
	Infinity: () => Number.POSITIVE_INFINITY,
	true: () => true,
	false: () => false,
	'[]': () => [],
	'[1]': () => [1],
	"['a']": () => ['a'],
	'[null]': () => [null],
	'{}': () => ({}),
	'5n': () => 5n,
	'2^53+2': () => 2 ** 53 + 2,
	Date: () => new Date(NOW),
	function: () => () => 1,
	'Set(3)': () => new Set([3]),
	"Set('y')": () => new Set(['y']),
	'generator(3)': () => [3].values(),
	"generator('y')": () => ['y'].values(),
	'{length: 1}': () => ({ length: 1, 0: 'y' }),
	'Map()': () => new Map(),
	hole: () => new Array(1),
};

const views = { proxy: (value) => new Proxy(value, {}), instance: (value) => Object.create(value) };

const copy = (value) => {
	if (Array.isArray(value)) return value.map(copy);
	if (value === null || typeof value !== 'object') return value;
	return Object.fromEntries(Object.entries(value).map(([key, item]) => [key, copy(item)]));
};
const paths = (value) =>
	value === null || typeof value !== 'object'
		? []
		: Object.entries(value).flatMap(([key, item]) => [
				[key],
				...paths(item).map((rest) => [key, ...rest]),
			]);
const changed = (value, path, make) => {
	const root = [copy(value)];
	let place = root;
	for (const key of [0, ...path].slice(0, -1)) place = place[key];
	const last = path.at(-1) ?? 0;
	if (make) place[last] = make();
	else delete place[last];
	return root[0];
};

/** Calls [run] with each argument and each field of it replaced, left out, or as it is. */
async function vary(name, args, optional, run) {
	await compare(`${name} =as it is`, (library, db) => run(library, db, copy(args)), true);
	for (let count = 0; count < args.length; count++)
		await compare(`${name} =${count} arguments`, (library, db) =>
			run(library, db, copy(args).slice(0, count)),
		);
	const last = args.length - 1;
	const known = paths(args);
	const more = optional.filter((key) => !(key in args[last])).map((key) => [last, key]);
	for (const path of [...known, ...more]) {
		if (path.length > 1 && !more.includes(path))
			await compare(`${name} ${path.join('.')} =left out`, (library, db) =>
				run(library, db, changed(args, path)),
			);
		const given = path.reduce((value, key) => value?.[key], args);
		if (given !== null && typeof given === 'object')
			for (const [label, view] of Object.entries(views))
				if (!Array.isArray(given) || label === 'proxy')
					await compare(
						`${name} ${path.join('.')} =${label}`,
						(library, db) =>
							run(
								library,
								db,
								changed(args, path, () => view(copy(given))),
							),
						true,
					);
		// Without a [fetch] of its own, a tick would go to the network.
		const isNetwork = path.at(-1) === 'fetch';
		for (const [label, make] of Object.entries(values))
			if (!(isNetwork && make() == null))
				await compare(`${name} ${path.join('.')} =${label}`, (library, db) =>
					run(library, db, changed(args, path, make)),
				);
	}
}

const reward = { kind: 'k', name: 'n', description: 'd', quantity: 1, now: NOW };
const quest = {
	createdAt: NOW,
	title: 'T',
	objective: 'O',
	questlineId: 1,
	sourceRumorId: 1,
	spawnedByQuestId: 1,
	spawnedFromRepeatableId: 1,
	spawnedForAt: NOW - 3 * DAY,
	estimateSeconds: 1,
	notBeforeAt: NOW,
	dueAt: NOW + 5,
	scheduledStartAt: NOW,
	scheduledEndAt: NOW + 5,
	allDay: true,
	tags: ['a', 'x'],
	rewards: [reward],
	now: NOW,
};
const small = { title: 'T', objective: 'O' };
const repeatable = {
	...small,
	questlineId: 1,
	tz: 'UTC',
	rrule: 'FREQ=DAILY',
	anchorAt: NOW,
	notBeforeOffsetSeconds: 1,
	dueOffsetSeconds: 1,
	scheduledStartOffsetSeconds: 1,
	scheduledEndOffsetSeconds: 2,
	allDay: true,
	estimateSeconds: 1,
	now: NOW,
};
const line = { title: 'T', description: 'd', startsAt: NOW, dueAt: NOW + 1, now: NOW };
const plan = {
	notBeforeAt: NOW,
	dueAt: NOW + 9,
	scheduledStartAt: NOW,
	scheduledEndAt: NOW + 5,
	allDay: true,
	estimateSeconds: 3,
	now: NOW,
};
const filters = { questlineId: 1, tagNames: ['a'], includeDeleted: true };
const followup = { ...small, unlocksParent: true, questlineId: 2, createdAt: NOW, tags: ['q'] };
const rumor = { title: 'T', details: 'd', now: NOW };
const settlement = {
	settledAt: NOW,
	questline: { title: 'T', description: 'd', startsAt: NOW, dueAt: NOW + 1 },
	quests: [{ ...small, questlineId: 2, createdAt: NOW, tags: ['a'], rewards: [reward] }],
};
const fetch = async (url, { headers, body }) => {
	sent.push([url, headers, body]);
	return { status: 200 };
};
const tick = { now: NOW, dryRun: false, timeoutMs: 5, claim: 'c', within: '1d', fetch };
const target = { url: 'http://127.0.0.1/x', tag: 'a', events: ['quest.due'], minGap: 1 };

// Arguments, and the names of further fields of the last one.
const functions = {
	write: [
		['createQuest', [quest]],
		['createQuest', [small], Object.keys(quest)],
		['startQuest', [1, NOW]],
		['finishQuest', [1, 'out', NOW]],
		['abandonQuest', [1, 'out', NOW]],
		['abandonQuestAndSpawnFollowups', [1, 'out', [{ ...followup, rewards: [reward] }], NOW]],
		['logQuestEffort', [1, 5, NOW]],
		['planQuestTime', [1, plan]],
		['planQuestTime', [1, {}], Object.keys(plan)],
		['reviseQuestObjective', [1, 'new', NOW]],
		['softDeleteQuest', [1, NOW]],
		['createQuestline', [{ ...line, sourceRumorId: 1 }]],
		['updateQuestline', [1, { ...line, archivedAt: NOW }]],
		['updateQuestline', [1, {}], [...Object.keys(line), 'archivedAt']],
		['archiveQuestline', [1, NOW]],
		['softDeleteQuestline', [1, NOW]],
		['moveQuestToQuestline', [1, 2, NOW]],
		['detachQuestFromQuestline', [1, NOW]],
		['createRepeatableQuest', [{ ...repeatable, tags: ['a'], rewards: [reward] }]],
		['updateRepeatableQuest', [1, { ...repeatable, archivedAt: NOW }]],
		['updateRepeatableQuest', [1, {}], [...Object.keys(repeatable), 'archivedAt']],
		['archiveRepeatableQuest', [1, NOW]],
		['softDeleteRepeatableQuest', [1, NOW]],
		['spawnDueRepeatableQuests', [NOW]],
		['addQuestReward', [1, reward]],
		['updateQuestReward', [1, reward]],
		['claimQuestReward', [2, NOW]],
		['removeQuestReward', [1, NOW]],
		['replaceRepeatableQuestRewards', [1, [reward], NOW]],
		['captureRumor', [rumor]],
		['updateRumor', [1, rumor]],
		['dismissRumor', [1, NOW]],
		['reopenRumor', [1, NOW]],
		['softDeleteRumor', [1, NOW]],
		['settleRumor', [1, settlement]],
		['settleRumor', [1, {}], Object.keys(settlement)],
		['tagQuest', [1, ['a', 'c'], NOW]],
		['untagQuest', [1, ['a'], NOW]],
		['replaceQuestTags', [1, ['c'], NOW]],
		['replaceRepeatableQuestTags', [1, ['c'], NOW]],
		['addUnlock', [2, 3, NOW]],
		['removeUnlock', [1, 4, NOW]],
		['replaceUnlocks', [4, [1, 2], NOW]],
	],
	read: [
		['getQuestDetail', [1, NOW]],
		['getQuestlineDetail', [1, NOW]],
		['getRumorDetail', [1]],
		['getRumorOutputs', [1]],
		['listRumors', []],
		['listQuestlines', [NOW]],
		['listDueRepeatableQuestAnchors', [NOW]],
		['listDueSoonQuests', [2 * DAY, filters, NOW]],
		['listScheduledForDay', [NOW - DAY, NOW + DAY, filters, NOW]],
		['searchQuestlog', ['obj', { fts: true }]],
		...[
			...['listActiveQuests', 'listAvailableQuests', 'listBlockedQuests', 'listDeferredQuests'],
			...['listInProgressQuests', 'listMissedScheduledQuests', 'listOpenQuests'],
			...['listOverdueQuests', 'listResolvedQuests', 'listScheduledNow'],
		].map((name) => [name, [filters, NOW]]),
	],
	hooks: [
		['addHook', [{ ...target, secret: 's', now: NOW }]],
		['hookLabel', ['name']],
		['listDeliveries', [{ includeDelivered: true, questId: 1 }]],
		['listHooks', []],
		['removeHook', [1]],
		['tickQuestlog', [tick]],
		['tickQuestlog', [{ fetch }], [...Object.keys(tick), 'clock']],
		['testHook', [1, { now: NOW, timeoutMs: 5, fetch }]],
	],
};
const item = (kind, id = 1) => ({ kind, id });
const tools = {
	captureRumor: [rumor],
	due: [
		{ within: '1d', tags: ['a'], limit: 5, claim: 'c' },
		{ claim: 'c', release: '1' },
	],
	inspectQuestlogItem: ['quest', 'questline', 'repeatable_quest', 'rumor'].map((kind) => ({
		target: item(kind),
		detailLevel: 'full',
		now: NOW,
	})),
	manageHooks: [{ action: 'list' }, { action: 'remove', id: 1 }, { action: 'deliveries' }],
	manageRepeatable: [
		{ action: 'archive', repeatableQuestId: 1, archivedAt: NOW },
		{ action: 'create', repeatableQuest: { ...repeatable, tags: ['a'], rewards: [reward] } },
		{ action: 'preview_due', now: NOW },
		{ action: 'spawn_due', now: NOW },
		{ action: 'update', repeatableQuestId: 1, ...repeatable, archivedAt: NOW },
	],
	organizeWork: [
		{ action: 'add_unlock', fromQuestId: 2, toQuestId: 3, now: NOW },
		{ action: 'remove_unlock', fromQuestId: 1, toQuestId: 4, now: NOW },
		{ action: 'replace_unlocks', fromQuestIds: [2], toQuestId: 4, now: NOW },
		{ action: 'archive_questline', questlineId: 1, archivedAt: NOW },
		{ action: 'set_questline_fields', questlineId: 1, ...line, archivedAt: NOW },
	],
	planQuest: [
		{ action: 'revise_title', questId: 1, title: 'T', now: NOW },
		{ action: 'revise_objective', questId: 1, objective: 'T', now: NOW },
		{ action: 'set_time', questId: 1, ...plan },
	],
	retireWork: [
		{ action: 'hide', target: item('quest'), deletedAt: NOW },
		{ action: 'hide', target: item('rumor') },
	],
	reviewQuestlog: [
		...['deliveries', 'questlines', 'quests.active', 'quests.available', 'quests.due_soon'],
		...['quests.duplicates', 'quests.resolved', 'quests.scheduled_for_day', 'quests.overdue'],
		...['repeatables.due_anchors', 'rumors'],
	].map((view) => ({
		view,
		now: NOW,
		...(view === 'quests.active' ? { filters, countBy: 'tag' } : {}),
		...(view === 'quests.scheduled_for_day' ? { filters: { dayAt: NOW } } : {}),
	})),
	rewardWork: [
		{ action: 'add', reward, target: item('quest') },
		{ action: 'claim', claimedAt: NOW, target: item('reward', 2) },
		{ action: 'remove', now: NOW, target: item('reward') },
		{
			action: 'replace_repeatable_template',
			rewards: [reward],
			now: NOW,
			target: item('repeatable_quest'),
		},
		{ action: 'update', reward, target: item('reward') },
	],
	runQuest: [
		{ action: 'start', questId: 1, now: NOW, startedAt: NOW, force: true },
		{ action: 'log_effort', questId: 1, effortSeconds: 4, now: NOW },
		{ action: 'finish', questId: 1, outcome: 'o', now: NOW, resolvedAt: NOW },
		{ action: 'abandon', questId: 1, outcome: 'o', now: NOW, resolvedAt: NOW },
		{
			action: 'abandon_and_spawn_followups',
			questId: 1,
			outcome: 'o',
			followups: [{ ...followup, rewards: [reward] }],
			now: NOW,
		},
	],
	searchQuestlog: [{ query: 'obj', kinds: ['quest'], limit: 3, fts: true, mode: 'browse' }],
	shapeWork: [
		{ action: 'attach_quest_to_questline', questId: 1, questlineId: 2, now: NOW },
		{ action: 'detach_quest_from_questline', questId: 1, now: NOW },
		{ action: 'create_quest', quest, now: NOW },
		{ action: 'create_questline', questline: { ...line, sourceRumorId: 1 }, now: NOW },
		{ action: 'settle_rumor', rumorId: 1, ...settlement },
		{ action: 'dismiss_rumor', rumorId: 1, dismissedAt: NOW, now: NOW },
		{ action: 'reopen_rumor', rumorId: 1, now: NOW },
		{ action: 'update_rumor', rumorId: 1, ...rumor },
	],
	tagWork: ['add', 'remove', 'replace']
		.map((action) => ({ action, tagNames: ['a'], target: item('quest'), now: NOW }))
		.concat({ action: 'replace', tagNames: ['c'], target: item('repeatable_quest'), now: NOW }),
};

for (const [namespace, calls] of Object.entries(functions))
	for (const [name, args, optional = []] of calls)
		await vary(
			`${name}${optional.length ? ' (sparse)' : ''}`,
			args,
			optional,
			(library, db, given) => library[namespace][name](db, ...given),
		);
for (const [name, inputs] of Object.entries(tools))
	for (const input of inputs) {
		// The bare functions of the release answer nothing for an unknown action.
		const label = `${name} ${input.action ?? input.view ?? input.target?.kind ?? ''}`;
		await vary(`${label} tool`, [input], [], (library, db, given) =>
			library.tools[`${name}Tool`].handler(db, ...given),
		);
		if (libraries[0].tools[`${name}ToolHandler`])
			await vary(
				`${label} bare`,
				[input],
				[],
				(library, db, given) => library.tools[`${name}ToolHandler`](db, ...given) ?? { ok: false },
			);
	}
rmSync(folder, { recursive: true });

for (const [name, given] of wrong) console.log(`✗ ${name}: ${given.join(', ')}`);
const total = Object.values(counts).reduce((sum, count) => sum + count);
console.log(
	`${total} calls: ${counts.same} the same, ${counts.refused} now refused, ${counts.kept} refused as before but without loss, ${counts.wrong} wrong`,
);
process.exitCode = counts.wrong ? 1 : 0;
