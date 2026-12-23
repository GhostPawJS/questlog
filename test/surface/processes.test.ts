/** What only a real process shows, on both builds. */
import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { cliFixture } from '../support/cli.ts';

const request = (id: number, method: string, params: object = {}) =>
	`${JSON.stringify({ jsonrpc: '2.0', id, method, params })}\n`;
const call = (id: number, name: string, input: object) =>
	request(id, 'tools/call', { name, arguments: input });
const session = [
	request(1, 'initialize', { protocolVersion: '2025-06-18', capabilities: {} }),
	'not json\n',
	call(2, 'capture_rumor', { title: 'Tea is out' }),
	call(3, 'search_questlog', { query: 'tea' }),
	call(4, 'manage_hooks', { action: 'list' }),
	request(5, 'tools/list'),
].join('');
const check = (out: string) => {
	const replies = out
		.trim()
		.split('\n')
		.map((line) => JSON.parse(line));
	assert.equal(replies.length, 6);
	assert.equal(replies[1].error.code, -32700);
	assert.equal(replies.find(({ id }) => id === 3).result.structuredContent.ok, true);
	assert.equal(replies.find(({ id }) => id === 5).result.tools.length, 14);
};

test('mcp serves a session on files and in memory', async (t) => {
	const { run } = cliFixture(t);
	const served = await run(['mcp'], { input: session });
	assert.equal(served.code, 0, served.err);
	check(served.out);
	const memory = await run(['mcp'], { input: session, env: { GHOSTPAW_QUESTLOG_DB: ':memory:' } });
	assert.equal(memory.code, 0, memory.err);
});

test('the MCP entry of the package serves the same session', (t) => {
	const { path } = cliFixture(t);
	const server = fileURLToPath(new URL('../../dist/mcp-server.js', import.meta.url));
	for (const db of [path, ':memory:']) {
		const { status, stdout, stderr } = spawnSync(process.execPath, [server, '--db', db], {
			input: session,
			encoding: 'utf8',
		});
		assert.equal(status, 0, stderr);
		check(stdout);
	}
});

test('show names each kind of item', async (t) => {
	const { run } = cliFixture(t);
	const calls = [
		['capture_rumor', { title: 'Tea is out' }],
		['shape_work', { action: 'create_questline', questline: { title: 'Pantry' } }],
		[
			'manage_repeatable',
			{
				action: 'create',
				repeatableQuest: {
					title: 'Water plants',
					objective: 'All of them',
					rrule: 'FREQ=WEEKLY',
					anchorAt: 1.8e12,
				},
			},
		],
	] as const;
	for (const [name, input] of calls) {
		const made = await run(['call', name, JSON.stringify(input), '--json']);
		assert.equal(made.code, 0, made.out + made.err);
	}
	for (const [item, title] of [
		['rumor:1', 'Tea is out'],
		['questline:1', 'Pantry'],
		['repeatable:1', 'Water plants'],
	]) {
		const shown = await run(['show', String(item)]);
		assert.equal(shown.code, 0, shown.err);
		assert.ok(shown.out.includes(String(title)), shown.out);
	}
	assert.equal((await run(['show', 'quest:1'])).code, 3);
});
