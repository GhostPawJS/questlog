import type { QuestlogDb } from './database.ts';
import type { MarkerId } from './markers.ts';
import type { RepeatableQuestRewardInput } from './rewards.ts';

/**
 * A recurring definition that spawns concrete quest instances for due anchors.
 */
interface RepeatableQuest {
	id: number;
	questlineId: number | null;
	title: string;
	objective: string;
	tz?: string | null;
	rrule: string;
	anchorAt: number;
	notBeforeOffsetSeconds: number | null;
	dueOffsetSeconds: number | null;
	scheduledStartOffsetSeconds: number | null;
	scheduledEndOffsetSeconds: number | null;
	allDay: boolean;
	estimateSeconds: number | null;
	createdAt: number;
	updatedAt: number;
	archivedAt: number | null;
	deletedAt: number | null;
}

/**
 * Input for creating a recurring quest definition.
 */
interface CreateRepeatableQuestInput {
	title: string;
	objective: string;
	questlineId?: number | null;
	tz?: string | null;
	rrule: string;
	anchorAt: number;
	notBeforeOffsetSeconds?: number | null;
	dueOffsetSeconds?: number | null;
	scheduledStartOffsetSeconds?: number | null;
	scheduledEndOffsetSeconds?: number | null;
	allDay?: boolean;
	estimateSeconds?: number | null;
	tags?: string[];
	rewards?: RepeatableQuestRewardInput[];
	now?: number;
}

/**
 * Input for updating a repeatable quest definition.
 */
interface UpdateRepeatableQuestInput {
	title?: string;
	objective?: string;
	questlineId?: number | null;
	tz?: string | null;
	rrule?: string;
	anchorAt?: number;
	notBeforeOffsetSeconds?: number | null;
	dueOffsetSeconds?: number | null;
	scheduledStartOffsetSeconds?: number | null;
	scheduledEndOffsetSeconds?: number | null;
	allDay?: boolean;
	estimateSeconds?: number | null;
	archivedAt?: number | null;
	now?: number;
}

/**
 * A recurrence anchor that is due for materialization.
 */
interface DueRepeatableAnchor {
	repeatableQuestId: number;
	anchorAt: number;
	markerId: MarkerId;
}

/**
 * Loads a single active repeatable quest or throws.
 */
declare function getRepeatableQuestOrThrow(
	db: QuestlogDb,
	repeatableQuestId: number,
): RepeatableQuest;

export { getRepeatableQuestOrThrow };
export type {
	CreateRepeatableQuestInput,
	DueRepeatableAnchor,
	RepeatableQuest,
	UpdateRepeatableQuestInput,
};
