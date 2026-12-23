import { strictEqual, throws } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { getQuestDetail } = read;
const { createQuest, finishQuest, addQuestReward, claimQuestReward } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('claimQuestReward', () => {
	it('sets claimed_at only when the quest is successfully resolved', () => {
		const q = createQuest(db, { title: 'Q', objective: 'o', now: 1 });
		const rw = addQuestReward(db, q.id, { kind: 'xp', name: 'X', quantity: 1, now: 2 });
		throws(() => claimQuestReward(db, rw.id, 3), /successfully resolved/);
		finishQuest(db, q.id, 'done', 4);
		strictEqual(getQuestDetail(db, q.id).markerId, 'progress.complete');
		const claimed = claimQuestReward(db, rw.id, 5);
		strictEqual(claimed.claimedAt, 5);
		strictEqual(getQuestDetail(db, q.id).markerId, null);
		throws(() => claimQuestReward(db, rw.id, 6), /already been claimed/);
	});
});
