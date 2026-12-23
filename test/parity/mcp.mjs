// Sends the same MCP conversation to two servers and compares every reply line.
// A native candidate needs FROZEN_CLOCK, see cli.mjs.
// Usage: node test/parity/mcp.mjs <candidate> <reference.js>
import { spawnSync } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

const [candidate, reference] = process.argv.slice(2, 4).map((path) => resolve(path));
const frozen = new URL('./frozen_clock.mjs', import.meta.url).pathname;
const meta = {
	'io.modelcontextprotocol/protocolVersion': '2026-07-28',
	'io.modelcontextprotocol/clientCapabilities': {},
};
const request = (method, params, id = 1) =>
	JSON.stringify({ jsonrpc: '2.0', id, method, ...(params === undefined ? {} : { params }) });
const call = (name, args, extra = {}) =>
	request('tools/call', { name, ...(args === undefined ? {} : { arguments: args }), ...extra });
const add = (title, more = {}) =>
	call('shape_work', { action: 'create_quest', quest: { title, objective: title, ...more } });
const before = [
	request('tools/list'),
	request('ping'),
	request('initialize', { protocolVersion: 'x' }),
	'nope',
	'',
	'[]',
	'1',
	'{}',
	'{"jsonrpc":"2.0","method":"x"}',
	'{"jsonrpc":"2.0","id":{},"method":"x"}',
	'{"jsonrpc":"2.0","id":null,"method":"ping"}',
	request('ping', []),
	request('ping', 5),
];
const on = (kind, id) => ({ target: { kind, id } });
const calls = [
	add('Write the report', { dueAt: 'tomorrow', tags: ['Work'] }),
	add('Maria: likes tea \ud83d\ude00', { scheduledStartAt: '2026-06-01T10:00Z' }),
	add(''),
	add('x', { dueAt: 5 }),
	add('x', { tags: 'zz' }),
	call('capture_rumor', { title: 'Someone said', details: 'é' }),
	call('search_questlog', { query: 'report' }),
	call('search_questlog', { query: 'zzz' }),
	call('search_questlog', {}),
	call('search_questlog'),
	call('search_questlog', null),
	call('search_questlog', { query: 'report', limit: 1, extra: [1, { a: undefined }] }),
	call('search_questlog', { query: '"', fts: true }),
	call('inspect_questlog_item', on('quest', 1)),
	call('inspect_questlog_item', { ...on('quest', 1), detailLevel: 'full' }),
	call('inspect_questlog_item', on('rumor', 1)),
	call('inspect_questlog_item', on('quest', 77)),
	call('inspect_questlog_item', on('quest', '1')),
	call('review_questlog', { view: 'quests.open' }),
	call('review_questlog', { view: 'quests.scheduled_for_day' }),
	call('review_questlog', { view: 'nope' }),
	call('run_quest', { action: 'start', questId: 1 }),
	call('run_quest', { action: 'finish', questId: 1 }),
	call('run_quest', { action: 'finish', questId: 1, outcome: 'Sent' }),
	call('run_quest', { action: 'finish', questId: 1, outcome: 'Sent' }),
	call('run_quest', { action: 'nope' }),
	call('plan_quest', { action: 'reschedule' }),
	call('organize_work', { action: 'link_unlock', fromQuestId: 2, toQuestId: 2 }),
	call('manage_repeatable', {
		action: 'create',
		repeatableQuest: { title: 'r', objective: 'o', rrule: 'FREQ=DAILY', anchorAt: 1779900000000 },
	}),
	call('manage_repeatable', { action: 'spawn_due' }),
	call('tag_work', { action: 'tag', ...on('quest', 2), tags: ['a', 'B'] }),
	call('reward_work', { action: 'nope' }),
	call('retire_work', { action: 'delete' }),
	call('due', { within: '3d' }),
	call('due', { within: 'x' }),
	call('manage_hooks', { action: 'list' }),
	call('manage_hooks', { action: 'remove', id: 4 }),
	call('manage_hooks', { action: 'tick', dry_run: true }),
	call('manage_hooks', { action: 'deliveries' }),
	call('nope', {}),
	request('tools/call', {}),
	request('tools/call'),
	request('resources/list'),
	request('ping', {}, 'text'),
	request('ping', {}, 1.5),
	call('search_questlog', { query: 'report' }, { _meta: meta }),
	request('tools/list', { _meta: meta }),
	request('server/discover', { _meta: meta }),
	request('server/discover'),
	request('initialize', { _meta: meta }),
	request('ping', { _meta: { ...meta, 'io.modelcontextprotocol/protocolVersion': '1999' } }),
	request('ping', { _meta: { 'io.modelcontextprotocol/protocolVersion': '2025-06-18' } }),
	request('ping', { _meta: { 'io.modelcontextprotocol/protocolVersion': 5 } }),
];
let failures = 0;
let total = 0;
for (const [label, db] of [
	['file', ['--db', 'x/questlog.db']],
	['memory', ['--db', ':memory:']],
]) {
	const lines = [...before, ...calls].join('\n');
	const [a, b] = [candidate, reference].map((file) => {
		const cwd = mkdtempSync(join(tmpdir(), 'questlog-mcp-'));
		const [bin, args] = file.endsWith('.js')
			? [process.execPath, ['--import', frozen, file]]
			: [file, []];
		const result = spawnSync(bin, [...args, ...db, 'mcp'], {
			cwd,
			input: lines,
			encoding: 'utf8',
			env: {
				PATH: process.env.PATH,
				HOME: cwd,
				TZ: 'UTC',
				QUESTLOG_TEST_NOW: '1780000000000',
				DYLD_INSERT_LIBRARIES: process.env.FROZEN_CLOCK ?? '',
				LD_PRELOAD: process.env.FROZEN_CLOCK ?? '',
			},
		});
		rmSync(cwd, { recursive: true });
		return { lines: result.stdout.split('\n'), stderr: result.stderr, status: result.status };
	});
	total += b.lines.length;
	for (let index = 0; index < Math.max(a.lines.length, b.lines.length); index++) {
		if (a.lines[index] === b.lines[index]) continue;
		if (++failures > 8) break;
		const [x, y] = [a.lines[index] ?? '', b.lines[index] ?? ''];
		let at = 0;
		while (x[at] === y[at]) at++;
		console.log(
			`✗ ${label} line ${index} at ${at}\n  new: ${x.slice(Math.max(0, at - 80), at + 160)}\n  old: ${y.slice(Math.max(0, at - 80), at + 160)}`,
		);
	}
	if (a.stderr !== b.stderr || a.status !== b.status) {
		failures++;
		console.log(
			`✗ ${label} stderr/status\n  new: ${a.status} ${a.stderr}\n  old: ${b.status} ${b.stderr}`,
		);
	}
}
console.log(`${total} replies, ${failures} differences`);
process.exitCode = failures ? 1 : 0;
