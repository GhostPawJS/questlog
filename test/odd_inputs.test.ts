import { deepEqual, equal, rejects, throws } from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { hooks, initQuestlogTables, read, tools, write } from '@ghostpaw/questlog';

// `node test/parity/odd_inputs.mjs` compares many more of these with release 0.15.0.

const odd = (value: unknown) => value as never;
const DAY = 86_400_000;
// Long past, so that whoever takes the real time instead finds more to do.
const NOW = 1.7e12;
const fetch = odd(async () => {
	throw new Error('nothing may be sent');
});

/** Quests 1 to 4, where 1 and 2 block 4 and 1 has a tag and a questline, and a rumor. */
function database() {
	const db = new DatabaseSync(':memory:');
	initQuestlogTables(db);
	const now = NOW - 10 * DAY;
	write.createQuestline(db, { title: 'Home', now });
	for (const title of ['Tea', 'Milk', 'Bread', 'Breakfast'])
		write.createQuest(db, { title, objective: title, now });
	write.moveQuestToQuestline(db, 1, 1, now);
	write.tagQuest(db, 1, ['a'], now);
	write.replaceUnlocks(db, 4, [1, 2], now);
	write.captureRumor(db, { title: 'Out of jam', now });
	write.createRepeatableQuest(db, {
		title: 'Dishes',
		objective: 'All',
		rrule: 'FREQ=DAILY',
		anchorAt: now,
		tz: 'Europe/Berlin',
		tags: ['a'],
		rewards: [{ kind: 'xp', name: 'Ten' }],
		now,
	});
	return db;
}

const stored = (db: DatabaseSync) => {
	const tables = db.prepare("SELECT name FROM sqlite_master WHERE type = 'table'").all();
	return tables.map(({ name }) => db.prepare(`SELECT * FROM "${name}"`).all());
};

/** Has all of them fail without a trace. */
function refuses(calls: ((db: DatabaseSync) => unknown)[]) {
	const db = database();
	const before = stored(db);
	for (const call of calls) {
		throws(() => call(db), Error, String(call));
		deepEqual(stored(db), before, String(call));
		equal(db.isTransaction, false);
	}
}

const quest = { title: 'Jam', objective: 'Buy' };
const daily = { ...quest, rrule: 'FREQ=DAILY', anchorAt: NOW };

test('what is no list is refused and does not pass for an empty one', () => {
	const values = ['work', 1, true, {}, { length: 1 }];
	refuses(
		values.flatMap((value) => [
			(db) => write.replaceUnlocks(db, 4, odd(value)),
			(db) => write.tagQuest(db, 1, odd(value)),
			(db) => write.untagQuest(db, 1, odd(value)),
			(db) => write.replaceQuestTags(db, 1, odd(value)),
			(db) => write.replaceRepeatableQuestTags(db, 1, odd(value)),
			(db) => write.replaceRepeatableQuestRewards(db, 1, odd(value)),
			(db) => write.abandonQuestAndSpawnFollowups(db, 1, 'Out', odd(value)),
			(db) => write.settleRumor(db, 1, { settledAt: NOW, quests: odd(value) }),
			(db) => write.createQuest(db, { ...quest, tags: odd(value) }),
			(db) => write.createQuest(db, { ...quest, rewards: odd(value) }),
			(db) => write.createRepeatableQuest(db, { ...daily, tags: odd(value) }),
			(db) => write.createRepeatableQuest(db, { ...daily, rewards: odd(value) }),
			(db) => read.listOpenQuests(db, { tagNames: odd(value) }),
			(db) => read.listDueSoonQuests(db, DAY, { tagNames: odd(value) }),
		]),
	);
	refuses([
		(db) => write.replaceUnlocks(db, 4, odd('')),
		(db) => write.replaceRepeatableQuestRewards(db, 1, odd('')),
		(db) => write.tagQuest(db, 1, odd('')),
		(db) => write.tagQuest(db, 1, odd(null)),
		(db) => write.abandonQuestAndSpawnFollowups(db, 1, 'Out', odd(undefined)),
		(db) => write.abandonQuestAndSpawnFollowups(db, 1, 'Out', odd(quest)),
		(db) => write.untagQuest(db, 1, odd(undefined)),
		(db) => write.untagQuest(db, 1, odd(new Set(['a']))),
		(db) => write.replaceQuestTags(db, 1, odd(null)),
		(db) => write.replaceRepeatableQuestTags(db, 1, odd(undefined)),
		(db) => write.replaceRepeatableQuestRewards(db, 1, odd(undefined)),
		(db) => write.moveQuestToQuestline(db, 1, odd(undefined)),
		(db) => write.settleRumor(db, 1, odd(undefined)),
		(db) => write.updateRepeatableQuest(db, 1, odd(null)),
		(db) => write.updateQuestline(db, 1, odd(null)),
		(db) => write.planQuestTime(db, 1, odd(undefined)),
		(db) => write.createQuest(db, { ...quest, createdAt: odd(null) }),
		(db) => read.listOpenQuests(db, odd(null)),
		(db) => read.searchQuestlog(db, 'tea', odd(null)),
	]);
});

test('some lists may be any iterable, which is read once', () => {
	const db = database();
	write.replaceUnlocks(db, 4, odd(new Set([3])));
	deepEqual(read.getQuestDetail(db, 4).unlockedByQuestIds, [3]);
	let reads = 0;
	const names = function* () {
		reads++;
		yield 'b';
		// Read while nothing is being written yet.
		equal(db.isTransaction, false);
		yield 'c';
	};
	write.tagQuest(db, 1, odd({ [Symbol.iterator]: names }));
	deepEqual(read.getQuestDetail(db, 1).tagNames, ['a', 'b', 'c']);
	equal(reads, 1);
	write.replaceRepeatableQuestRewards(db, 1, odd([{ kind: 'xp', name: 'Two' }].values()));
	const [spawned] = write.spawnDueRepeatableQuests(db, NOW);
	deepEqual(
		read.getQuestDetail(db, spawned?.id ?? 0).rewards.map(({ name }) => name),
		['Two'],
	);
	write.replaceUnlocks(db, 4, odd(new Map()));
	deepEqual(read.getQuestDetail(db, 4).unlockedByQuestIds, []);
	write.replaceUnlocks(db, 4, [3]);
	write.replaceUnlocks(db, 4, odd(undefined));
	deepEqual(read.getQuestDetail(db, 4).unlockedByQuestIds, []);
});

test('what stands for no list or no questline still does', () => {
	const db = database();
	for (const none of [null, undefined, false, '', []])
		equal(write.createQuest(db, { ...quest, tags: odd(none), rewards: odd(none) }).title, 'Jam');
	for (const none of [null, undefined, false, 0, '']) {
		const rumor = write.captureRumor(db, { title: 'Out of jam', now: NOW });
		const input = { settledAt: NOW, questline: odd(none), quests: [quest] };
		const settled = write.settleRumor(db, rumor.id, input);
		equal(settled.questline, null);
		equal(settled.quests.length, 1);
	}
	equal(read.listOpenQuests(db, { tagNames: odd('') }).length > 4, true);
});

test('repeatable quests are due only up to a time that is given', () => {
	const db = database();
	const before = stored(db);
	for (const now of [undefined, null, 0]) {
		deepEqual(read.listDueRepeatableQuestAnchors(db, odd(now)), []);
		deepEqual(write.spawnDueRepeatableQuests(db, odd(now)), []);
	}
	throws(() => write.spawnDueRepeatableQuests(db, odd('tomorrow')), /expected a time/);
	deepEqual(stored(db), before);
	equal(read.listDueRepeatableQuestAnchors(db, NOW).length, 11);
});

test('null is not the current time for those who look', () => {
	const db = database();
	write.planQuestTime(db, 1, { dueAt: NOW - DAY });
	equal(read.listOverdueQuests(db, {}, NOW).length, 1);
	equal(read.listOverdueQuests(db, {}, odd(null)).length, 0);
	equal(read.getQuestlineDetail(db, 1, NOW).overdueQuests, 1);
	for (const now of [null, Number.NaN])
		equal(read.getQuestlineDetail(db, 1, odd(now)).overdueQuests, 0);
});

test('hooks do not take null for what is not asked for', async () => {
	const db = database();
	const url = 'https://example.org/wake';
	throws(() => hooks.addHook(db, { url, tag: odd(null) }));
	throws(() => hooks.addHook(db, { url, events: odd('quest.due') }));
	deepEqual(hooks.listHooks(db), []);
	hooks.addHook(db, { url, now: NOW - 9 * DAY });
	const before = stored(db);
	for (const options of [{ claim: null }, { claim: 'c', within: null }, { claim: 1 }])
		await rejects(
			hooks.tickQuestlog(db, odd({ now: NOW, fetch, ...options })),
			/expected a string/,
		);
	await rejects(hooks.tickQuestlog(db, odd(null)));
	throws(() => hooks.listDeliveries(db, odd(null)));
	deepEqual(stored(db), before);
});

test('tools refuse what is no list and what is no data', () => {
	const db = database();
	const before = stored(db);
	const target = { kind: 'quest', id: 1 };
	const inputs: [string, unknown][] = [
		['manage_repeatable', { action: 'create', repeatableQuest: { ...daily, tags: 'work' } }],
		['manage_repeatable', { action: 'create', repeatableQuest: { ...daily, rewards: 'work' } }],
		['organize_work', { action: 'replace_unlocks', toQuestId: 4, fromQuestIds: 'work' }],
		['organize_work', { action: 'replace_unlocks', toQuestId: 4, fromQuestIds: false }],
		['tag_work', { action: 'replace', target, tagNames: 'work' }],
		['tag_work', { action: 'replace', target }],
		['shape_work', { action: 'create_quest', quest: { ...quest, tags: 'work' } }],
		['shape_work', { action: 'create_quest', quest: { ...quest, allDay: () => true } }],
		['shape_work', { action: 'create_quest', quest: { ...quest, estimateSeconds: 5n } }],
		['shape_work', { action: 'settle_rumor', rumorId: 1, quests: 'work' }],
		['run_quest', { action: 'abandon_and_spawn_followups', questId: 1, followups: quest }],
		['reward_work', { action: 'replace_repeatable_template', rewards: 'work', target }],
	];
	type Handler = (db: DatabaseSync, input: never) => unknown;
	const bare = new Map<string, Handler>([
		['manage_repeatable', tools.manageRepeatableToolHandler],
		['organize_work', tools.organizeWorkToolHandler],
		['tag_work', tools.tagWorkToolHandler],
		['shape_work', tools.shapeWorkToolHandler],
		['run_quest', tools.runQuestToolHandler],
		['reward_work', tools.rewardWorkToolHandler],
	]);
	for (const [name, input] of inputs) {
		const label = `${name} ${JSON.stringify(input, (_, value) => (typeof value === 'bigint' ? 'big' : value))}`;
		const handlers = [bare.get(name), tools.getQuestlogToolByName(name)?.handler as Handler];
		for (const handler of handlers) {
			let isOk: boolean | undefined;
			try {
				isOk = (handler?.(db, odd(input)) as { ok: boolean }).ok;
			} catch {
				isOk = false;
			}
			equal(isOk, false, label);
			deepEqual(stored(db), before, label);
		}
	}
});

test('proxies are as good as what they stand for', () => {
	const db = database();
	const input = new Proxy({ title: 'Bread', details: 'none' }, {});
	equal((tools.captureRumorTool.handler(db, input) as { ok: boolean }).ok, true);
	const tags = { action: 'add', target: { kind: 'quest', id: 1 }, tagNames: new Proxy(['z'], {}) };
	equal((tools.tagWorkToolHandler(db, odd(tags)) as { ok: boolean }).ok, true);
	deepEqual(read.getQuestDetail(db, 1).tagNames, ['a', 'z']);
	// These read calendar times from a copy, as they always did, and say so.
	const plan = new Proxy({ action: 'revise_title', questId: 1, title: 'Tea' }, {});
	equal((tools.planQuestTool.handler(db, odd(plan)) as { ok: boolean }).ok, false);
});

test('what follow-ups and settlements inherit does not count', () => {
	const db = database();
	class Item {
		title = 'Own';
		objective = 'Own';
		get dueAt() {
			return NOW;
		}
		get tags() {
			return ['inherited'];
		}
	}
	const settled = write.settleRumor(db, 1, {
		settledAt: NOW,
		questline: new Item(),
		quests: [new Item()],
	});
	const { followupQuests } = write.abandonQuestAndSpawnFollowups(db, 1, 'Out', [new Item()], NOW);
	equal(settled.questline?.dueAt, null);
	for (const { id } of [...settled.quests, ...followupQuests]) {
		const { dueAt, tagNames } = read.getQuestDetail(db, id);
		deepEqual([dueAt, tagNames], [null, []]);
	}
});

test('watching needs a plain interval, and somebody to tell', async () => {
	const db = database();
	hooks.addHook(db, { url: 'https://example.org/wake', now: NOW - 9 * DAY });
	const before = stored(db);
	const signal = AbortSignal.timeout(50);
	await rejects(hooks.watchQuestlog(db, { interval: odd(10n), signal, fetch }));
	await hooks.watchQuestlog(db, { interval: 5, signal, fetch });
	deepEqual(stored(db), before);
});

test('watching looks for the listener before each tick', async () => {
	const db = database();
	const controller = new AbortController();
	let told = 0;
	const options = {
		interval: 5,
		signal: AbortSignal.any([controller.signal, AbortSignal.timeout(3000)]),
		fetch,
		onTick: odd(() => {
			told++;
			controller.abort();
		}),
		clock: () => {
			options.onTick = odd(undefined);
			return NOW;
		},
	};
	await hooks.watchQuestlog(db, options);
	equal(told, 1);
});

test('tools answer a big integer with invalid input', async () => {
	const db = database();
	const before = stored(db);
	const own = tools.defineQuestlogTool({
		...tools.captureRumorTool,
		name: 'own',
		inputSchema: { type: 'object', properties: {} },
	});
	const answers = [
		tools.captureRumorToolHandler(db, odd({ title: 'Big', now: 5n })),
		tools.captureRumorTool.handler(db, odd({ title: 'Big', now: 5n })),
		tools.runQuestTool.handler(db, odd({ action: 5n, questId: 1 })),
		tools.dueTool.handler(db, odd({ limit: 5n })),
		tools.planQuestToolHandler(db, odd({ action: 'set_time', questId: 1, dueAt: 5n })),
		tools.manageHooksTool.handler(db, odd({ action: 'remove', id: 1n })),
		own.handler(db, odd({ title: 'Big', now: 5n })),
	];
	const kinds = answers.map((answer) => answer instanceof Promise);
	deepEqual(kinds, [false, false, false, false, false, true, false]);
	for (const answer of await Promise.all(answers)) {
		const { ok, error } = answer as { ok: boolean; error?: { code: string } };
		deepEqual([ok, error?.code], [false, 'invalid_input']);
	}
	deepEqual(stored(db), before);
});

test('the status of an answer is stored as it is, and there has to be an answer', async () => {
	const db = database();
	const { id } = hooks.addHook(db, { url: 'https://example.org/wake', now: NOW });
	const answering = (response: unknown) => ({ now: NOW, fetch: odd(async () => response) });
	equal((await hooks.testHook(db, id, answering({ status: 1e12 }))).delivered, false);
	equal(hooks.listDeliveries(db)[0]?.httpStatus, 1e12);
	equal((await hooks.testHook(db, id, answering({ status: null }))).delivered, false);
	// In the order of their next attempts, which chance has a part in.
	const kept = hooks.listDeliveries(db).map(({ httpStatus }) => httpStatus);
	deepEqual(new Set(kept), new Set([1e12, null]));
	await rejects(hooks.testHook(db, id, answering({})), /expected fetch to give a response/);
	await rejects(hooks.testHook(db, id, { now: NOW, fetch, timeoutMs: odd(5n) }), /timeoutMs/);
});

test('bare tools take odd choices as 0.15.0 did', () => {
	const db = database();
	const target = (kind: string) => ({ target: { kind, id: 1 }, detailLevel: 'brief' });
	const inspect = (kind: string) =>
		tools.inspectQuestlogItemToolHandler(db, odd(target(kind))) as {
			ok: boolean;
			data?: { detailLevel: string };
		};
	equal(inspect('rumor').data?.detailLevel, 'brief');
	equal(inspect('rumour').ok, false);
	const review = { view: 'quests.open', countBy: '', now: NOW };
	const { data } = tools.reviewQuestlogToolHandler(db, odd(review)) as {
		data?: { items: unknown[]; counts?: unknown };
	};
	deepEqual([data?.items.length, data?.counts], [4, undefined]);
	const settle = { action: 'settle_rumor', rumorId: 1, questline: false, quests: [quest] };
	equal((tools.shapeWorkToolHandler(db, odd(settle)) as { ok: boolean }).ok, true);
	equal(read.listQuestlines(db, NOW).length, 1);
});

test('a search answers bad syntax, and hands on any other error as it is', () => {
	const db = database();
	const search = (query: string) => tools.searchQuestlogToolHandler(db, { query, fts: true });
	for (const query of ['*', '"', 'AND']) equal(search(query).ok, false);
	db.close();
	throws(() => search('tea'), { name: 'Error', message: 'database is not open' });
});

test('numbers that could not be read back are not written, but amounts may be large', () => {
	const db = database();
	const huge = 1e16;
	throws(() => write.logQuestEffort(db, 1, huge, NOW), /too large/);
	write.logQuestEffort(db, 2, Number.MAX_SAFE_INTEGER, NOW);
	const long = stored(db);
	throws(() => write.logQuestEffort(db, 2, Number.MAX_SAFE_INTEGER, NOW), /too large/);
	deepEqual(stored(db), long);
	throws(() => write.tagQuest(db, 1, ['late'], huge), /too large/);
	throws(() => write.captureRumor(db, { title: 'Late', now: huge }), /too large/);
	deepEqual(stored(db), long);
	const reward = write.addQuestReward(db, 1, { kind: 'xp', name: 'Points', quantity: huge });
	equal(reward.quantity, huge);
});
