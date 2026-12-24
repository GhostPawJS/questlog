import assert from 'node:assert/strict';
import { test } from 'node:test';
import { hooks, read, write } from '@ghostpaw/questlog';
import { selectDue } from '../support/core.ts';
import { createInitializedQuestlogDb } from '../support/db.ts';

const now = 1_790_000_000_000;

test('events at fractions of a millisecond are found once', async () => {
	const db = await createInitializedQuestlogDb();
	for (const at of [now - 1000.123, now - 1 / 3, now - 0.5, now]) {
		write.captureRumor(db, { title: 'Milk is out', now: at });
		const quest = write.createQuest(db, { title: 'Tea', objective: 'brew', dueAt: at, now: at });
		const next = write.createQuest(db, { title: 'Cake', objective: 'eat', now: at });
		write.addUnlock(db, quest.id, next.id, at);
		write.finishQuest(db, quest.id, 'done', at);
		write.createQuest(db, { title: 'Milk', objective: 'buy', dueAt: at, now: at });
	}
	const template = { title: 'Rent', objective: 'pay', rrule: 'FREQ=DAILY;COUNT=2' };
	write.createRepeatableQuest(db, { ...template, anchorAt: now - 2 * 864e5 + 1 / 3 });
	write.spawnDueRepeatableQuests(db, now + 1 / 3);
	const first = await hooks.tickQuestlog(db, { now: now + 1 });
	assert.ok(first.events.length > 12);
	for (let round = 0; round < 3; round++) {
		assert.deepEqual((await hooks.tickQuestlog(db, { now: now + 2 })).events, []);
	}
	db.close();
});

test('occurrences at fractions of a millisecond are claimed once', async () => {
	const db = await createInitializedQuestlogDb();
	const template = { title: 'Rent', objective: 'pay', rrule: 'FREQ=DAILY;COUNT=9' };
	write.createRepeatableQuest(db, { ...template, anchorAt: now - 9 * 864e5 + 1 / 3 });
	write.spawnDueRepeatableQuests(db, now - 3 * 864e5);
	const keys = new Set<string>();
	for (const count of [2, 2, 2, 2, 1, 0]) {
		const { items, hasMore } = selectDue(db, { claim: 'a', limit: 2 }, now);
		assert.equal(items.length, count);
		for (const { key } of items) keys.add(key);
		assert.equal(hasMore, keys.size < 9);
	}
	assert.equal(keys.size, 9);
	db.close();
});

test('monthly occurrences after the first one are whole milliseconds', async () => {
	const db = await createInitializedQuestlogDb();
	const template = { title: 'Rent', objective: 'pay', rrule: 'FREQ=MONTHLY;COUNT=2' };
	const anchorAt = Date.UTC(2026, 0, 31) + 0.5;
	write.createRepeatableQuest(db, { ...template, anchorAt });
	const moments = read.listDueRepeatableQuestAnchors(db, now).map(({ anchorAt }) => anchorAt);
	assert.deepEqual(moments, [anchorAt, Date.UTC(2026, 2, 3)]);
	db.close();
});
