/** The `write` namespace: every mutation, each in its own transaction. */
import type { QuestlogDb } from './database.ts';
import type { CreateQuestlineInput, Questline, UpdateQuestlineInput } from './questlines.ts';
import type {
	AbandonQuestResult,
	CreateQuestInput,
	FollowupQuestInput,
	PlanQuestTimeInput,
	Quest,
} from './quests.ts';
import type {
	CreateRepeatableQuestInput,
	RepeatableQuest,
	UpdateRepeatableQuestInput,
} from './repeatable_quests.ts';
import type { QuestReward, QuestRewardInput, RepeatableQuestRewardInput } from './rewards.ts';
import type {
	CaptureRumorInput,
	Rumor,
	SettleRumorInput,
	SettleRumorResult,
	UpdateRumorInput,
} from './rumors.ts';

/**
 * Archives a questline without deleting it.
 */
declare function archiveQuestline(
	db: QuestlogDb,
	questlineId: number,
	archivedAt?: number,
): Questline;

/**
 * Creates a new questline.
 */
declare function createQuestline(db: QuestlogDb, input: CreateQuestlineInput): Questline;

/**
 * Detaches a quest from its questline.
 */
declare function detachQuestFromQuestline(db: QuestlogDb, questId: number, now?: number): void;

/**
 * Moves a quest into a questline.
 */
declare function moveQuestToQuestline(
	db: QuestlogDb,
	questId: number,
	questlineId: number,
	now?: number,
): void;

/**
 * Soft-deletes a questline.
 */
declare function softDeleteQuestline(db: QuestlogDb, questlineId: number, deletedAt?: number): void;

/**
 * Updates mutable questline fields.
 */
declare function updateQuestline(
	db: QuestlogDb,
	questlineId: number,
	input: UpdateQuestlineInput,
): Questline;

/**
 * Abandons a quest with terminal outcome text.
 */
declare function abandonQuest(
	db: QuestlogDb,
	questId: number,
	outcome: string,
	resolvedAt?: number,
): Quest;

/**
 * Abandons a quest and atomically creates follow-up quests that point back to it.
 */
declare function abandonQuestAndSpawnFollowups(
	db: QuestlogDb,
	questId: number,
	outcome: string,
	followups: FollowupQuestInput[],
	resolvedAt?: number,
): AbandonQuestResult;

/**
 * Creates a concrete quest commitment.
 */
declare function createQuest(db: QuestlogDb, input: CreateQuestInput): Quest;

/**
 * Resolves a quest successfully.
 */
declare function finishQuest(
	db: QuestlogDb,
	questId: number,
	outcome: string,
	resolvedAt?: number,
): Quest;

/**
 * Adds active effort time to a quest.
 */
declare function logQuestEffort(
	db: QuestlogDb,
	questId: number,
	effortSeconds: number,
	now?: number,
): Quest;

/**
 * Updates a quest's temporal planning fields.
 */
declare function planQuestTime(db: QuestlogDb, questId: number, input: PlanQuestTimeInput): Quest;

/**
 * Revises a quest objective while the quest has not actually started.
 */
declare function reviseQuestObjective(
	db: QuestlogDb,
	questId: number,
	objective: string,
	now?: number,
): Quest;

/**
 * Soft-deletes a quest.
 */
declare function softDeleteQuest(db: QuestlogDb, questId: number, now?: number): void;

/**
 * Marks actual work on a quest as started.
 */
declare function startQuest(db: QuestlogDb, questId: number, startedAt?: number): Quest;

/**
 * Archives a repeatable quest definition.
 */
declare function archiveRepeatableQuest(
	db: QuestlogDb,
	repeatableQuestId: number,
	archivedAt?: number,
): RepeatableQuest;

/**
 * Creates a repeatable quest definition.
 */
declare function createRepeatableQuest(
	db: QuestlogDb,
	input: CreateRepeatableQuestInput,
): RepeatableQuest;

/**
 * Soft-deletes a repeatable quest definition.
 */
declare function softDeleteRepeatableQuest(
	db: QuestlogDb,
	repeatableQuestId: number,
	deletedAt?: number,
): void;

/**
 * Materializes all due repeatable quest anchors into concrete quests.
 */
declare function spawnDueRepeatableQuests(db: QuestlogDb, now: number): Quest[];

/**
 * Updates a repeatable quest definition for future materializations only.
 */
declare function updateRepeatableQuest(
	db: QuestlogDb,
	repeatableQuestId: number,
	input: UpdateRepeatableQuestInput,
): RepeatableQuest;

/**
 * Captures a new rumor for later triage.
 */
declare function captureRumor(db: QuestlogDb, input: CaptureRumorInput): Rumor;

/**
 * Dismisses a rumor without producing downstream artifacts.
 */
declare function dismissRumor(db: QuestlogDb, rumorId: number, dismissedAt?: number): Rumor;

/**
 * Reopens a previously dismissed or settled rumor.
 */
declare function reopenRumor(db: QuestlogDb, rumorId: number, now?: number): Rumor;

/**
 * Canonically settles a rumor into zero or more downstream artifacts.
 */
declare function settleRumor(
	db: QuestlogDb,
	rumorId: number,
	input: SettleRumorInput,
): SettleRumorResult;

/**
 * Soft-deletes a rumor.
 */
declare function softDeleteRumor(db: QuestlogDb, rumorId: number, now?: number): void;

/**
 * Enriches an existing open rumor with a new title and/or details.
 * Advances updatedAt so downstream consumers can detect enrichment.
 * Throws if the rumor is settled, dismissed, or deleted.
 */
declare function updateRumor(db: QuestlogDb, rumorId: number, input: UpdateRumorInput): Rumor;

/**
 * Attaches a reward to a concrete quest.
 */
declare function addQuestReward(
	db: QuestlogDb,
	questId: number,
	input: QuestRewardInput,
): QuestReward;

/**
 * Claims a reward exactly once for a successfully resolved quest.
 */
declare function claimQuestReward(
	db: QuestlogDb,
	rewardId: number,
	claimedAt?: number,
): QuestReward;

/**
 * Soft-deletes an unclaimed reward.
 */
declare function removeQuestReward(db: QuestlogDb, rewardId: number, now?: number): void;

/**
 * Replaces the active reward templates on a repeatable quest definition.
 */
declare function replaceRepeatableQuestRewards(
	db: QuestlogDb,
	repeatableQuestId: number,
	rewards: RepeatableQuestRewardInput[],
	now?: number,
): void;

/**
 * Updates an unclaimed quest reward.
 */
declare function updateQuestReward(
	db: QuestlogDb,
	rewardId: number,
	input: Omit<QuestRewardInput, 'now'> & {
		now?: number;
	},
): QuestReward;

/**
 * Replaces the active tags on a concrete quest.
 */
declare function replaceQuestTags(
	db: QuestlogDb,
	questId: number,
	tagNames: string[],
	now?: number,
): void;

/**
 * Replaces the active tag templates on a repeatable quest definition.
 */
declare function replaceRepeatableQuestTags(
	db: QuestlogDb,
	repeatableQuestId: number,
	tagNames: string[],
	now?: number,
): void;

/**
 * Adds tags to a concrete quest without disturbing existing active tags.
 */
declare function tagQuest(db: QuestlogDb, questId: number, tagNames: string[], now?: number): void;

/**
 * Removes tags from a concrete quest.
 */
declare function untagQuest(
	db: QuestlogDb,
	questId: number,
	tagNames: string[],
	now?: number,
): void;

/**
 * Adds a hard prerequisite relation between two quests.
 */
declare function addUnlock(
	db: QuestlogDb,
	fromQuestId: number,
	toQuestId: number,
	now?: number,
): void;

/**
 * Removes an active unlock relation.
 */
declare function removeUnlock(
	db: QuestlogDb,
	fromQuestId: number,
	toQuestId: number,
	now?: number,
): void;

/**
 * Replaces the active prerequisites for a target quest.
 */
declare function replaceUnlocks(
	db: QuestlogDb,
	toQuestId: number,
	fromQuestIds: number[],
	now?: number,
): void;

export {
	abandonQuest,
	abandonQuestAndSpawnFollowups,
	addQuestReward,
	addUnlock,
	archiveQuestline,
	archiveRepeatableQuest,
	captureRumor,
	claimQuestReward,
	createQuest,
	createQuestline,
	createRepeatableQuest,
	detachQuestFromQuestline,
	dismissRumor,
	finishQuest,
	logQuestEffort,
	moveQuestToQuestline,
	planQuestTime,
	removeQuestReward,
	removeUnlock,
	reopenRumor,
	replaceQuestTags,
	replaceRepeatableQuestRewards,
	replaceRepeatableQuestTags,
	replaceUnlocks,
	reviseQuestObjective,
	settleRumor,
	softDeleteQuest,
	softDeleteQuestline,
	softDeleteRepeatableQuest,
	softDeleteRumor,
	spawnDueRepeatableQuests,
	startQuest,
	tagQuest,
	untagQuest,
	updateQuestReward,
	updateQuestline,
	updateRepeatableQuest,
	updateRumor,
};
