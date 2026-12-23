/** @ghostpaw/questlog: a local task and calendar model on SQLite. */
import type { QuestlogDb } from './database.ts';

/** Creates the full standalone questlog schema. */
declare function initQuestlogTables(db: QuestlogDb): void;

export { initQuestlogTables };
export type { QuestlogDb };
export type { DueInput, DueItem } from './due.ts';
export * as hooks from './hooks.ts';
export type { MarkerDefinition, MarkerId } from './markers.ts';
export * as markers from './markers.ts';
export type * from './questlines.ts';
export type * from './quests.ts';
export type {
	getQuestDetail,
	getQuestlineDetail,
	getRumorDetail,
	getRumorOutputs,
	listActiveQuests,
	listAvailableQuests,
	listBlockedQuests,
	listDeferredQuests,
	listDueRepeatableQuestAnchors,
	listDueSoonQuests,
	listInProgressQuests,
	listMissedScheduledQuests,
	listOpenQuests,
	listOverdueQuests,
	listQuestlines,
	listResolvedQuests,
	listRumors,
	listScheduledForDay,
	listScheduledNow,
} from './read.ts';
export * as read from './read.ts';
export type * from './repeatable_quests.ts';
export type * from './rewards.ts';
export type * from './rumors.ts';
export type { QuestlogSearchResult } from './search.ts';
export type * from './skills/index.ts';
export * as skills from './skills/index.ts';
export type { QuestlogSoul, QuestlogSoulTrait } from './soul.ts';
export * as soul from './soul.ts';
export type * from './tags.ts';
export type * from './tools/index.ts';
export * as tools from './tools/index.ts';
export type * from './unlocks.ts';
export type * from './write.ts';
export * as write from './write.ts';
