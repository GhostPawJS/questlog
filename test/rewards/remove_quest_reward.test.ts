import { throws } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { createQuest, finishQuest, addQuestReward, claimQuestReward, removeQuestReward } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('removeQuestReward', () => {
	it('does not remove claimed rewards', () => {
		const quest = createQuest(db, { title: 'Quest', objective: 'Do it', now: 10 });
		const reward = addQuestReward(db, quest.id, { kind: 'xp', name: 'XP', quantity: 5, now: 20 });
		finishQuest(db, quest.id, 'Done.', 30);
		claimQuestReward(db, reward.id, 40);
		throws(() => removeQuestReward(db, reward.id, 50), /Claimed rewards cannot be removed/);
	});
});
