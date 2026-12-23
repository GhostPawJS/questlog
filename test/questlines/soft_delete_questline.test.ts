import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { listQuestlines } = read;
const { createQuestline, softDeleteQuestline } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('softDeleteQuestline', () => {
	it('excludes soft-deleted questlines from default reads', () => {
		const questline = createQuestline(db, { title: 'Archive me', now: 10 });
		softDeleteQuestline(db, questline.id, 20);
		strictEqual(
			listQuestlines(db).some((listedQuestline) => listedQuestline.id === questline.id),
			false,
		);
	});
});
