import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { abandonQuest, createQuest, finishQuest, logQuestEffort, startQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('logQuestEffort / finishQuest / abandonQuest', () => {
	it('logs effort and resolves quests', () => {
		const quest = createQuest(db, {
			title: 'Workout',
			objective: 'Do the strength session',
			now: 10,
		});
		startQuest(db, quest.id, 20);
		const withEffort = logQuestEffort(db, quest.id, 900, 30);
		strictEqual(withEffort.effortSeconds, 900);

		const done = finishQuest(db, quest.id, 'Completed the full session.', 40);
		strictEqual(done.success, true);
		strictEqual(done.outcome, 'Completed the full session.');

		const abandoned = createQuest(db, {
			title: 'Blocked task',
			objective: 'Ship blocked work',
			now: 50,
		});
		const result = abandonQuest(db, abandoned.id, 'Dependency did not arrive.', 60);
		strictEqual(result.success, false);
		strictEqual(result.outcome, 'Dependency did not arrive.');
	});
});
