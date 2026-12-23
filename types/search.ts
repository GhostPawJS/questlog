import type { MarkerId } from './markers.ts';

/**
 * Search result across questlog content.
 */
interface QuestlogSearchResult {
	entityKind: 'quest' | 'rumor';
	entityId: number;
	title: string;
	snippet: string;
	markerId: MarkerId | null;
}

export type { QuestlogSearchResult };
