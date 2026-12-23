import { deepStrictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { inspectItemNext, reviewViewNext, useToolNext } from '../support/core.ts';

describe('tool_next helpers', () => {
	it('builds inspect-item and review-view hints with suggested input', () => {
		deepStrictEqual(inspectItemNext({ kind: 'quest', id: 7 }), {
			kind: 'inspect_item',
			message: 'Inspect quest 7 for full detail.',
			tool: 'inspect_questlog_item',
			suggestedInput: {
				target: {
					kind: 'quest',
					id: 7,
				},
			},
		});
		deepStrictEqual(reviewViewNext('quests.available'), {
			kind: 'review_view',
			message: 'Review the `quests.available` operational view next.',
			tool: 'review_questlog',
			suggestedInput: {
				view: 'quests.available',
			},
		});
	});

	it('builds use-tool hints', () => {
		deepStrictEqual(useToolNext('shape_work', 'Create the quest.', { action: 'create_quest' }), {
			kind: 'use_tool',
			message: 'Create the quest.',
			tool: 'shape_work',
			suggestedInput: { action: 'create_quest' },
		});
	});
});
