import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { read, write } from '@ghostpaw/questlog';

const rewards = { ...read, ...write };

describe('rewards barrel', () => {
	it('exports reward mutations for quests and repeatables', () => {
		strictEqual(typeof rewards.addQuestReward, 'function');
		strictEqual(typeof rewards.claimQuestReward, 'function');
		strictEqual(typeof rewards.replaceRepeatableQuestRewards, 'function');
	});
});
