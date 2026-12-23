import type { QuestlogDb } from './database.ts';

/**
 * A generic reward attached to a concrete quest.
 */
interface QuestReward {
	id: number;
	questId: number;
	kind: string;
	name: string;
	description: string | null;
	quantity: number | null;
	createdAt: number;
	claimedAt: number | null;
	deletedAt: number | null;
}

/**
 * A reward template attached to a repeatable quest and copied into spawned quests.
 */
interface RepeatableQuestReward {
	id: number;
	repeatableQuestId: number;
	kind: string;
	name: string;
	description: string | null;
	quantity: number | null;
	createdAt: number;
	deletedAt: number | null;
}

/**
 * Input for attaching a reward to a concrete quest.
 */
interface QuestRewardInput {
	kind: string;
	name: string;
	description?: string | null;
	quantity?: number | null;
	now?: number;
}

/**
 * Input for attaching a reward template to a repeatable quest.
 */
interface RepeatableQuestRewardInput {
	kind: string;
	name: string;
	description?: string | null;
	quantity?: number | null;
	now?: number;
}

/**
 * Loads a single active quest reward or throws.
 */
declare function getQuestRewardOrThrow(db: QuestlogDb, rewardId: number): QuestReward;

export { getQuestRewardOrThrow };
export type { QuestReward, QuestRewardInput, RepeatableQuestReward, RepeatableQuestRewardInput };
