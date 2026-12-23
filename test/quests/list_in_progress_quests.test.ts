import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listInProgressQuests } = read;
const { createQuest, startQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('listInProgressQuests', () => {
	it('includes started quests that are not yet resolved', () => {
		const q = createQuest(db, { title: 'Run', objective: 'r', now: 1 });
		startQuest(db, q.id, 5);
		const rows = listInProgressQuests(db, {}, 10);
		strictEqual(
			rows.some((r) => r.id === q.id && r.state === 'in_progress'),
			true,
		);
	});
});
