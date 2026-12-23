/** The `markers` namespace: what deserves attention, and how it is shown. */
import type { QuestState } from './quests.ts';
import type { RumorState } from './rumors.ts';

type MarkerId =
	| 'attention.available'
	| 'attention.available.repeatable'
	| 'attention.available.future'
	| 'progress.incomplete'
	| 'progress.complete';

interface MarkerDefinition {
	id: MarkerId;
	family: 'attention' | 'progress';
	symbol: '!' | '?';
	wowColor: 'yellow' | 'blue' | 'gray';
	label: string;
	plainText: string;
	ttyText: string;
	htmlClass: string;
}

interface DeriveQuestMarkerIdInput {
	state: QuestState;
	available: boolean;
	hasUnclaimedReward: boolean;
	notBeforeAt: number | null;
	blockerCount: number;
	now: number;
}

declare function deriveQuestMarkerId({
	state,
	available,
	hasUnclaimedReward,
	notBeforeAt,
	blockerCount,
	now,
}: DeriveQuestMarkerIdInput): MarkerId | null;

interface DeriveRumorMarkerIdInput {
	state: RumorState;
}

declare function deriveRumorMarkerId({ state }: DeriveRumorMarkerIdInput): MarkerId | null;

declare const markerLookup: {
	'attention.available': {
		id: 'attention.available';
		family: 'attention';
		symbol: '!';
		wowColor: 'yellow';
		label: string;
		plainText: string;
		ttyText: string;
		htmlClass: string;
	};
	'attention.available.repeatable': {
		id: 'attention.available.repeatable';
		family: 'attention';
		symbol: '!';
		wowColor: 'blue';
		label: string;
		plainText: string;
		ttyText: string;
		htmlClass: string;
	};
	'attention.available.future': {
		id: 'attention.available.future';
		family: 'attention';
		symbol: '!';
		wowColor: 'gray';
		label: string;
		plainText: string;
		ttyText: string;
		htmlClass: string;
	};
	'progress.incomplete': {
		id: 'progress.incomplete';
		family: 'progress';
		symbol: '?';
		wowColor: 'gray';
		label: string;
		plainText: string;
		ttyText: string;
		htmlClass: string;
	};
	'progress.complete': {
		id: 'progress.complete';
		family: 'progress';
		symbol: '?';
		wowColor: 'yellow';
		label: string;
		plainText: string;
		ttyText: string;
		htmlClass: string;
	};
};

export { deriveQuestMarkerId, deriveRumorMarkerId, markerLookup };
export type { DeriveQuestMarkerIdInput, DeriveRumorMarkerIdInput, MarkerDefinition, MarkerId };
