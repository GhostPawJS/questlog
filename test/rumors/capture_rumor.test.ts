import { strictEqual, throws } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { captureRumor, dismissRumor, reopenRumor } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('captureRumor / dismissRumor / reopenRumor', () => {
	it('captures, dismisses, and reopens a rumor', () => {
		const rumor = captureRumor(db, {
			title: 'Refactor auth',
			details: 'Maybe after launch',
			now: 10,
		});
		strictEqual(rumor.title, 'Refactor auth');
		strictEqual(rumor.dismissedAt, null);
		strictEqual(rumor.markerId, 'attention.available');

		const dismissed = dismissRumor(db, rumor.id, 20);
		strictEqual(dismissed.dismissedAt, 20);
		strictEqual(dismissed.markerId, null);

		const reopened = reopenRumor(db, rumor.id, 30);
		strictEqual(reopened.dismissedAt, null);
		strictEqual(reopened.settledAt, null);
		strictEqual(reopened.markerId, 'attention.available');
	});

	it('rejects empty rumor titles', () => {
		throws(() => captureRumor(db, { title: '   ' }), /Rumor title must not be empty/);
	});
});
