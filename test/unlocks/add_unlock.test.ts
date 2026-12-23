import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listAvailableQuests, listBlockedQuests } = read;
const { createQuest, finishQuest, addUnlock } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('addUnlock', () => {
	it('makes target quests unavailable until prerequisites succeed', () => {
		const questA = createQuest(db, { title: 'A', objective: 'Do A', now: 10 });
		const questB = createQuest(db, { title: 'B', objective: 'Do B', now: 10 });

		addUnlock(db, questA.id, questB.id, 20);
		strictEqual(
			listAvailableQuests(db).some((quest) => quest.id === questB.id),
			false,
		);
		strictEqual(
			listBlockedQuests(db).some((quest) => quest.id === questB.id),
			true,
		);

		finishQuest(db, questA.id, 'Done', 30);

		strictEqual(
			listAvailableQuests(db).some((quest) => quest.id === questB.id),
			true,
		);
		strictEqual(
			listBlockedQuests(db).some((quest) => quest.id === questB.id),
			false,
		);
	});
});
