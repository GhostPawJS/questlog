/**
 * Unit access to the transpiled OCaml core, below the published surface.
 * Each export only converts between JavaScript values and OCaml's lists, options and variants.
 */

import type { SQLInputValue } from 'node:sqlite';
import type {
	Quest,
	QuestDetail,
	QuestListFilters,
	Questline,
	QuestlineDetail,
	QuestlogDb,
	QuestlogSearchResult,
	QuestReward,
	RepeatableQuest,
	Rumor,
	ToolEntityRef,
	ToolFailure,
	ToolListItem,
	ToolNextStepHint,
} from '@ghostpaw/questlog';
import type { JsonSchema, McpServer } from '@ghostpaw/questlog/mcp';
import { openInitializedDb } from './db.ts';

const load = (name: string) =>
	import(new URL(`../../_build/default/js/dist/js/${name}.js`, import.meta.url).href);
const names = [
	'args',
	'calendar',
	'check',
	'commands',
	'dates',
	'db',
	'delivery',
	'detail',
	'distance',
	'due',
	'encode',
	'given',
	'groups',
	'hook',
	'json_schema',
	'manual',
	'marker',
	'mcp_api',
	'moment',
	'opening',
	'plain',
	'quest',
	'questline',
	'readable',
	'recurrence',
	'repeatable',
	'reward',
	'rumor',
	'schema',
	'skill',
	'state',
	'tag',
	'tick',
	'tool',
	'tools',
	'unlock',
	'version',
] as const;
// biome-ignore lint/suspicious/noExplicitAny: Melange modules carry no types.
type Module = any;
const core = Object.fromEntries(
	await Promise.all(names.map(async (name) => [name, await load(name)])),
) as Record<(typeof names)[number], Module>;

type List<T> = 0 | { hd: T; tl: List<T> };
const toList = <T>(items: readonly T[]): List<T> =>
	items.reduceRight<List<T>>((tl, hd) => ({ hd, tl }), 0);
const toArray = <T>(list: List<T>): T[] => {
	const items: T[] = [];
	for (let rest = list; rest; rest = rest.tl) items.push(rest.hd);
	return items;
};
/** An OCaml record of a JavaScript object: snake case names, and `undefined` for what is missing. */
const toRecord = (value: object): Module =>
	Object.fromEntries(
		Object.entries(value).map(([name, item]) => [
			name.replace(/[A-Z]/g, (letter) => `_${letter.toLowerCase()}`),
			item ?? undefined,
		]),
	);

export class CliUsageError extends Error {
	readonly exitCode: number | undefined;
	constructor(message: string | undefined, exitCode: number | undefined) {
		super(message);
		this.exitCode = exitCode;
	}
}
/** Turns the core's refusal, an OCaml exception, into an ordinary error. */
const surfacing = <T>(run: () => T): T => {
	try {
		return run();
	} catch (error) {
		const refusal = error as { MEL_EXN_ID?: string; message?: string; exit?: number };
		if (refusal.MEL_EXN_ID === core.opening.Refused)
			throw new CliUsageError(refusal.message, refusal.exit);
		throw error;
	}
};

export const questlogVersion: string = core.version.current;
export const resolveNow = (now?: number): number => core.given.time(now);

// Checks
export const assertNonEmpty = (value: string, label: string): string =>
	core.check.not_empty(value, label);
export const assertNonNegative = (value: number | null | undefined, label: string) =>
	core.check.not_negative(value ?? undefined, label);
export const assertActiveRowExists = (
	db: QuestlogDb,
	table: string,
	id: number,
	label: string,
): void => core.check.row(table, label, db, id);

// Storage
export const installSchema = (db: QuestlogDb): void => core.schema.ensure(db);
export const withTransaction = <T>(db: QuestlogDb, run: () => T): T => core.db.transaction(db, run);

/** Files a row, reads it back as the engine does and shows it as the package would. */
const throughTable =
	<T>(table: string, module: Module, encode: (record: Module) => unknown) =>
	(row: Record<string, SQLInputValue>): T => {
		const db = openInitializedDb();
		try {
			db.exec('PRAGMA foreign_keys = OFF');
			const columns = Object.keys(row);
			db.prepare(`INSERT INTO ${table} (${columns}) VALUES (${columns.map(() => '?')})`).run(
				...Object.values(row),
			);
			const read = db.prepare(`SELECT ${module.columns} FROM ${table} q`);
			read.setReturnArrays(true);
			const stored = read.get();
			return encode(module.of_row(stored)) as T;
		} finally {
			db.close();
		}
	};
export const mapQuestRow = throughTable<Quest>('quests', core.quest, core.encode.quest);
export const mapQuestlineRow = throughTable<Questline>(
	'questlines',
	core.questline,
	core.encode.questline,
);
export const mapRepeatableQuestRow = throughTable<RepeatableQuest>(
	'repeatable_quests',
	core.repeatable,
	core.encode.repeatable,
);
export const mapQuestRewardRow = throughTable<QuestReward>(
	'quest_rewards',
	core.reward,
	core.encode.reward,
);
export const mapRumorRow = throughTable<Rumor>('rumors', core.rumor, core.encode.rumor);

export const getQuestOrThrow = (db: QuestlogDb, id: number): Quest =>
	core.encode.quest(core.quest.get(db, id));
export const getQuestlineOrThrow = (db: QuestlogDb, id: number): Questline =>
	core.encode.questline(core.questline.get(db, id));
export const getRepeatableQuestOrThrow = (db: QuestlogDb, id: number): RepeatableQuest =>
	core.encode.repeatable(core.repeatable.get(db, id));
export const getQuestRewardOrThrow = (db: QuestlogDb, id: number): QuestReward =>
	core.encode.reward(core.reward.get(db, id));
export const getRumorOrThrow = (db: QuestlogDb, id: number): Rumor =>
	core.encode.rumor(core.rumor.get(db, id));

// Quests
export const deriveQuestState = (quest: Quest): string =>
	core.state.quest_name(core.quest.state(toRecord(quest)));
export const deriveRumorState = (rumor: Rumor): string =>
	core.state.rumor_name(core.rumor.state(toRecord(rumor)));
export const resolveQuest = (
	db: QuestlogDb,
	id: number,
	success: boolean,
	outcome: string,
	now?: number,
): Quest => core.encode.quest(core.quest.resolve(db, id, outcome, success, resolveNow(now)));
export const questDetails = (db: QuestlogDb, ids: number[], now: number): QuestDetail[] =>
	toArray(core.detail.many(db, toList(ids), now)).map(core.encode.detail) as QuestDetail[];
export const listQuestDetails = (
	db: QuestlogDb,
	filters: QuestListFilters = {},
	now?: number,
): QuestDetail[] => {
	const filter = {
		questline_id: filters.questlineId,
		tag_names: toList(filters.tagNames ?? []),
		include_deleted: filters.includeDeleted ?? false,
	};
	const all = 0;
	return toArray(core.detail.list(db, all, filter, resolveNow(now))).map(
		core.encode.detail,
	) as QuestDetail[];
};
export const duplicateGroups = (quests: QuestDetail[]): { ids: number[]; title: string }[] =>
	toArray<[List<number>, string]>(core.groups.duplicates(toList(quests.map(toDetail)))).map(
		([ids, title]) => ({ ids: toArray(ids), title }),
	);

// Tags, rewards and unlocks
const ofQuest = 0;
const ofRepeatable = 1;
export const normalizeTagName = (name: string): string => core.tag.normalize(name);
export const replaceActiveQuestTags = (
	db: QuestlogDb,
	id: number,
	tagNames: string[],
	now: number,
): void => core.tag.replace(db, ofQuest, id, toList(tagNames), now);
export const replaceActiveRepeatableQuestTags = (
	db: QuestlogDb,
	id: number,
	tagNames: string[],
	now: number,
): void => core.tag.replace(db, ofRepeatable, id, toList(tagNames), now);
interface RewardDraft {
	kind: string;
	name: string;
	description?: string | null;
	quantity?: number | null;
}
const toRewardDrafts = (rewards: RewardDraft[]) =>
	toList(
		rewards.map(({ kind, name, description, quantity }) => ({
			new_kind: kind,
			new_name: name,
			new_description: description ?? undefined,
			new_quantity: quantity ?? undefined,
		})),
	);
export const replaceActiveQuestRewards = (
	db: QuestlogDb,
	id: number,
	rewards: RewardDraft[],
	now: number,
): void => core.reward.replace(db, ofQuest, id, toRewardDrafts(rewards), now);
export const replaceActiveRepeatableQuestRewards = (
	db: QuestlogDb,
	id: number,
	rewards: RewardDraft[],
	now: number,
): void => core.reward.replace(db, ofRepeatable, id, toRewardDrafts(rewards), now);
export const wouldCreateUnlockCycle = (db: QuestlogDb, from: number, to: number): boolean =>
	core.unlock.leads_to(db, to, from);

// Recurrence
const frequencies = ['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY'];
export const parseRRule = (text: string) => {
	const rule = core.recurrence.parse(text);
	const days = toArray<number>(rule.days);
	return {
		freq: frequencies[rule.frequency],
		interval: rule.interval as number,
		count: (rule.count ?? null) as number | null,
		until: (rule.until ?? null) as number | null,
		byDay: days.length ? days : null,
	};
};
const anchors = (rule: Module, tz: string | null | undefined, start: number, until: number) => {
	const found: number[] = [];
	core.recurrence.iter(rule, tz ?? undefined, start, until, (time: number) => found.push(time) > 0);
	return found;
};
export const generateAnchorsUntil = (
	quest: Pick<RepeatableQuest, 'rrule' | 'anchorAt'> & { tz?: string | null },
	until: number,
): number[] => anchors(core.recurrence.parse(quest.rrule), quest.tz, quest.anchorAt, until);
export const advanceAnchor = (anchorAt: number, freq: string, interval: number): number => {
	const rule = core.recurrence.parse(`FREQ=${freq};INTERVAL=${interval};COUNT=2`);
	return anchors(rule, null, anchorAt, 8.64e15)[1] as number;
};
export const startOfUtcDay = (time: number): number => core.calendar.day_of(time) * 86_400_000;
export const startOfUtcWeek = (time: number): number =>
	startOfUtcDay(time) - core.calendar.weekday(core.calendar.day_of(time)) * 86_400_000;

// Calendar times
export const parseCalendarTime = (
	value: unknown,
	field: string,
	now?: number,
	tz?: string,
): number => core.moment.read(value, `input.${field}`, resolveNow(now), tz);
export const normalizeCalendarInputs = <T>(input: T, now?: number): T =>
	core.moment.normalize(input, resolveNow(now));
export const parsePlainDue = (text: string, now?: number): number =>
	surfacing(() => core.dates.read(text, resolveNow(now)));
export const formatPlainDate = (time: number, full = false, now?: number): string =>
	core.dates.show(full, time, resolveNow(now));

// Due work and hooks
export interface DueOptions {
	within?: string;
	tags?: string[];
	limit?: number;
	claim?: string;
	release?: string;
}
export interface DueItem {
	kind: string;
	key: string;
	questId?: number;
	occurrenceAt?: number;
	dueAt: number;
	overdue: boolean;
	tags: string[];
}
export const selectDue = (
	db: QuestlogDb,
	{ tags, ...options }: DueOptions,
	now: number,
): { items: DueItem[]; hasMore: boolean; released?: boolean } =>
	core.encode.due(core.due.select(db, { ...options, tag_names: toList(tags ?? []) }, now));
export const dueWithin = (text: string): number => core.due.duration(text);
export const detectHookEvents = (
	db: QuestlogDb,
	now: number,
): { type: string; questId?: number }[] =>
	toArray<{ json: { type: string } }>(core.tick.detect(db, true, now)).map((event) => event.json);
export const parseHookHeaders = (lines: string[]): Record<string, string> =>
	core.hook.parse_headers(toList(lines));

// Tools
export const toolNames: string[] = toArray<{ name: string }>(core.tools.all).map(
	(tool) => tool.name,
);
export const translateToolError = (
	error: Error,
	{ summary, entities }: { summary?: string; entities?: ToolEntityRef[] } = {},
): ToolFailure =>
	core.tool.to_json(core.tool.complain(entities && toList(entities), summary, error.message));
export const validateInput = (declared: JsonSchema, value: unknown): string[] =>
	toArray(core.json_schema.validate(undefined, core.json_schema.of_json(declared), value));

const questStates = ['open', 'in_progress', 'done', 'abandoned'];
const markers = new Map<string, number>(
	toArray<number>(core.marker.all).map((marker) => [core.marker.id(marker), marker]),
);
const toMarker = (id: string | null | undefined) => (id ? markers.get(id) : undefined);
const toDetail = (quest: QuestDetail) => ({
	quest: toRecord(quest),
	state: quest.state ? questStates.indexOf(quest.state) : core.quest.state(toRecord(quest)),
	marker: toMarker(quest.markerId),
	effective_due_at: quest.effectiveDueAt ?? undefined,
	available: quest.available,
	tag_names: toList(quest.tagNames ?? []),
	rewards: 0,
	unlocks: 0,
	unlocked_by: 0,
});
export const toQuestRef = (quest: QuestDetail): ToolEntityRef =>
	core.tool.quest_ref(toDetail(quest));
export const toQuestListItem = (quest: QuestDetail): ToolListItem =>
	core.tool.quest_item(toDetail(quest));
export const toQuestlineRef = (questline: Questline): ToolEntityRef =>
	core.tool.questline_ref(toRecord(questline));
export const toQuestlineListItem = (questline: QuestlineDetail): ToolListItem =>
	core.tool.questline_item([toRecord(questline), { available: questline.availableQuests }]);
export const toRepeatableQuestRef = (repeatable: RepeatableQuest): ToolEntityRef =>
	core.tool.repeatable_ref(toRecord(repeatable));
export const toRepeatableAnchorListItem = (
	anchorAt: number,
	repeatable: RepeatableQuest,
): ToolListItem => core.tool.anchor_item([toRecord(repeatable), anchorAt]);
export const toRumorRef = (rumor: Rumor): ToolEntityRef => core.tool.rumor_ref(toRecord(rumor));
export const toRumorListItem = (rumor: Rumor): ToolListItem =>
	core.tool.rumor_item(toRecord(rumor));
export const toRewardRef = (reward: QuestReward): ToolEntityRef =>
	core.tool.reward_ref(toRecord(reward));
export const toSearchListItem = (hit: QuestlogSearchResult): ToolListItem =>
	core.tool.hit_item({
		kind: ['quest', 'rumor'].indexOf(hit.entityKind),
		id: hit.entityId,
		title: hit.title,
		snippet: hit.snippet,
		marker: toMarker(hit.markerId),
	});
export const inspectItemNext = ({ kind, id }: ToolEntityRef): ToolNextStepHint =>
	core.tool.inspect_next(undefined, kind, id);
export const reviewViewNext = (view: string): ToolNextStepHint => core.tool.review_next(view);
export const useToolNext = (
	tool: string,
	message: string,
	input: Record<string, unknown>,
): ToolNextStepHint => core.tool.use_next(tool, message, toList(Object.entries(input)));

// Opening databases
export const openForWriting = (path: string): QuestlogDb => core.opening.open_write(path)[0];
export const readSnapshot = <T>(path: string, run: (db: QuestlogDb) => T): T =>
	surfacing(() => core.opening.read(path, run));

// Command line
export interface CliArgument {
	name: string;
	type: 'string' | 'number' | 'integer' | 'boolean';
	short?: string;
	enum?: string[];
	repeated?: boolean;
	required?: boolean;
	file?: boolean;
}
export interface CliSpec {
	flags?: CliArgument[];
	positionals?: CliArgument[];
}
const toSpec = (spec: CliSpec) => {
	const declare = (argument: CliArgument) => ({
		name: argument.name,
		short: argument.short,
		kind: ['string', 'number', 'integer', 'boolean'].indexOf(argument.type),
		repeated: argument.repeated ?? false,
		required: argument.required ?? false,
		description: '',
		enum: toList(argument.enum ?? []),
		file: argument.file ?? false,
	});
	return {
		command: 'test',
		about: '',
		flags: toList((spec.flags ?? []).map(declare)),
		positionals: toList((spec.positionals ?? []).map(declare)),
	};
};
export const parseCliArgs = (argv: string[], spec: CliSpec): Record<string, unknown> =>
	surfacing(() =>
		Object.fromEntries(toArray<[string, unknown]>(core.args.parse(toList(argv), toSpec(spec)))),
	);
export const renderCliHelp = (spec: CliSpec): string => core.args.help(toSpec(spec));
/** The tool input that a plain command makes of its arguments. */
export const commandInput = (
	name: string,
	values: Record<string, unknown>,
): Record<string, unknown> => {
	const command = core.commands.find(name);
	return JSON.parse(JSON.stringify(core.commands.input(command, toList(Object.entries(values)))));
};
/** What a plain command prints for a tool's result. */
export const renderPlainResult = (result: object, db: QuestlogDb): string =>
	core.plain.result(db, result);
export const renderDue = (result: object): string => core.plain.due(result);
export const enrichPlainJson = <T>(value: T): T => core.plain.with_dates(value);
export const editDistance = (a: string, b: string): number => core.distance.between(a, b);
export const textOutput = (value: unknown): string => core.readable.show(value);
export const renderSkillMarkdown = (): string => core.skill.markdown();

// MCP
export const questlogOwnedMcpServer = (options: { dbPath: string }) => {
	const [server, close] = core.mcp_api.own(options);
	return { server: server as McpServer, close: close as () => void };
};
