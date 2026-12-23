interface DueItem {
	kind: 'quest' | 'occurrence';
	key: string;
	questId?: number;
	repeatableId?: number;
	occurrenceAt?: number;
	title: string;
	dueAt: number;
	overdue: boolean;
	tags: string[];
}

interface DueInput {
	within?: string;
	tags?: string[];
	limit?: number;
	claim?: string;
	release?: string;
}

export type { DueInput, DueItem };
