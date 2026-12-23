import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { setFlagsFromString } from 'node:v8';
import { runInNewContext } from 'node:vm';
import { hooks, initQuestlogTables, read, tools, write } from '@ghostpaw/questlog';

setFlagsFromString('--expose-gc');
const collect = runInNewContext('gc') as () => void;
const turn = () => new Promise((resolve) => setTimeout(resolve, 2));

/** A database that counts the statements prepared for it. */
function database() {
	const db = new DatabaseSync(':memory:');
	initQuestlogTables(db);
	const prepare = db.prepare.bind(db);
	const state = { db, prepared: 0 };
	db.prepare = (...args) => {
		state.prepared++;
		return prepare(...args);
	};
	return state;
}

const fill = (db: DatabaseSync) => {
	const quest = write.createQuest(db, {
		title: 'Tea',
		objective: 'Make tea',
		tags: ['home'],
		now: 5,
	});
	write.createQuest(db, { title: 'Cake', objective: 'Bake', dueAt: 50, now: 6 });
	write.captureRumor(db, { title: 'Tea is out', now: 7 });
	write.addQuestReward(db, quest.id, { kind: 'xp', name: 'Points', quantity: 5, now: 8 });
	return quest.id;
};

test('statements of connections in use outlive garbage collection, forgotten connections do not', async () => {
	const counted = database();
	const id = fill(counted.db);
	read.getQuestDetail(counted.db, id);
	const before = counted.prepared;
	for (let call = 0; call < 5; call++) {
		await turn();
		collect();
		read.getQuestDetail(counted.db, id);
	}
	assert.equal(counted.prepared, before);
	counted.db.close();

	let collected = 0;
	const registry = new FinalizationRegistry(() => collected++);
	for (let index = 0; index < 20; index++) {
		const forgotten = new DatabaseSync(':memory:');
		initQuestlogTables(forgotten);
		fill(forgotten);
		registry.register(forgotten, index);
	}
	for (let round = 0; round < 50 && collected < 12; round++) {
		await turn();
		collect();
	}
	assert.ok(collected >= 12, `${collected} of 20`);
});

test('a connection that was closed and opened again works', () => {
	const db = new DatabaseSync(':memory:');
	for (let round = 0; round < 3; round++) {
		initQuestlogTables(db);
		const id = fill(db);
		assert.equal(read.getQuestDetail(db, id).title, 'Tea');
		db.close();
		assert.throws(() => read.getQuestDetail(db, id));
		db.open();
	}
	db.close();
});

test('a stand-in for DatabaseSync that only knows rows as objects gives the same answers', () => {
	const real = new DatabaseSync(':memory:');
	const other = new DatabaseSync(':memory:');
	const prepare = other.prepare.bind(other);
	other.prepare = (...args) => {
		const statement = prepare(...args);
		Object.defineProperty(statement, 'setReturnArrays', { value: undefined });
		return statement;
	};
	const answers = [real, other].map((db) => {
		initQuestlogTables(db);
		const id = fill(db);
		const line = write.createQuestline(db, { title: 'House', now: 9 });
		write.moveQuestToQuestline(db, id, line.id, 10);
		const view = (input: object) =>
			tools.reviewQuestlogToolHandler(db, { now: 60, ...input } as never);
		return [
			read.getQuestDetail(db, id, 60),
			read.listQuestlines(db, 60),
			read.listRumors(db),
			read.searchQuestlog(db, 'tea'),
			view({ view: 'quests.overdue' }),
			view({ view: 'quests.open', countBy: 'tag' }),
			tools.dueTool.handler(db, { within: '1d' }),
		];
	});
	assert.deepEqual(answers[1], answers[0]);
});

test('timers may be numbers, as in browsers', () => {
	const script = `
		let last = 0;
		globalThis.setTimeout = () => ++last;
		globalThis.clearTimeout = () => {};
		const { initQuestlogTables, read, write } = await import(${JSON.stringify(new URL('../dist/index.js', import.meta.url).href)});
		const { DatabaseSync } = await import('node:sqlite');
		const db = new DatabaseSync(':memory:');
		initQuestlogTables(db);
		const quest = write.createQuest(db, { title: 'Tea', objective: 'Make it' });
		write.finishQuest(db, quest.id, 'Hot');
		console.log(read.getQuestDetail(db, quest.id).state, last > 0);`;
	const run = spawnSync(process.execPath, ['--input-type=module', '--eval', script], {
		encoding: 'utf8',
	});
	assert.equal(run.stdout.trim(), 'done true', run.stderr);
});

test('a connection set to big integers still gives numbers', async () => {
	const db = new DatabaseSync(':memory:', { readBigInts: true });
	initQuestlogTables(db);
	const start = Date.now() - 3 * 86_400_000;
	const quest = write.createQuest(db, {
		title: 'Tea',
		objective: 'Buy some',
		dueAt: start,
		tags: ['home'],
		rewards: [{ kind: 'xp', name: 'Points', quantity: 5 }],
	});
	write.createRepeatableQuest(db, {
		title: 'Water',
		objective: 'All plants',
		rrule: 'FREQ=DAILY',
		anchorAt: start,
	});
	assert.equal(write.spawnDueRepeatableQuests(db, Date.now()).length, 4);
	const row = db.prepare('SELECT id FROM quests WHERE id = 1').get() as { id: never };
	assert.equal(typeof row.id, 'bigint');
	assert.equal(read.listActiveQuests(db, { questlineId: row.id }).length, 0);
	hooks.addHook(db, { url: 'https://example.org/wake' });
	const report = await hooks.tickQuestlog(db, {
		fetch: async () => new Response(null, { status: 204 }),
	});
	for (const name of ['review_questlog', 'due']) {
		const input = name === 'due' ? {} : { view: 'quests.open' };
		const answer = tools.getQuestlogToolByName(name)?.handler(db, input as never);
		assert.equal((answer as { ok: boolean }).ok, true);
		assert.ok(JSON.stringify(answer));
	}
	const texts = [report, read.getQuestDetail(db, quest.id), read.searchQuestlog(db, 'tea')];
	for (const value of texts) assert.ok(JSON.stringify(value));
});
