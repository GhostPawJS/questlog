import { deepEqual, equal, throws } from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { hooks, initQuestlogTables, markers, read, tools, write } from '@ghostpaw/questlog';

const wrong = (value: unknown) => value as never;

function database() {
	const db = new DatabaseSync(':memory:');
	initQuestlogTables(db);
	return db;
}

test('a list with one name in it is not that name', () => {
	const db = database();
	const url = 'https://example.org/wake';
	throws(
		() => hooks.addHook(db, { url, events: wrong([['quest.due']]) }),
		/unknown event quest\.due/,
	);
	deepEqual(hooks.listHooks(db), []);
	equal(markers.deriveRumorMarkerId({ state: wrong(['open']) }), null);
	const id = markers.deriveQuestMarkerId({
		state: wrong(['in_progress']),
		available: false,
		hasUnclaimedReward: false,
		notBeforeAt: null,
		blockerCount: 0,
		now: 1,
	});
	equal(id, null);
	for (const [name, input] of [
		['plan_quest', { action: ['set_time'], questId: 1 }],
		['review_questlog', { view: ['quests.open'] }],
		['search_questlog', { query: 'tea', kinds: [['quest']] }],
	] as const) {
		const answer = tools.getQuestlogToolByName(name)?.handler(db, wrong(input)) as { ok: boolean };
		equal(answer.ok, false, name);
	}
});

test('inputs may be instances whose fields are getters', () => {
	const db = database();
	class Input {
		get title() {
			return 'Water the plants';
		}
		get objective() {
			return 'All of them';
		}
		get tags() {
			return ['home'];
		}
	}
	const quest = write.createQuest(db, new Input());
	deepEqual(read.getQuestDetail(db, quest.id).tagNames, ['home']);
	const rumor = write.captureRumor(db, new Input());
	equal(rumor.title, 'Water the plants');
	// Settling copies the quests, and a copy has none of these fields.
	throws(() => write.settleRumor(db, rumor.id, { settledAt: 1, quests: [new Input()] }), /title/);
	equal(read.getRumorDetail(db, rumor.id).settledAt, null);
});

test('an id that no database has is an answer, not an exception', () => {
	const tool = tools.getQuestlogToolByName('review_questlog');
	const input = { view: 'quests.open', filters: { questlineId: 1e18 } };
	equal((tool?.handler(database(), wrong(input)) as { ok: boolean }).ok, false);
});

test('the label of a database on Windows is the name of its file', (t) => {
	const db = database();
	const path = String.raw`C:\Users\bob\work.v2.db`;
	const prepare = db.prepare.bind(db);
	t.mock.method(db, 'prepare', (sql: string) =>
		prepare(sql.includes('database_list') ? `SELECT '${path}' AS file` : sql),
	);
	const platform = Object.getOwnPropertyDescriptor(process, 'platform') as PropertyDescriptor;
	t.after(() => Object.defineProperty(process, 'platform', platform));
	Object.defineProperty(process, 'platform', { ...platform, value: 'win32' });
	equal(hooks.hookLabel(db), 'work.v2');
	Object.defineProperty(process, 'platform', { ...platform, value: 'linux' });
	equal(hooks.hookLabel(db), String.raw`C:\Users\bob\work.v2`);
});

export type Named = [tools.DueInput, tools.DueItem];
