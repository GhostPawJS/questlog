import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { read, write } from '@ghostpaw/questlog';

const questlines = { ...read, ...write };

describe('questlines barrel', () => {
	it('exports core questline operations', () => {
		strictEqual(typeof questlines.createQuestline, 'function');
		strictEqual(typeof questlines.listQuestlines, 'function');
		strictEqual(typeof questlines.getQuestlineDetail, 'function');
		strictEqual(typeof questlines.archiveQuestline, 'function');
	});
});
