import assert from 'node:assert/strict';
import { test } from 'node:test';
import { hooks } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { addHook, listHooks } = hooks;

test('lists redacted targets with scope and filters, never secrets', async () => {
	const db = await createInitializedQuestlogDb();
	try {
		addHook(db, {
			url: 'https://example.org/wake?private=value#fragment',
			secret: 'sentinel',
			tag: 'Work',
			events: ['quest.due'],
			now: 1,
		});
		// Legacy targets still need credential redaction.
		db.prepare('UPDATE hook_targets SET url = ?').run(
			'https://user:password@example.org/wake?private=value#fragment',
		);
		const targets = listHooks(db);
		assert.equal(targets[0]?.url, 'https://example.org/wake');
		assert.equal(targets[0]?.tag, 'work');
		assert.deepEqual(targets[0]?.events, ['quest.due']);
		assert.ok(!JSON.stringify(targets).includes('sentinel'));
	} finally {
		db.close();
	}
});
