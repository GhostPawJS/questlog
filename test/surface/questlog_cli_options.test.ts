import assert from 'node:assert/strict';
import { test } from 'node:test';
import { cliFixture } from '../support/cli.ts';

test('questlog plain add, search, show and not found use a file database', async (t) => {
	const { run } = cliFixture(t);
	const invoke = async (args: string[]) => {
		const { code, out } = await run([...args, '--json']);
		return { code, result: JSON.parse(out) };
	};
	const added = await invoke(['add', '--title', 'Deploys happen on Tuesdays']);
	assert.equal(added.code, 0);
	assert.equal(added.result.ok, true);
	const found = await invoke(['search', 'deploys']);
	assert.equal(found.code, 0);
	const id = found.result.data.items[0].id;
	assert.equal((await invoke(['show', String(id)])).code, 0);
	const missing = await invoke(['show', '99999']);
	assert.equal(missing.result.ok, false);
	assert.notEqual(missing.code, 0);
});
