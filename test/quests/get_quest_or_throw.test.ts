import { strictEqual, throws } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { getQuestOrThrow } from '../support/core.ts';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { createQuest, softDeleteQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('getQuestOrThrow', () => {
	it('returns the live quest row mapped into the domain', () => {
		const q = createQuest(db, { title: 'A', objective: 'B', now: 1 });
		const got = getQuestOrThrow(db, q.id);
		strictEqual(got.id, q.id);
		strictEqual(got.title, 'A');
	});

	it('throws when the id does not exist', () => {
		throws(() => getQuestOrThrow(db, 9_999_999), /Quest 9999999 was not found/);
	});

	it('does not return soft-deleted quests (same as missing)', () => {
		const q = createQuest(db, { title: 'X', objective: 'Y', now: 1 });
		softDeleteQuest(db, q.id, 2);
		throws(() => getQuestOrThrow(db, q.id), new RegExp(`Quest ${q.id} was not found`));
	});
});
