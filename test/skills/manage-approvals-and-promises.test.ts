import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { skills, tools } from '@ghostpaw/questlog';
import {
	createSkillTestDb,
	expectSkillAvoidsDirectApi,
	expectSkillMentionsTools,
	expectSuccess,
} from '../support/tools.ts';

const { organizeWorkTool, planQuestTool, reviewQuestlogTool, shapeWorkTool } = tools;
const { manageApprovalsAndPromisesSkill } = skills;

describe('manageApprovalsAndPromisesSkill', () => {
	it('models approvals as real work with unlocks and timing pressure', async () => {
		expectSkillMentionsTools(manageApprovalsAndPromisesSkill, [
			'shape_work',
			'organize_work',
			'plan_quest',
			'review_questlog',
		]);
		expectSkillAvoidsDirectApi(manageApprovalsAndPromisesSkill, [
			'createQuest',
			'addUnlock',
			'listDueSoonQuests',
		]);

		const db = await createSkillTestDb();
		const approval = expectSuccess(
			shapeWorkTool.handler(db, {
				action: 'create_quest',
				quest: { title: 'Get budget approval', objective: 'Get explicit budget approval.' },
			}),
		);
		const delivery = expectSuccess(
			shapeWorkTool.handler(db, {
				action: 'create_quest',
				quest: { title: 'Start vendor work', objective: 'Start vendor work after approval.' },
			}),
		);

		expectSuccess(
			organizeWorkTool.handler(db, {
				action: 'add_unlock',
				fromQuestId: approval.data.quest?.id ?? 0,
				toQuestId: delivery.data.quest?.id ?? 0,
			}),
		);
		expectSuccess(
			planQuestTool.handler(db, {
				action: 'set_time',
				questId: approval.data.quest?.id ?? 0,
				dueAt: '1970-01-01T00:00:00.100Z',
				now: 1,
			}),
		);

		const dueSoon = expectSuccess(
			reviewQuestlogTool.handler(db, {
				view: 'quests.due_soon',
				now: 50,
			}),
		);
		const blocked = expectSuccess(
			reviewQuestlogTool.handler(db, {
				view: 'quests.blocked',
				now: 50,
			}),
		);
		strictEqual(dueSoon.data.count, 1);
		strictEqual(blocked.data.count, 1);
	});
});
