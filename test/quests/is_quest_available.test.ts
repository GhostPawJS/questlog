import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { questDetails } from '../support/core.ts';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { addUnlock, createQuest, finishQuest, planQuestTime, softDeleteQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

const isAvailable = (id: number, now: number) => questDetails(db, [id], now)[0]?.available ?? false;

describe('isQuestAvailable', () => {
	it('is false for deleted or resolved quests', () => {
		const a = createQuest(db, { title: 'A', objective: 'a', now: 1 });
		const del = createQuest(db, { title: 'D', objective: 'd', now: 1 });
		softDeleteQuest(db, del.id, 2);
		const delRow = db.prepare('SELECT * FROM quests WHERE id = ?').get(del.id);
		strictEqual(delRow != null, true);
		strictEqual(isAvailable(del.id, 10), false);

		finishQuest(db, a.id, 'ok', 3);
		strictEqual(isAvailable(a.id, 10), false);
	});

	it('is false until not-before time', () => {
		const q = createQuest(db, { title: 'Later', objective: 'x', now: 1 });
		planQuestTime(db, q.id, { notBeforeAt: 100, now: 2 });
		strictEqual(isAvailable(q.id, 50), false);
		strictEqual(isAvailable(q.id, 100), true);
	});

	it('is false while any prerequisite quest is not successfully resolved', () => {
		const pre = createQuest(db, { title: 'P', objective: 'p', now: 1 });
		const next = createQuest(db, { title: 'N', objective: 'n', now: 1 });
		addUnlock(db, pre.id, next.id, 2);
		strictEqual(isAvailable(next.id, 10), false);
		finishQuest(db, pre.id, 'done', 5);
		strictEqual(isAvailable(next.id, 10), true);
	});
});
