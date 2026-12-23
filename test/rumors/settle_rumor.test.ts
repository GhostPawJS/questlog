import { deepStrictEqual, strictEqual } from 'node:assert/strict';
import { beforeEach, describe, it } from 'node:test';
import type { QuestlogDb } from '@ghostpaw/questlog';
import { read, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { getRumorDetail } = read;
const { captureRumor, settleRumor } = write;

let db: QuestlogDb;

beforeEach(async () => {
	db = await createInitializedQuestlogDb();
});

describe('settleRumor', () => {
	it('settles a rumor into a questline and quests', () => {
		const rumor = captureRumor(db, { title: 'Website redesign', now: 100 });
		const result = settleRumor(db, rumor.id, {
			settledAt: 200,
			questline: { title: 'Website Redesign', now: 200 },
			quests: [
				{ title: 'Rewrite landing page', objective: 'Produce a new landing page', tags: ['web'] },
				{ title: 'Refresh visuals', objective: 'Create new visuals', tags: ['design'] },
			],
		});

		strictEqual(result.rumor.settledAt, 200);
		strictEqual(result.questline?.title, 'Website Redesign');
		strictEqual(result.quests.length, 2);
		deepStrictEqual(
			result.quests.map((quest) => quest.sourceRumorId),
			[rumor.id, rumor.id],
		);
		deepStrictEqual(
			result.quests.map((quest) => quest.questlineId),
			[result.questline?.id, result.questline?.id],
		);

		const detail = getRumorDetail(db, rumor.id);
		strictEqual(detail.state, 'settled');
		deepStrictEqual(
			detail.outputs.map((output) => output.entityKind),
			['quest', 'quest', 'questline'],
		);
	});
});
