import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listOverdueQuests } = read;
const { createQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('listOverdueQuests', () => {
	it('includes unresolved quests whose effective due is strictly before now', () => {
		createQuest(db, { title: 'Late', objective: 'l', dueAt: 100, now: 1 });
		const rows = listOverdueQuests(db, {}, 200);
		strictEqual(rows.length >= 1, true);
		strictEqual(
			rows.some((q) => q.title === 'Late'),
			true,
		);
	});
});
