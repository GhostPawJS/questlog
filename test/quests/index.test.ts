import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { read, write } from '@ghostpaw/questlog';

const quests = { ...read, ...write };

describe('quests barrel', () => {
	it('exports core quest lifecycle entrypoints', () => {
		strictEqual(typeof quests.createQuest, 'function');
		strictEqual(typeof quests.startQuest, 'function');
		strictEqual(typeof quests.finishQuest, 'function');
		strictEqual(typeof quests.listAvailableQuests, 'function');
	});
});
