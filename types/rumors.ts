import type { MarkerId } from './markers.ts';
import type { CreateQuestlineInput, Questline } from './questlines.ts';
import type { CreateQuestInput, Quest } from './quests.ts';

/**
 * A non-committed intake item that may later yield quests, a questline, both, or nothing.
 */
interface Rumor {
	id: number;
	title: string;
	details: string | null;
	markerId: MarkerId | null;
	createdAt: number;
	updatedAt: number;
	settledAt: number | null;
	dismissedAt: number | null;
	deletedAt: number | null;
}

/**
 * The lifecycle state derived from a rumor's timestamps.
 */
type RumorState = 'open' | 'settled' | 'dismissed';

/**
 * Input for capturing a new rumor.
 */
interface CaptureRumorInput {
	title: string;
	details?: string | null;
	now?: number;
}

/**
 * Input for enriching an existing open rumor with new title or details.
 * At least one of title or details must be provided.
 */
interface UpdateRumorInput {
	title?: string;
	details?: string;
	now?: number;
}

/**
 * A downstream artifact created from rumor settlement.
 */
interface RumorOutput {
	entityKind: 'quest' | 'questline';
	entityId: number;
}

/**
 * A rumor with derived state and downstream outputs.
 */
interface RumorDetail extends Rumor {
	state: RumorState;
	outputs: RumorOutput[];
}

/**
 * Structured rumor settlement plan.
 */
interface SettleRumorInput {
	questline?: CreateQuestlineInput;
	quests?: CreateQuestInput[];
	settledAt?: number;
}

/**
 * Result returned after settling a rumor into downstream artifacts.
 */
interface SettleRumorResult {
	rumor: Rumor;
	questline: Questline | null;
	quests: Quest[];
}

export type {
	CaptureRumorInput,
	Rumor,
	RumorDetail,
	RumorOutput,
	RumorState,
	SettleRumorInput,
	SettleRumorResult,
	UpdateRumorInput,
};
