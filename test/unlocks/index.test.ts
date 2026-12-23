import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { read, write } from '@ghostpaw/questlog';

const unlocks = { ...read, ...write };

describe('unlocks barrel', () => {
	it('exports graph edge operations', () => {
		strictEqual(typeof unlocks.addUnlock, 'function');
		strictEqual(typeof unlocks.removeUnlock, 'function');
		strictEqual(typeof unlocks.replaceUnlocks, 'function');
	});
});
