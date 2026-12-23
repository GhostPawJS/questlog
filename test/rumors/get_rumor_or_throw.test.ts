import { strictEqual, throws } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { getRumorOrThrow } from '../support/core.ts';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { captureRumor, softDeleteRumor } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('getRumorOrThrow', () => {
	it('returns the rumor when present', () => {
		const r = captureRumor(db, { title: 'Tip', now: 1 });
		const got = getRumorOrThrow(db, r.id);
		strictEqual(got.title, 'Tip');
	});

	it('throws when missing or soft-deleted', () => {
		throws(() => getRumorOrThrow(db, 404), /Rumor 404 was not found/);
		const r = captureRumor(db, { title: 'Gone', now: 1 });
		softDeleteRumor(db, r.id, 2);
		throws(() => getRumorOrThrow(db, r.id), new RegExp(`Rumor ${r.id} was not found`));
	});
});
