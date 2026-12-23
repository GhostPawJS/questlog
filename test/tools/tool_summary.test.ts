import { strictEqual } from 'node:assert/strict';
import { it } from 'node:test';
import { tools } from '@ghostpaw/questlog';
import { createToolTestDb, expectSuccess } from '../support/tools.ts';

const { captureRumorTool, retireWorkTool, runQuestTool, searchQuestlogTool, shapeWorkTool } = tools;

it('summaries name what was found, created, updated and hidden', async () => {
	const db = await createToolTestDb();
	const found = () => searchQuestlogTool.handler(db, { query: 'memo' }).summary;
	const create = (title: string) =>
		expectSuccess(
			shapeWorkTool.handler(db, {
				action: 'create_quest',
				quest: { title, objective: 'Write it.' },
			}),
		);
	strictEqual(found(), 'No matching questlog items were found.');
	strictEqual(create('Draft memo').summary, 'Created quest `Draft memo`.');
	strictEqual(found(), 'Found 1 match.');
	create('Send memo');
	// Published this way since the first release.
	strictEqual(found(), 'Found 2 matchs.');
	strictEqual(
		captureRumorTool.handler(db, { title: 'Old lead' }).summary,
		'Captured rumor `Old lead`.',
	);
	strictEqual(
		runQuestTool.handler(db, { action: 'start', questId: 1 }).summary,
		'Started quest `Draft memo`.',
	);
	const hide = () =>
		retireWorkTool.handler(db, { action: 'hide', target: { kind: 'rumor', id: 1 } }).summary;
	strictEqual(hide(), 'Hid rumor 1.');
});
