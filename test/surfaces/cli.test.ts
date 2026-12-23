import assert from 'node:assert/strict';
import { existsSync, writeFileSync } from 'node:fs';
import { test } from 'node:test';
import { cliFixture, runCli } from '../support/cli.ts';

const quest = { action: 'create_quest', quest: { title: 'Tabs', objective: 'Use them' } };

test('informational commands do not open a database', async (t) => {
	const { run, path } = cliFixture(t);
	for (const args of [
		[],
		['--help'],
		['-h'],
		['help'],
		['--version'],
		['-v'],
		['tools'],
		['tools', '--json'],
		['describe', 'search-questlog'],
		['describe', 'search_questlog'],
		['skill'],
	]) {
		const result = await run(args);
		assert.equal(result.code, 0, args.join(' '));
		assert.ok(result.out);
	}
	assert.equal(existsSync(path), false);
});

test('CLI coerces schema flags, aliases, arrays, objects and global options', async (t) => {
	const { run, path } = cliFixture(t);
	const created = await runCli([
		'shape-work',
		'--action',
		'create_quest',
		'--quest',
		JSON.stringify(quest.quest),
		'--db',
		path,
		'--compact',
		'--json',
	]);
	assert.equal(created.code, 0, created.err);
	assert.equal(created.out.trim().split('\n').length, 1);
	assert.equal(JSON.parse(created.out).data.quest.objective, 'Use them');
	for (const tags of [
		['--tag-names', 'a', '--tag-names', 'b'],
		['--tag_names', '["a","b"]'],
		['--tagNames=a', '--tag-names=b'],
	]) {
		const tagged = await run([
			'tag_work',
			'--action=replace',
			'--target',
			'{"kind":"quest","id":1}',
			...tags,
		]);
		assert.equal(tagged.code, 0, tagged.err);
		assert.deepEqual(
			JSON.parse((await run(['show', '1', '--json'])).out).data.item.detail.tagNames,
			['a', 'b'],
		);
	}
	const plan = ['plan_quest', '--action', 'set_time', '--quest-id', '1'];
	const planned = await run([...plan, '--due-at', '5000000000000', '--all-day']);
	assert.equal(planned.code, 0, planned.err);
	const { dueAt, allDay } = JSON.parse(planned.out).data.quest;
	assert.deepEqual([dueAt, allDay], [5e12, true]);
});

test('CLI JSON args and stdin, errors, clarification and usage exit codes', async (t) => {
	const { run, path } = cliFixture(t);
	const input = JSON.stringify(quest);
	for (const value of ['[]', '{}', '{"action":"create_quest","quest":"wrong"}']) {
		const result = await run(['call', 'shape_work', value]);
		assert.equal(result.code, 2);
		assert.ok(result.err);
		assert.equal(JSON.parse(result.out).error.code, 'invalid_input');
	}
	const malformed = await run(['call', 'shape_work', '{']);
	assert.equal(malformed.code, 1);
	assert.ok(malformed.err);
	assert.equal(malformed.out, '');
	assert.equal(existsSync(path), false);
	for (const args of [
		['call', 'shape_work', input],
		['call', 'shape-work', '-'],
		['call', 'shape_work'],
	])
		assert.equal((await run(args, { input })).code, 0);
	const start = (questId: number) =>
		run(['call', 'run_quest', JSON.stringify({ action: 'start', questId })]);
	assert.equal((await start(1)).code, 0);
	assert.equal((await start(99)).code, 3);
	assert.equal((await run(['call', 'run_quest', '{"action":"finish","questId":1}'])).code, 3);
	for (const args of [['unknown'], ['run_quest', '--bad', '1'], ['run_quest', '--questId']])
		assert.equal((await run(args)).code, 2);
	assert.equal((await runCli(['--db'])).code, 2);
});

test('unexpected failures exit 1 and leave the file alone', async (t) => {
	const { run, path } = cliFixture(t);
	writeFileSync(path, 'this is not a database, and it is long enough to be read as one'.repeat(20));
	for (const args of [
		['add', 'Tabs'],
		['call', 'shape_work', JSON.stringify(quest)],
	]) {
		const result = await run(args);
		assert.equal(result.code, 1);
		assert.match(result.err, /not a database/);
	}
});

test('direct tool boolean validation names the rejected value', async (t) => {
	const { run } = cliFixture(t);
	const result = await run(['plan_quest', '--questId', '1', '--allDay', 'maybe']);
	assert.notEqual(result.code, 0);
	assert.match(result.err, /Expected true or false: maybe/);
});
