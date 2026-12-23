import { strictEqual, throws } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const {
	getQuestDetail,
	listDeferredQuests,
	listDueSoonQuests,
	listMissedScheduledQuests,
	listScheduledForDay,
} = read;
const { createQuest, planQuestTime, reviseQuestObjective, startQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('reviseQuestObjective / planQuestTime / list reads / startQuest', () => {
	it('freezes objectives after actual start and supports read models', () => {
		const quest = createQuest(db, {
			title: 'Attend conference',
			objective: 'Attend the conference session',
			scheduledStartAt: 1000,
			scheduledEndAt: 2000,
			now: 10,
		});

		const revised = reviseQuestObjective(db, quest.id, 'Attend the keynote session', 20);
		strictEqual(revised.objective, 'Attend the keynote session');

		const planned = planQuestTime(db, quest.id, {
			notBeforeAt: 900,
			dueAt: 2500,
			estimateSeconds: 1800,
			now: 30,
		});
		strictEqual(planned.notBeforeAt, 900);
		strictEqual(planned.estimateSeconds, 1800);

		const detail = getQuestDetail(db, quest.id, 100);
		strictEqual(detail.state, 'open');
		strictEqual(detail.available, false);

		strictEqual(listDeferredQuests(db, {}, 100).length, 1);
		strictEqual(listDueSoonQuests(db, 3000, {}, 100).length, 1);
		strictEqual(listScheduledForDay(db, 0, 3000).length, 1);
		strictEqual(listMissedScheduledQuests(db, {}, 3000).length, 1);

		startQuest(db, quest.id, 1000);
		throws(
			() => reviseQuestObjective(db, quest.id, 'Too late'),
			/cannot change after the quest has actually started/,
		);
	});
});
