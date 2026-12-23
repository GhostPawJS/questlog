import { deepEqual, equal } from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { test } from 'node:test';
import { initQuestlogTables, read, tools, write } from '@ghostpaw/questlog';
import { cliFixture, runCli } from './support/cli.ts';

const size = 20_000;
const list = <T>(make: (index: number) => T) => Array.from({ length: size }, (_, i) => make(i));
const tags = list((i) => `tag${i}`);
const rewards = list((i) => ({ kind: 'xp', name: `reward ${i}`, quantity: 1 }));
const quests = list((i) => ({ title: `Quest ${i}`, objective: 'One of many' }));

function database() {
	const db = new DatabaseSync(':memory:');
	initQuestlogTables(db);
	return db;
}

// What recurses once per element overflows the call stack here.
test('the library takes long lists', () => {
	const db = database();
	const { id } = write.createQuest(db, { title: 'All', objective: 'Everything', tags, rewards });
	const detail = read.getQuestDetail(db, id);
	deepEqual([detail.tagNames.length, detail.rewards.length], [size, size]);
	write.replaceQuestTags(db, id, tags.slice(1));
	write.untagQuest(db, id, tags);
	equal(read.getQuestDetail(db, id).tagNames.length, 0);
	const rumor = write.captureRumor(db, { title: 'Much to do' });
	equal(write.settleRumor(db, rumor.id, { settledAt: Date.now(), quests }).quests.length, size);
	equal(read.listActiveQuests(db).length, size + 1);
	equal(read.searchQuestlog(db, 'many').length, size);
});

test('tools and the command line take long lists', async (t) => {
	const input = { action: 'create_quest', quest: { ...quests[0], tags, rewards } };
	const shaped = tools.getQuestlogToolByName('shape_work')?.handler(database(), input as never);
	equal((shaped as { ok: boolean }).ok, true);
	const kinds = list(() => 'quest');
	const found = tools
		.getQuestlogToolByName('search_questlog')
		?.handler(database(), { query: 'one', kinds } as never);
	equal((found as { ok: boolean }).ok, true);

	const { path } = cliFixture(t);
	const called = await runCli(['call', 'shape_work', '-', '--json', '--db', path], {
		input: JSON.stringify(input),
	});
	equal(called.code, 0, called.err.slice(0, 500));
	const shown = await runCli(['show', '1', '--db', path]);
	equal(shown.code, 0, shown.err.slice(0, 500));
	equal(shown.out.includes('tag19999'), true);
});
