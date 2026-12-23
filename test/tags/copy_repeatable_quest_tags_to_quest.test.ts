import { ok, strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { createRepeatableQuest, spawnDueRepeatableQuests } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('copyRepeatableQuestTagsToQuest', () => {
	it('copies active repeatable tag links onto a concrete quest', () => {
		createRepeatableQuest(db, {
			title: 'Daily',
			objective: 'd',
			rrule: 'FREQ=DAILY',
			anchorAt: 1,
			tags: ['habit', 'health'],
			now: 10,
		});
		const [q] = spawnDueRepeatableQuests(db, 30);
		ok(q);
		const rows = db
			.prepare(
				`SELECT t.name
         FROM quest_tags qt
         JOIN tags t ON t.id = qt.tag_id
         WHERE qt.quest_id = ? AND qt.deleted_at IS NULL`,
			)
			.all(q.id) as { name: string }[];
		strictEqual(rows.length, 2);
		strictEqual(new Set(rows.map((r) => r.name)).has('habit'), true);
	});
});
