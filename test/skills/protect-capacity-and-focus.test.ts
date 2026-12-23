import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { skills, tools } from '@ghostpaw/questlog';
import {
	createSkillTestDb,
	expectSkillAvoidsDirectApi,
	expectSkillMentionsTools,
	expectSuccess,
} from '../support/tools.ts';

const { planQuestTool, reviewQuestlogTool, runQuestTool, shapeWorkTool } = tools;
const { protectCapacityAndFocusSkill } = skills;

describe('protectCapacityAndFocusSkill', () => {
	it('uses review to see current load and planning to rebalance it', async () => {
		expectSkillMentionsTools(protectCapacityAndFocusSkill, [
			'review_questlog',
			'plan_quest',
			'run_quest',
		]);
		expectSkillAvoidsDirectApi(protectCapacityAndFocusSkill, [
			'listInProgressQuests',
			'listScheduledNow',
			'startQuest',
		]);

		const db = await createSkillTestDb();
		const quest = expectSuccess(
			shapeWorkTool.handler(db, {
				action: 'create_quest',
				quest: {
					title: 'Focus block',
					objective: 'Work on the highest-priority item.',
					scheduledStartAt: '1970-01-01T00:00:00.100Z',
					scheduledEndAt: '1970-01-01T00:00:00.200Z',
					now: 1,
				},
			}),
		);

		expectSuccess(
			runQuestTool.handler(db, {
				action: 'start',
				questId: quest.data.quest?.id ?? 0,
				startedAt: 110,
			}),
		);

		const inProgress = expectSuccess(
			reviewQuestlogTool.handler(db, {
				view: 'quests.in_progress',
				now: 150,
			}),
		);
		strictEqual(inProgress.data.count, 1);

		const rebalanced = expectSuccess(
			planQuestTool.handler(db, {
				action: 'set_time',
				questId: quest.data.quest?.id ?? 0,
				notBeforeAt: 300,
				now: 150,
			}),
		);
		strictEqual(rebalanced.data.quest.notBeforeAt, 300);
	});
});
