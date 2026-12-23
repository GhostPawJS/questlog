import { strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { write } from '@ghostpaw/questlog';
import { replaceActiveQuestTags } from '../support/core.ts';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { createQuest, untagQuest } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('untagQuest', () => {
	it('removes tags case-insensitively by the provided names', () => {
		const q = createQuest(db, { title: 'Q', objective: 'o', now: 1 });
		replaceActiveQuestTags(db, q.id, ['Alpha', 'Beta'], 2);
		untagQuest(db, q.id, ['alpha'], 3);
		const names = db
			.prepare(
				`SELECT t.name
         FROM quest_tags qt
         JOIN tags t ON t.id = qt.tag_id
         WHERE qt.quest_id = ? AND qt.deleted_at IS NULL`,
			)
			.all(q.id) as { name: string }[];
		strictEqual(names.length, 1);
		strictEqual(names[0]?.name, 'Beta');
	});
});
