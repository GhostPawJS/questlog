import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listRumors } = read;
const { captureRumor, softDeleteRumor } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('softDeleteRumor', () => {
	it('excludes soft-deleted rumors from default reads', () => {
		const rumor = captureRumor(db, { title: 'Hide me', now: 10 });
		softDeleteRumor(db, rumor.id, 20);
		strictEqual(
			listRumors(db).some((listedRumor) => listedRumor.id === rumor.id),
			false,
		);
	});
});
