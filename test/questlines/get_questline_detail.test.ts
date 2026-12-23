import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { getQuestlineDetail } = read;
const { createQuest, createQuestline } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('getQuestlineDetail', () => {
	it('joins questline row with aggregate stats for that chain', () => {
		const ql = createQuestline(db, { title: 'Sprint', now: 1 });
		createQuest(db, { title: 'A', objective: 'a', questlineId: ql.id, now: 2 });
		createQuest(db, { title: 'B', objective: 'b', questlineId: ql.id, now: 3 });
		const d = getQuestlineDetail(db, ql.id, 10);
		strictEqual(d.id, ql.id);
		strictEqual(d.totalQuests, 2);
		strictEqual(d.title, 'Sprint');
	});
});
