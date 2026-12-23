import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { archiveQuestline, createQuestline } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('archiveQuestline', () => {
	it('sets archived_at while keeping the questline readable', () => {
		const ql = createQuestline(db, { title: 'Season', now: 1 });
		const archived = archiveQuestline(db, ql.id, 99);
		strictEqual(archived.archivedAt, 99);
		strictEqual(archived.id, ql.id);
	});
});
