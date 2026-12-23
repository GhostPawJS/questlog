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

describe('copyRepeatableQuestRewardsToQuest', () => {
	it('materializes active repeatable reward rows onto a concrete quest', () => {
		createRepeatableQuest(db, {
			title: 'Daily',
			objective: 'd',
			rrule: 'FREQ=DAILY',
			anchorAt: 1,
			rewards: [{ kind: 'badge', name: 'Streak', quantity: 1 }],
			now: 10,
		});
		const [q] = spawnDueRepeatableQuests(db, 30);
		ok(q);
		const rows = db
			.prepare('SELECT kind, name FROM quest_rewards WHERE quest_id = ? AND deleted_at IS NULL')
			.all(q.id) as { kind: string; name: string }[];
		strictEqual(rows.length, 1);
		strictEqual(rows[0]?.kind, 'badge');
		strictEqual(rows[0]?.name, 'Streak');
	});
});
