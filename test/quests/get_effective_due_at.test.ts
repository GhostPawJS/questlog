import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { createQuestline, createQuest } = write;
const { getQuestDetail } = read;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('getEffectiveDueAt', () => {
	it('prefers the quest own due when set', () => {
		const ql = createQuestline(db, { title: 'L', dueAt: 999, now: 1 });
		const q = createQuest(db, {
			title: 'Q',
			objective: 'O',
			questlineId: ql.id,
			dueAt: 50,
			now: 2,
		});
		strictEqual(getQuestDetail(db, q.id).effectiveDueAt, 50);
	});

	it('inherits questline due when the quest has none', () => {
		const ql = createQuestline(db, { title: 'L', dueAt: 777, now: 1 });
		const q = createQuest(db, {
			title: 'Q',
			objective: 'O',
			questlineId: ql.id,
			now: 2,
		});
		strictEqual(getQuestDetail(db, q.id).effectiveDueAt, 777);
	});

	it('returns null when neither quest nor questline supplies a due', () => {
		const q = createQuest(db, { title: 'Q', objective: 'O', now: 1 });
		strictEqual(getQuestDetail(db, q.id).effectiveDueAt, null);
	});
});
