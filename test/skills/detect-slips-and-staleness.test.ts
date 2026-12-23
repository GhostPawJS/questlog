import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { skills, tools } from '@ghostpaw/questlog';
import {
	createSkillTestDb,
	expectSkillAvoidsDirectApi,
	expectSkillMentionsTools,
	expectSuccess,
} from '../support/tools.ts';

const { planQuestTool, reviewQuestlogTool, shapeWorkTool } = tools;
const { detectSlipsAndStalenessSkill } = skills;

describe('detectSlipsAndStalenessSkill', () => {
	it('finds overdue work and repairs timing drift with planning changes', async () => {
		expectSkillMentionsTools(detectSlipsAndStalenessSkill, [
			'review_questlog',
			'inspect_questlog_item',
			'plan_quest',
			'run_quest',
		]);
		expectSkillAvoidsDirectApi(detectSlipsAndStalenessSkill, [
			'listOverdueQuests',
			'getQuestDetail',
			'planQuestTime',
		]);

		const db = await createSkillTestDb();
		const quest = expectSuccess(
			shapeWorkTool.handler(db, {
				action: 'create_quest',
				quest: {
					title: 'Repair timeline',
					objective: 'Fix the project timeline.',
					dueAt: '1970-01-01T00:00:00.100Z',
					now: 1,
				},
			}),
		);

		const overdue = expectSuccess(
			reviewQuestlogTool.handler(db, {
				view: 'quests.overdue',
				now: 200,
			}),
		);
		strictEqual(overdue.data.count, 1);

		const replanned = expectSuccess(
			planQuestTool.handler(db, {
				action: 'set_time',
				questId: quest.data.quest?.id ?? 0,
				dueAt: '1970-01-01T00:00:01.000Z',
				now: 200,
			}),
		);
		strictEqual(replanned.data.quest.dueAt, 1000);
	});
});
