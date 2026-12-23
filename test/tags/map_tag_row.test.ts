import { deepStrictEqual } from 'node:assert/strict';
import { it } from 'node:test';
import { write } from '@ghostpaw/questlog';
import { openInitializedDb } from '../support/db.ts';

it('tags keep the display name and the normalized key as separate fields', () => {
	const db = openInitializedDb();
	write.createQuest(db, { title: 'T', objective: 'O', tags: ['Deep Work'], now: 5 });
	deepStrictEqual(
		{ ...db.prepare('SELECT * FROM tags').get() },
		{ id: 1, name: 'Deep Work', normalized_name: 'deep work', created_at: 5, deleted_at: null },
	);
});
