import assert from 'node:assert/strict';
import { test } from 'node:test';
import { tools, write } from '@ghostpaw/questlog';
import { createInitializedQuestlogDb } from '../support/db.ts';

test('bare handlers write nothing for actions and kinds that do not exist', async () => {
	const db = await createInitializedQuestlogDb();
	const template = { title: 'Rent', objective: 'pay', rrule: 'FREQ=DAILY', anchorAt: 1 };
	write.captureRumor(db, { title: 'Milk is out' });
	write.createQuest(db, { title: 'Tea', objective: 'brew' });
	write.createRepeatableQuest(db, { ...template, rewards: [{ kind: 'item', name: 'cake' }] });
	const target = { kind: 'repeatable_quest', id: 1 };
	const inputs: [keyof typeof tools, object][] = [
		['retireWorkToolHandler', { action: 'hide', target: { kind: 'task', id: 1 } }],
		['retireWorkToolHandler', { action: 'show', target }],
	];
	for (const action of ['complete', '', undefined, null]) {
		inputs.push(
			['rewardWorkToolHandler', { action, target }],
			['tagWorkToolHandler', { action, target: { kind: 'quest', id: 1 }, tagNames: ['b'] }],
			['shapeWorkToolHandler', { action, rumorId: 1, title: 'new' }],
			['runQuestToolHandler', { action, questId: 1, outcome: 'done' }],
			['planQuestToolHandler', { action, questId: 1, dueAt: 9 }],
			['organizeWorkToolHandler', { action, toQuestId: 1, fromQuestIds: [] }],
			['manageRepeatableToolHandler', { action, repeatableQuestId: 1, title: 'new' }],
		);
	}
	const changes = () => db.prepare('SELECT total_changes() AS n').get()?.n;
	const before = changes();
	for (const [name, input] of inputs) {
		const handler = tools[name] as unknown as (db: unknown, input: object) => { ok: boolean };
		assert.equal(handler(db, input).ok, false, `${name} ${JSON.stringify(input)}`);
	}
	assert.equal(changes(), before);
	db.close();
});

test('bare handlers refuse a time zone that is no text', async () => {
	const db = await createInitializedQuestlogDb();
	const quest = { title: 'Tea', objective: 'brew' };
	for (const tz of [null, 5]) {
		const input = { action: 'create_quest', quest, tz } as never;
		assert.match(JSON.stringify(tools.shapeWorkToolHandler(db, input)), /expected IANA time zone/);
	}
	db.close();
});

test('the bare review handler shows nothing for an unknown view', async () => {
	const db = await createInitializedQuestlogDb();
	write.createQuest(db, { title: 'Tea', objective: 'brew' });
	const { summary } = tools.reviewQuestlogToolHandler(db, { view: 'odd' } as never);
	assert.equal(summary, 'No items are currently in the `odd` view.');
	db.close();
});
