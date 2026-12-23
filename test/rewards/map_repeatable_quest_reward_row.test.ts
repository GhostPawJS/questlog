import { deepStrictEqual } from 'node:assert/strict';
import { it } from 'node:test';
import { write } from '@ghostpaw/questlog';
import { openInitializedDb } from '../support/db.ts';

it('ties reward templates to their repeatable quest', () => {
	const db = openInitializedDb();
	const template = { title: 'T', objective: 'O', rrule: 'FREQ=DAILY', anchorAt: 1, now: 1 };
	write.createRepeatableQuest(db, template);
	const { id } = write.createRepeatableQuest(db, {
		...template,
		rewards: [{ kind: 'xp', name: 'Streak', quantity: 5 }],
	});
	deepStrictEqual(
		{ ...db.prepare('SELECT * FROM repeatable_quest_rewards').get() },
		{
			id: 1,
			repeatable_quest_id: id,
			kind: 'xp',
			name: 'Streak',
			description: null,
			quantity: 5,
			created_at: 1,
			deleted_at: null,
		},
	);
});
