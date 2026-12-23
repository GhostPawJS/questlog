/** The `hooks` namespace: webhooks and their targets, deliveries and rounds. */
import type { QuestlogDb } from './database.ts';

declare const hookEventTypes: readonly [
	'quest.due',
	'quest.overdue',
	'quest.unblocked',
	'repeatable.spawned',
	'rumor.captured',
];

type HookEventType = (typeof hookEventTypes)[number];

interface HookEvent {
	id: string;
	type: HookEventType | 'hook.test';
	questId?: number;
	rumorId?: number;
	repeatableId?: number;
	occurredAt: string;
	consumer?: string;
	kind?: 'quest' | 'occurrence';
	key?: string;
	occurrenceAt?: number;
	title?: string;
	dueAt?: number;
	overdue?: boolean;
	tags?: string[];
}

interface HookTarget {
	id: number;
	url: string;
	tag: string | null;
	scope: 'database' | 'tag';
	events: HookEventType[];
	minGap: number;
	createdAt: number;
	lastWake: number | null;
	pending: number;
	failed: number;
}

interface HookDelivery {
	id: string;
	targetId: number;
	events: HookEvent[];
	status: 'pending' | 'delivered' | 'failed';
	attempts: number;
	lastAttemptAt: number | null;
	httpStatus: number | null;
	errorClass: string | null;
	nextAttemptAt: number;
}

interface TickOptions {
	now?: number;
	clock?: () => number;
	fetch?: typeof globalThis.fetch;
	dryRun?: boolean;
	timeoutMs?: number;
	claim?: string;
	within?: string;
}

interface TickResult {
	events: HookEvent[];
	batches: {
		targetId: number;
		events: HookEvent[];
	}[];
	dueClaimed?: number;
	sent: number;
	queued: number;
	retrying: number;
	failed: number;
}

/** The secret is returned only at creation. Store it securely at the receiver. */
declare function addHook(
	db: QuestlogDb,
	input: {
		url: string;
		tag?: string;
		events?: HookEventType[];
		minGap?: number;
		secret?: string;
		now?: number;
	},
): {
	id: number;
	secret: string;
};

declare function hookLabel(db: QuestlogDb, name?: string): string;

declare function listDeliveries(
	db: QuestlogDb,
	options?: {
		questId?: number;
		includeDelivered?: boolean;
	},
): HookDelivery[];

declare function listHooks(db: QuestlogDb): HookTarget[];

declare function removeHook(db: QuestlogDb, id: number): void;

declare function testHook(
	db: QuestlogDb,
	id: number,
	options?: TickOptions,
): Promise<{
	id: string;
	delivered: boolean;
}>;

declare function tickQuestlog(db: QuestlogDb, options?: TickOptions): Promise<TickResult>;

declare function watchQuestlog(
	db: QuestlogDb,
	options: TickOptions & {
		interval?: number;
		signal: AbortSignal;
		onTick?: (result: TickResult) => void;
	},
): Promise<void>;

export {
	addHook,
	hookEventTypes,
	hookLabel,
	listDeliveries,
	listHooks,
	removeHook,
	testHook,
	tickQuestlog,
	watchQuestlog,
};
export type { HookDelivery, HookEvent, HookEventType, HookTarget, TickOptions, TickResult };
