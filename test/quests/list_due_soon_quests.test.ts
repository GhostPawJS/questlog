import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listDueSoonQuests } = read;
const { createQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('listDueSoonQuests', () => {
	it('includes unresolved quests due within [now, now+horizon]', () => {
		const now = 1_000;
		createQuest(db, { title: 'Soon', objective: 's', dueAt: now + 500, now });
		const rows = listDueSoonQuests(db, 600, {}, now);
		strictEqual(
			rows.some((q) => q.title === 'Soon'),
			true,
		);
	});
});
