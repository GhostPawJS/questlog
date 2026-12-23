/** The `read` namespace: every query. */
import type { QuestlogDb } from './database.ts';
import type { QuestlineDetail } from './questlines.ts';
import type { QuestDetail, QuestListFilters } from './quests.ts';
import type { DueRepeatableAnchor } from './repeatable_quests.ts';
import type { Rumor, RumorDetail, RumorOutput } from './rumors.ts';
import type { QuestlogSearchResult } from './search.ts';

/**
 * Loads a questline with computed progress counts.
 */
declare function getQuestlineDetail(
	db: QuestlogDb,
	questlineId: number,
	now?: number,
): QuestlineDetail;

/**
 * Lists active questlines.
 */
declare function listQuestlines(db: QuestlogDb, now?: number): QuestlineDetail[];

/**
 * Loads a quest with derived state, rewards, tags, and dependency context.
 */
declare function getQuestDetail(db: QuestlogDb, questId: number, now?: number): QuestDetail;

/**
 * Lists all non-terminal quests, whether open or already in progress.
 */
declare function listActiveQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists quests that are available to work on now.
 */
declare function listAvailableQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists unresolved quests that are blocked by unmet unlock prerequisites.
 */
declare function listBlockedQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists quests deferred until a future moment.
 */
declare function listDeferredQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists quests due before the provided horizon.
 */
declare function listDueSoonQuests(
	db: QuestlogDb,
	horizonMs: number,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists in-progress quests.
 */
declare function listInProgressQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists unresolved quests whose scheduled window has already been missed.
 */
declare function listMissedScheduledQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists open quests.
 */
declare function listOpenQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists quests that are overdue by their effective due date.
 */
declare function listOverdueQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists resolved quests.
 */
declare function listResolvedQuests(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists quests scheduled for a UTC day window.
 */
declare function listScheduledForDay(
	db: QuestlogDb,
	dayStart: number,
	dayEnd: number,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists quests whose scheduled window overlaps now.
 */
declare function listScheduledNow(
	db: QuestlogDb,
	filters?: QuestListFilters,
	now?: number,
): QuestDetail[];

/**
 * Lists recurrence anchors that should be materialized into concrete quests.
 */
declare function listDueRepeatableQuestAnchors(db: QuestlogDb, now: number): DueRepeatableAnchor[];

/**
 * Loads a rumor with derived state and downstream outputs.
 */
declare function getRumorDetail(db: QuestlogDb, rumorId: number): RumorDetail;

/**
 * Lists outputs that a rumor produced.
 */
declare function getRumorOutputs(db: QuestlogDb, rumorId: number): RumorOutput[];

/**
 * Lists all active rumors.
 */
declare function listRumors(db: QuestlogDb): Rumor[];

/**
 * Full-text search across quest and rumor content.
 * CROSS JOIN keeps the FTS table as the outer loop; with a plain JOIN SQLite
 * may walk idx_quests_deleted_at and probe the FTS index once per quest.
 */
declare function searchQuestlog(
	db: QuestlogDb,
	query: string,
	options?: {
		fts?: boolean;
	},
): QuestlogSearchResult[];

export {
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
	searchQuestlog,
};
