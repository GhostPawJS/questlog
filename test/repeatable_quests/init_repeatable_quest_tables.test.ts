import { strictEqual } from 'node:assert/strict';
import { DatabaseSync } from 'node:sqlite';
import { describe, it } from 'node:test';
import { installSchema } from '../support/core.ts';

describe('installSchema', () => {
	it('is idempotent on a bare connection', () => {
		const db = new DatabaseSync(':memory:');
		installSchema(db);
		installSchema(db);
		strictEqual(
			Number(
				db.prepare("SELECT COUNT(*) AS c FROM sqlite_master WHERE name = 'repeatable_quests'").get()
					?.c ?? 0,
			),
			1,
		);
	});
});
