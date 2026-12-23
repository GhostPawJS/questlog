/** The `tools` namespace: tools for language models. */

import type { QuestlogDb } from '../database.ts';
import type { DueInput, DueItem } from '../due.ts';
import type { HookDelivery } from '../hooks.ts';
import type { MarkerId } from '../markers.ts';
import type { CreateQuestlineInput, UpdateQuestlineInput } from '../questlines.ts';
import type { CreateQuestInput, FollowupQuestInput, PlanQuestTimeInput } from '../quests.ts';
import type {
	getQuestDetail,
	getQuestlineDetail,
	getRumorDetail,
	listRumors,
	searchQuestlog,
} from '../read.ts';
import type {
	CreateRepeatableQuestInput,
	getRepeatableQuestOrThrow,
	RepeatableQuest,
	UpdateRepeatableQuestInput,
} from '../repeatable_quests.ts';
import type {
	getQuestRewardOrThrow,
	QuestRewardInput,
	RepeatableQuestRewardInput,
} from '../rewards.ts';
import type { CaptureRumorInput, RumorDetail, SettleRumorInput } from '../rumors.ts';
import type { captureRumor, createQuest, createRepeatableQuest } from '../write.ts';

type ToolEntityKind = 'quest' | 'questline' | 'repeatable_quest' | 'reward' | 'rumor' | 'tag';

type ToolOutcomeKind = 'success' | 'no_op' | 'needs_clarification' | 'error';

type ToolErrorCode =
	| 'clarification_needed'
	| 'conflict'
	| 'constraint_violation'
	| 'invalid_input'
	| 'invalid_state'
	| 'not_found'
	| 'system_error'
	| 'unsupported_target';

type ToolErrorKind = 'domain' | 'protocol' | 'system';

type ToolWarningCode =
	| 'already_in_state'
	| 'derived_value_used'
	| 'empty_result'
	| 'future_only_effect'
	| 'partial_match'
	| 'unchanged';

type ToolClarificationCode =
	| 'ambiguous_action'
	| 'ambiguous_target'
	| 'missing_required_choice'
	| 'multiple_plausible_matches';

type ToolNextStepHintKind = 'ask_user' | 'inspect_item' | 'review_view' | 'retry_with' | 'use_tool';

interface ToolEntityRef {
	kind: ToolEntityKind;
	id: number;
	title?: string | undefined;
	markerId?: MarkerId | null | undefined;
	state?: string | null | undefined;
}

interface ToolListItem extends ToolEntityRef {
	outcome?: string;
	resolvedAt?: number;
	subtitle?: string | undefined;
	snippet?: string | undefined;
	dueAt?: number | null | undefined;
	available?: boolean | undefined;
}

interface ToolWarning {
	code: ToolWarningCode;
	message: string;
}

interface ToolNextStepHint {
	kind: ToolNextStepHintKind;
	message: string;
	tool?: string;
	suggestedInput?: Record<string, unknown>;
}

interface ToolBaseResult {
	ok: boolean;
	outcome: ToolOutcomeKind;
	summary: string;
	entities: ToolEntityRef[];
	warnings?: ToolWarning[] | undefined;
	next?: ToolNextStepHint[] | undefined;
}

interface ToolSuccess<TData> extends ToolBaseResult {
	ok: true;
	outcome: 'success' | 'no_op';
	data: TData;
}

interface ToolNeedsClarification extends ToolBaseResult {
	ok: false;
	outcome: 'needs_clarification';
	clarification: {
		code: ToolClarificationCode;
		question: string;
		missing: string[];
		options?:
			| Array<{
					label: string;
					value: number | string;
			  }>
			| undefined;
	};
}

interface ToolFailure extends ToolBaseResult {
	ok: false;
	outcome: 'error';
	error: {
		kind: ToolErrorKind;
		code: ToolErrorCode;
		message: string;
		recovery?: string | undefined;
		details?: Record<string, unknown> | undefined;
	};
}

type ToolResult<TData> = ToolFailure | ToolNeedsClarification | ToolSuccess<TData>;

interface ToolResultOptions {
	entities?: ToolEntityRef[] | undefined;
	next?: ToolNextStepHint[] | undefined;
	warnings?: ToolWarning[] | undefined;
}

declare function toolWarning(code: ToolWarningCode, message: string): ToolWarning;

declare function toolSuccess<TData>(
	summary: string,
	data: TData,
	options?: ToolResultOptions,
): ToolSuccess<TData>;

declare function toolNoOp<TData>(
	summary: string,
	data: TData,
	options?: ToolResultOptions,
): ToolSuccess<TData>;

interface ToolClarificationOptions extends ToolResultOptions {
	options?:
		| Array<{
				label: string;
				value: number | string;
		  }>
		| undefined;
}

declare function toolNeedsClarification(
	code: ToolClarificationCode,
	question: string,
	missing: string[],
	options?: ToolClarificationOptions,
): ToolNeedsClarification;

interface ToolFailureOptions extends ToolResultOptions {
	details?: Record<string, unknown> | undefined;
	recovery?: string | undefined;
}

declare function toolFailure(
	kind: ToolErrorKind,
	code: ToolErrorCode,
	summary: string,
	message: string,
	options?: ToolFailureOptions,
): ToolFailure;

type ToolInputDescriptions = Readonly<Record<string, string>>;

type ToolOutputDescription = string;

type JsonSchemaType = 'array' | 'boolean' | 'integer' | 'null' | 'number' | 'object' | 'string';

interface JsonSchema {
	type?: JsonSchemaType | undefined;
	description?: string | undefined;
	enum?: ReadonlyArray<boolean | number | string | null> | undefined;
	const?: boolean | number | string | null;
	items?: JsonSchema | undefined;
	properties?: Readonly<Record<string, JsonSchema>> | undefined;
	required?: ReadonlyArray<string> | undefined;
	additionalProperties?: boolean | undefined;
	oneOf?: ReadonlyArray<JsonSchema> | undefined;
	anyOf?: ReadonlyArray<JsonSchema> | undefined;
}

type ToolSideEffects = 'none' | 'writes_state';

interface QuestlogToolDefinition<
	TInput,
	TResult extends ToolResult<unknown> | Promise<ToolResult<unknown>>,
> {
	name: string;
	description: string;
	whenToUse: string;
	whenNotToUse?: string | undefined;
	sideEffects: ToolSideEffects;
	readOnly: boolean;
	supportsClarification: boolean;
	targetKinds: readonly string[];
	inputDescriptions: ToolInputDescriptions;
	outputDescription: ToolOutputDescription;
	inputSchema: JsonSchema;
	handler: (db: QuestlogDb, input: TInput) => TResult;
}

type ToolDefinitionRegistry = readonly QuestlogToolDefinition<
	never,
	ToolResult<unknown> | Promise<ToolResult<unknown>>
>[];

declare function defineQuestlogTool<
	TInput,
	TResult extends ToolResult<unknown> | Promise<ToolResult<unknown>>,
>(definition: QuestlogToolDefinition<TInput, TResult>): QuestlogToolDefinition<TInput, TResult>;

declare function stringSchema(description: string, options?: Partial<JsonSchema>): JsonSchema;

declare function numberSchema(description: string, options?: Partial<JsonSchema>): JsonSchema;

declare function integerSchema(description: string, options?: Partial<JsonSchema>): JsonSchema;

declare function booleanSchema(description: string, options?: Partial<JsonSchema>): JsonSchema;

declare function enumSchema(
	description: string,
	values: ReadonlyArray<boolean | number | string | null>,
): JsonSchema;

declare function literalSchema(
	value: boolean | number | string | null,
	description?: string,
): JsonSchema;

declare function arraySchema(items: JsonSchema, description: string): JsonSchema;

declare function objectSchema(
	properties: Record<string, JsonSchema>,
	required: ReadonlyArray<string>,
	description?: string,
): JsonSchema;

declare function oneOfSchema(schemas: ReadonlyArray<JsonSchema>, description?: string): JsonSchema;

interface CaptureRumorToolData {
	rumor: ReturnType<typeof captureRumor>;
}

type CaptureRumorToolResult = ToolResult<CaptureRumorToolData>;

declare function captureRumorToolHandler(
	db: Parameters<typeof captureRumor>[0],
	input: CaptureRumorInput,
): CaptureRumorToolResult;

declare const captureRumorTool: QuestlogToolDefinition<CaptureRumorInput, CaptureRumorToolResult>;

declare const dueTool: QuestlogToolDefinition<
	DueInput,
	| ToolFailure
	| ToolSuccess<{
			items: DueItem[];
			hasMore: boolean;
			released?: boolean;
	  }>
>;

interface InspectQuestlogItemToolInput {
	target:
		| {
				kind: 'quest';
				id: number;
		  }
		| {
				kind: 'questline';
				id: number;
		  }
		| {
				kind: 'repeatable_quest';
				id: number;
		  }
		| {
				kind: 'rumor';
				id: number;
		  };
	detailLevel?: 'compact' | 'full';
	now?: number;
}

interface InspectQuestlogItemToolData {
	item: QuestInspectItem;
	deliveries?: HookDelivery[];
	related: ToolEntityRef[];
	detailLevel: 'compact' | 'full';
}

interface QuestCompactDetail {
	outcome?: string;
	resolvedAt?: number;
	id: number;
	title: string;
	objective: string;
	state: ReturnType<typeof getQuestDetail>['state'];
	markerId: ReturnType<typeof getQuestDetail>['markerId'];
	available: boolean;
	effectiveDueAt: number | null;
	tagNames: string[];
	questlineId: number | null;
	sourceRumorId: number | null;
	spawnedFromRepeatableId: number | null;
}

interface QuestlineCompactDetail {
	id: number;
	title: string;
	description: string | null;
	dueAt: number | null;
	archivedAt: number | null;
	totalQuests: number;
	availableQuests: number;
	overdueQuests: number;
	sourceRumorId: number | null;
}

interface RepeatableQuestCompactDetail {
	id: number;
	title: string;
	objective: string;
	rrule: string;
	anchorAt: number;
	questlineId: number | null;
	archivedAt: number | null;
	deletedAt: number | null;
}

interface RumorCompactDetail {
	id: number;
	title: string;
	details: string | null;
	state: RumorDetail['state'];
	markerId: RumorDetail['markerId'];
	outputs: RumorDetail['outputs'];
}

type QuestInspectItem =
	| {
			kind: 'quest';
			detail: QuestCompactDetail | ReturnType<typeof getQuestDetail>;
	  }
	| {
			kind: 'questline';
			detail: QuestlineCompactDetail | ReturnType<typeof getQuestlineDetail>;
	  }
	| {
			kind: 'repeatable_quest';
			detail: RepeatableQuestCompactDetail | RepeatableQuest;
	  }
	| {
			kind: 'rumor';
			detail: RumorCompactDetail | RumorDetail;
	  };

type InspectQuestlogItemToolResult = ToolResult<InspectQuestlogItemToolData>;

declare function inspectQuestlogItemToolHandler(
	db: Parameters<typeof getQuestDetail>[0],
	input: InspectQuestlogItemToolInput,
): InspectQuestlogItemToolResult;

declare const inspectQuestlogItemTool: QuestlogToolDefinition<
	InspectQuestlogItemToolInput,
	InspectQuestlogItemToolResult
>;

declare const manageHooksTool: QuestlogToolDefinition<
	{
		action: 'list' | 'remove' | 'tick' | 'deliveries';
		id?: number;
		dry_run?: boolean;
		claim?: string;
		within?: string;
	},
	Promise<ToolResult<unknown>>
>;

type ManageRepeatableToolInput =
	| {
			action: 'archive';
			archivedAt?: number;
			repeatableQuestId: number;
	  }
	| {
			action: 'create';
			repeatableQuest: CreateRepeatableQuestInput;
	  }
	| {
			action: 'preview_due';
			now?: number;
	  }
	| {
			action: 'spawn_due';
			now?: number;
	  }
	| ({
			action: 'update' | 'revise';
			repeatableQuestId: number;
	  } & UpdateRepeatableQuestInput);

interface ManageRepeatableToolData {
	action: ManageRepeatableToolInput['action'];
	primary?: ToolEntityRef | undefined;
	created?: ToolEntityRef[] | undefined;
	updated?: ToolEntityRef[] | undefined;
	items?: ToolListItem[] | undefined;
	repeatableQuest?: ReturnType<typeof getRepeatableQuestOrThrow> | undefined;
	spawnedQuests?: Array<ReturnType<typeof getQuestDetail>> | undefined;
}

type ManageRepeatableToolResult = ToolResult<ManageRepeatableToolData>;

declare function manageRepeatableToolHandler(
	db: Parameters<typeof createRepeatableQuest>[0],
	input: ManageRepeatableToolInput,
): ManageRepeatableToolResult;

declare const manageRepeatableTool: QuestlogToolDefinition<
	ManageRepeatableToolInput,
	ManageRepeatableToolResult
>;

type CalendarInputs<T> = T extends readonly (infer U)[]
	? CalendarInputs<U>[]
	: T extends object
		? {
				[K in keyof T]: K extends 'dueAt' | 'scheduledStartAt' | 'scheduledEndAt'
					? T[K] | string
					: CalendarInputs<T[K]>;
			} & {
				tz?: string;
			}
		: T;

type OrganizeWorkToolInput =
	| {
			action: 'add_unlock';
			fromQuestId: number;
			now?: number;
			toQuestId: number;
	  }
	| {
			action: 'archive_questline';
			archivedAt?: number;
			questlineId: number;
	  }
	| {
			action: 'remove_unlock';
			fromQuestId: number;
			now?: number;
			toQuestId: number;
	  }
	| {
			action: 'replace_unlocks';
			fromQuestIds: number[];
			now?: number;
			toQuestId: number;
	  }
	| ({
			action: 'set_questline_fields';
			questlineId: number;
	  } & UpdateQuestlineInput);

interface OrganizeWorkToolData {
	action: OrganizeWorkToolInput['action'];
	quest?: ReturnType<typeof getQuestDetail>;
	questline?: ReturnType<typeof getQuestlineDetail>;
}

type OrganizeWorkToolResult = ToolResult<OrganizeWorkToolData>;

declare function organizeWorkToolHandler(
	db: Parameters<typeof getQuestlineDetail>[0],
	rawInput: CalendarInputs<OrganizeWorkToolInput>,
): OrganizeWorkToolResult;

declare const organizeWorkTool: QuestlogToolDefinition<
	CalendarInputs<OrganizeWorkToolInput>,
	OrganizeWorkToolResult
>;

type PlanQuestToolInput =
	| {
			action: 'revise_title';
			now?: number;
			title: string;
			questId: number;
	  }
	| {
			action: 'revise_objective';
			now?: number;
			objective: string;
			questId: number;
	  }
	| ({
			action: 'set_time';
			questId: number;
	  } & PlanQuestTimeInput);

interface PlanQuestToolData {
	action: PlanQuestToolInput['action'];
	quest: ReturnType<typeof getQuestDetail>;
}

type PlanQuestToolResult = ToolResult<PlanQuestToolData>;

declare function planQuestToolHandler(
	db: Parameters<typeof getQuestDetail>[0],
	rawInput: CalendarInputs<PlanQuestToolInput>,
): PlanQuestToolResult;

declare const planQuestTool: QuestlogToolDefinition<
	CalendarInputs<PlanQuestToolInput>,
	PlanQuestToolResult
>;

interface RetireWorkToolInput {
	action: 'hide';
	deletedAt?: number;
	target:
		| {
				id: number;
				kind: 'quest';
		  }
		| {
				id: number;
				kind: 'questline';
		  }
		| {
				id: number;
				kind: 'repeatable_quest';
		  }
		| {
				id: number;
				kind: 'rumor';
		  };
}

interface RetireWorkToolData {
	action: 'hide';
	target: RetireWorkToolInput['target'];
}

type RetireWorkToolResult = ToolResult<RetireWorkToolData>;

declare function retireWorkToolHandler(
	db: QuestlogDb,
	input: RetireWorkToolInput,
): RetireWorkToolResult;

declare const retireWorkTool: QuestlogToolDefinition<RetireWorkToolInput, RetireWorkToolResult>;

type ReviewQuestlogToolView =
	| 'deliveries'
	| 'questlines'
	| 'quests.active'
	| 'quests.available'
	| 'quests.blocked'
	| 'quests.deferred'
	| 'quests.due_soon'
	| 'quests.in_progress'
	| 'quests.missed_scheduled'
	| 'quests.duplicates'
	| 'quests.open'
	| 'quests.overdue'
	| 'quests.resolved'
	| 'quests.scheduled_for_day'
	| 'quests.scheduled_now'
	| 'repeatables.due_anchors'
	| 'rumors';

interface ReviewQuestlogToolInput {
	view: ReviewQuestlogToolView;
	countBy?: 'tag' | 'prefix';
	filters?: {
		questlineId?: number;
		tagNames?: string[];
		includeDeleted?: boolean;
		dayAt?: number;
	};
	now?: number;
}

interface ReviewQuestlogToolData {
	view: ReviewQuestlogToolView;
	items: ToolListItem[];
	counts?: {
		key: string;
		count: number;
	}[];
	groups?: {
		ids: number[];
		title: string;
	}[];
	deliveries?: HookDelivery[];
	count: number;
	appliedFilters: ReviewQuestlogToolInput['filters'] | undefined;
	evaluatedAt: number;
}

type ReviewQuestlogToolResult = ToolResult<ReviewQuestlogToolData>;

declare function reviewQuestlogToolHandler(
	db: Parameters<typeof listRumors>[0],
	input: ReviewQuestlogToolInput,
): ReviewQuestlogToolResult;

declare const reviewQuestlogTool: QuestlogToolDefinition<
	ReviewQuestlogToolInput,
	ReviewQuestlogToolResult
>;

type RewardWorkToolInput =
	| {
			action: 'add';
			reward: QuestRewardInput;
			target: {
				id: number;
				kind: 'quest';
			};
	  }
	| {
			action: 'claim';
			claimedAt?: number;
			target: {
				id: number;
				kind: 'reward';
			};
	  }
	| {
			action: 'remove';
			now?: number;
			target: {
				id: number;
				kind: 'reward';
			};
	  }
	| {
			action: 'replace_repeatable_template';
			now?: number;
			rewards: RepeatableQuestRewardInput[];
			target: {
				id: number;
				kind: 'repeatable_quest';
			};
	  }
	| {
			action: 'update';
			reward: Omit<QuestRewardInput, 'now'> & {
				now?: number;
			};
			target: {
				id: number;
				kind: 'reward';
			};
	  };

interface RewardWorkToolData {
	action: RewardWorkToolInput['action'];
	reward?: ReturnType<typeof getQuestRewardOrThrow> | undefined;
	rewards?: Array<ReturnType<typeof getQuestRewardOrThrow>> | undefined;
	target: RewardWorkToolInput['target'];
}

type RewardWorkToolResult = ToolResult<RewardWorkToolData>;

declare function rewardWorkToolHandler(
	db: QuestlogDb,
	input: RewardWorkToolInput,
): RewardWorkToolResult;

declare const rewardWorkTool: QuestlogToolDefinition<RewardWorkToolInput, RewardWorkToolResult>;

type RunQuestToolInput =
	| {
			action: 'abandon';
			outcome: string;
			questId: number;
			now?: number;
			resolvedAt?: number;
	  }
	| {
			action: 'abandon_and_spawn_followups';
			followups: FollowupQuestInput[];
			outcome: string;
			questId: number;
			now?: number;
			resolvedAt?: number;
	  }
	| {
			action: 'finish';
			outcome: string;
			questId: number;
			now?: number;
			resolvedAt?: number;
	  }
	| {
			action: 'log_effort';
			effortSeconds: number;
			now?: number;
			questId: number;
	  }
	| {
			action: 'start';
			questId: number;
			now?: number;
			startedAt?: number;
			force?: boolean;
	  };

interface RunQuestToolData {
	action: RunQuestToolInput['action'];
	primary: ToolEntityRef;
	created?: ToolEntityRef[] | undefined;
	updated?: ToolEntityRef[] | undefined;
	followupQuests?: Array<ReturnType<typeof getQuestDetail>> | undefined;
	quest: ReturnType<typeof getQuestDetail>;
}

type RunQuestToolResult = ToolResult<RunQuestToolData>;

declare function runQuestToolHandler(
	db: Parameters<typeof getQuestDetail>[0],
	input: RunQuestToolInput,
): RunQuestToolResult;

declare const runQuestTool: QuestlogToolDefinition<RunQuestToolInput, RunQuestToolResult>;

interface SearchQuestlogToolInput {
	query: string;
	fts?: boolean;
	limit?: number;
	kinds?: Array<'quest' | 'rumor'>;
	mode?: 'browse' | 'identify_one';
}

interface SearchQuestlogToolData {
	items: ToolListItem[];
	returnedCount: number;
	totalCount: number;
	appliedKinds?: Array<'quest' | 'rumor'> | undefined;
	mode: 'browse' | 'identify_one';
}

type SearchQuestlogToolResult = ToolResult<SearchQuestlogToolData>;

declare function searchQuestlogToolHandler(
	db: Parameters<typeof searchQuestlog>[0],
	input: SearchQuestlogToolInput,
): SearchQuestlogToolResult;

declare const searchQuestlogTool: QuestlogToolDefinition<
	SearchQuestlogToolInput,
	SearchQuestlogToolResult
>;

type ShapeWorkToolInput =
	| {
			action: 'attach_quest_to_questline';
			now?: number;
			questId: number;
			questlineId: number;
	  }
	| {
			action: 'create_quest';
			now?: number;
			quest: CreateQuestInput;
	  }
	| {
			action: 'create_questline';
			now?: number;
			questline: CreateQuestlineInput;
	  }
	| {
			action: 'detach_quest_from_questline';
			now?: number;
			questId: number;
	  }
	| {
			action: 'dismiss_rumor';
			now?: number;
			dismissedAt?: number;
			rumorId: number;
	  }
	| {
			action: 'reopen_rumor';
			now?: number;
			rumorId: number;
	  }
	| ({
			action: 'settle_rumor';
			now?: number;
			rumorId: number;
	  } & SettleRumorInput)
	| {
			action: 'update_rumor';
			rumorId: number;
			title?: string;
			details?: string;
			now?: number;
	  };

interface ShapeWorkToolData {
	action: ShapeWorkToolInput['action'];
	primary?: ToolEntityRef | undefined;
	created?: ToolEntityRef[] | undefined;
	updated?: ToolEntityRef[] | undefined;
	quest?: ReturnType<typeof getQuestDetail> | undefined;
	questline?: ReturnType<typeof getQuestlineDetail> | undefined;
	quests?: Array<ReturnType<typeof getQuestDetail>> | undefined;
	rumor?: ReturnType<typeof getRumorDetail> | undefined;
}

type ShapeWorkToolResult = ToolResult<ShapeWorkToolData>;

declare function shapeWorkToolHandler(
	db: Parameters<typeof createQuest>[0],
	rawInput: CalendarInputs<ShapeWorkToolInput>,
): ShapeWorkToolResult;

declare const shapeWorkTool: QuestlogToolDefinition<
	CalendarInputs<ShapeWorkToolInput>,
	ShapeWorkToolResult
>;

type TagWorkToolInput =
	| {
			action: 'add';
			now?: number;
			tagNames: string[];
			target: {
				id: number;
				kind: 'quest';
			};
	  }
	| {
			action: 'remove';
			now?: number;
			tagNames: string[];
			target: {
				id: number;
				kind: 'quest';
			};
	  }
	| {
			action: 'replace';
			now?: number;
			tagNames: string[];
			target: {
				id: number;
				kind: 'quest' | 'repeatable_quest';
			};
	  };

interface TagWorkToolData {
	action: TagWorkToolInput['action'];
	tagNames: string[];
	target: TagWorkToolInput['target'];
}

type TagWorkToolResult = ToolResult<TagWorkToolData>;

declare function tagWorkToolHandler(db: QuestlogDb, input: TagWorkToolInput): TagWorkToolResult;

declare const tagWorkTool: QuestlogToolDefinition<TagWorkToolInput, TagWorkToolResult>;

interface QuestlogToolMapping {
	source: string;
	tool: string;
	action?: string;
	notes?: string;
}

declare const questlogToolMappings: QuestlogToolMapping[];

declare const searchQuestlogToolName = 'search_questlog';

declare const reviewQuestlogToolName = 'review_questlog';

declare const inspectQuestlogItemToolName = 'inspect_questlog_item';

declare const captureRumorToolName = 'capture_rumor';

declare const shapeWorkToolName = 'shape_work';

declare const planQuestToolName = 'plan_quest';

declare const runQuestToolName = 'run_quest';

declare const organizeWorkToolName = 'organize_work';

declare const manageRepeatableToolName = 'manage_repeatable';

declare const tagWorkToolName = 'tag_work';

declare const rewardWorkToolName = 'reward_work';

declare const retireWorkToolName = 'retire_work';

declare const manageHooksToolName = 'manage_hooks';

declare const dueToolName = 'due';

declare const questlogTools: (
	| QuestlogToolDefinition<CaptureRumorInput, CaptureRumorToolResult>
	| QuestlogToolDefinition<
			DueInput,
			| ToolFailure
			| ToolSuccess<{
					items: DueItem[];
					hasMore: boolean;
					released?: boolean;
			  }>
	  >
	| QuestlogToolDefinition<InspectQuestlogItemToolInput, InspectQuestlogItemToolResult>
	| QuestlogToolDefinition<
			{
				action: 'list' | 'remove' | 'tick' | 'deliveries';
				id?: number;
				dry_run?: boolean;
				claim?: string;
				within?: string;
			},
			Promise<ToolResult<unknown>>
	  >
	| QuestlogToolDefinition<ManageRepeatableToolInput, ManageRepeatableToolResult>
	| QuestlogToolDefinition<CalendarInputs<OrganizeWorkToolInput>, OrganizeWorkToolResult>
	| QuestlogToolDefinition<CalendarInputs<PlanQuestToolInput>, PlanQuestToolResult>
	| QuestlogToolDefinition<RetireWorkToolInput, RetireWorkToolResult>
	| QuestlogToolDefinition<ReviewQuestlogToolInput, ReviewQuestlogToolResult>
	| QuestlogToolDefinition<RewardWorkToolInput, RewardWorkToolResult>
	| QuestlogToolDefinition<RunQuestToolInput, RunQuestToolResult>
	| QuestlogToolDefinition<SearchQuestlogToolInput, SearchQuestlogToolResult>
	| QuestlogToolDefinition<CalendarInputs<ShapeWorkToolInput>, ShapeWorkToolResult>
	| QuestlogToolDefinition<TagWorkToolInput, TagWorkToolResult>
)[];

declare function listQuestlogToolDefinitions(): (
	| QuestlogToolDefinition<CaptureRumorInput, CaptureRumorToolResult>
	| QuestlogToolDefinition<
			DueInput,
			| ToolFailure
			| ToolSuccess<{
					items: DueItem[];
					hasMore: boolean;
					released?: boolean;
			  }>
	  >
	| QuestlogToolDefinition<InspectQuestlogItemToolInput, InspectQuestlogItemToolResult>
	| QuestlogToolDefinition<
			{
				action: 'list' | 'remove' | 'tick' | 'deliveries';
				id?: number;
				dry_run?: boolean;
				claim?: string;
				within?: string;
			},
			Promise<ToolResult<unknown>>
	  >
	| QuestlogToolDefinition<ManageRepeatableToolInput, ManageRepeatableToolResult>
	| QuestlogToolDefinition<CalendarInputs<OrganizeWorkToolInput>, OrganizeWorkToolResult>
	| QuestlogToolDefinition<CalendarInputs<PlanQuestToolInput>, PlanQuestToolResult>
	| QuestlogToolDefinition<RetireWorkToolInput, RetireWorkToolResult>
	| QuestlogToolDefinition<ReviewQuestlogToolInput, ReviewQuestlogToolResult>
	| QuestlogToolDefinition<RewardWorkToolInput, RewardWorkToolResult>
	| QuestlogToolDefinition<RunQuestToolInput, RunQuestToolResult>
	| QuestlogToolDefinition<SearchQuestlogToolInput, SearchQuestlogToolResult>
	| QuestlogToolDefinition<CalendarInputs<ShapeWorkToolInput>, ShapeWorkToolResult>
	| QuestlogToolDefinition<TagWorkToolInput, TagWorkToolResult>
)[];

declare function getQuestlogToolByName(name: string):
	| QuestlogToolDefinition<CaptureRumorInput, CaptureRumorToolResult>
	| QuestlogToolDefinition<
			DueInput,
			| ToolFailure
			| ToolSuccess<{
					items: DueItem[];
					hasMore: boolean;
					released?: boolean;
			  }>
	  >
	| QuestlogToolDefinition<InspectQuestlogItemToolInput, InspectQuestlogItemToolResult>
	| QuestlogToolDefinition<
			{
				action: 'list' | 'remove' | 'tick' | 'deliveries';
				id?: number;
				dry_run?: boolean;
				claim?: string;
				within?: string;
			},
			Promise<ToolResult<unknown>>
	  >
	| QuestlogToolDefinition<ManageRepeatableToolInput, ManageRepeatableToolResult>
	| QuestlogToolDefinition<CalendarInputs<OrganizeWorkToolInput>, OrganizeWorkToolResult>
	| QuestlogToolDefinition<CalendarInputs<PlanQuestToolInput>, PlanQuestToolResult>
	| QuestlogToolDefinition<RetireWorkToolInput, RetireWorkToolResult>
	| QuestlogToolDefinition<ReviewQuestlogToolInput, ReviewQuestlogToolResult>
	| QuestlogToolDefinition<RewardWorkToolInput, RewardWorkToolResult>
	| QuestlogToolDefinition<RunQuestToolInput, RunQuestToolResult>
	| QuestlogToolDefinition<SearchQuestlogToolInput, SearchQuestlogToolResult>
	| QuestlogToolDefinition<CalendarInputs<ShapeWorkToolInput>, ShapeWorkToolResult>
	| QuestlogToolDefinition<TagWorkToolInput, TagWorkToolResult>
	| null;

export {
	arraySchema,
	booleanSchema,
	captureRumorTool,
	captureRumorToolHandler,
	captureRumorToolName,
	defineQuestlogTool,
	dueTool,
	dueToolName,
	enumSchema,
	getQuestlogToolByName,
	inspectQuestlogItemTool,
	inspectQuestlogItemToolHandler,
	inspectQuestlogItemToolName,
	integerSchema,
	listQuestlogToolDefinitions,
	literalSchema,
	manageHooksTool,
	manageHooksToolName,
	manageRepeatableTool,
	manageRepeatableToolHandler,
	manageRepeatableToolName,
	numberSchema,
	objectSchema,
	oneOfSchema,
	organizeWorkTool,
	organizeWorkToolHandler,
	organizeWorkToolName,
	planQuestTool,
	planQuestToolHandler,
	planQuestToolName,
	questlogToolMappings,
	questlogTools,
	retireWorkTool,
	retireWorkToolHandler,
	retireWorkToolName,
	reviewQuestlogTool,
	reviewQuestlogToolHandler,
	reviewQuestlogToolName,
	rewardWorkTool,
	rewardWorkToolHandler,
	rewardWorkToolName,
	runQuestTool,
	runQuestToolHandler,
	runQuestToolName,
	searchQuestlogTool,
	searchQuestlogToolHandler,
	searchQuestlogToolName,
	shapeWorkTool,
	shapeWorkToolHandler,
	shapeWorkToolName,
	stringSchema,
	tagWorkTool,
	tagWorkToolHandler,
	tagWorkToolName,
	toolFailure,
	toolNeedsClarification,
	toolNoOp,
	toolSuccess,
	toolWarning,
};
export type {
	CalendarInputs,
	CaptureRumorToolData,
	CaptureRumorToolResult,
	InspectQuestlogItemToolData,
	InspectQuestlogItemToolInput,
	InspectQuestlogItemToolResult,
	JsonSchema,
	JsonSchemaType,
	ManageRepeatableToolData,
	ManageRepeatableToolInput,
	ManageRepeatableToolResult,
	OrganizeWorkToolData,
	OrganizeWorkToolInput,
	OrganizeWorkToolResult,
	PlanQuestToolData,
	PlanQuestToolInput,
	PlanQuestToolResult,
	QuestCompactDetail,
	QuestInspectItem,
	QuestlineCompactDetail,
	QuestlogToolDefinition,
	QuestlogToolMapping,
	RepeatableQuestCompactDetail,
	RetireWorkToolData,
	RetireWorkToolInput,
	RetireWorkToolResult,
	ReviewQuestlogToolData,
	ReviewQuestlogToolInput,
	ReviewQuestlogToolResult,
	ReviewQuestlogToolView,
	RewardWorkToolData,
	RewardWorkToolInput,
	RewardWorkToolResult,
	RumorCompactDetail,
	RunQuestToolData,
	RunQuestToolInput,
	RunQuestToolResult,
	SearchQuestlogToolData,
	SearchQuestlogToolInput,
	SearchQuestlogToolResult,
	ShapeWorkToolData,
	ShapeWorkToolInput,
	ShapeWorkToolResult,
	TagWorkToolData,
	TagWorkToolInput,
	TagWorkToolResult,
	ToolBaseResult,
	ToolClarificationCode,
	ToolClarificationOptions,
	ToolDefinitionRegistry,
	ToolEntityKind,
	ToolEntityRef,
	ToolErrorCode,
	ToolErrorKind,
	ToolFailure,
	ToolFailureOptions,
	ToolInputDescriptions,
	ToolListItem,
	ToolNeedsClarification,
	ToolNextStepHint,
	ToolNextStepHintKind,
	ToolOutcomeKind,
	ToolOutputDescription,
	ToolResult,
	ToolResultOptions,
	ToolSideEffects,
	ToolSuccess,
	ToolWarning,
	ToolWarningCode,
};
