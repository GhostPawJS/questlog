import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listResolvedQuests } = read;
const { createQuest, finishQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('listResolvedQuests', () => {
	it('lists quests that have any terminal resolution timestamp', () => {
		const q = createQuest(db, { title: 'X', objective: 'y', now: 1 });
		finishQuest(db, q.id, 'ok', 5);
		const rows = listResolvedQuests(db, {}, 10);
		strictEqual(
			rows.some((r) => r.id === q.id),
			true,
		);
	});
});
