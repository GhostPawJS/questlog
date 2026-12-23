/**
 * A normalized cross-cutting label for concrete quests.
 */
interface Tag {
	id: number;
	name: string;
	normalizedName: string;
	createdAt: number;
	deletedAt: number | null;
}

export type { Tag };
