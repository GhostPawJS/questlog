import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { captureRumor, dismissRumor, reopenRumor } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('reopenRumor', () => {
	it('clears dismissal and settlement timestamps', () => {
		const r = captureRumor(db, { title: 'R', now: 1 });
		dismissRumor(db, r.id, 6);
		const next = reopenRumor(db, r.id, 20);
		strictEqual(next.settledAt, null);
		strictEqual(next.dismissedAt, null);
	});
});
