/** What only a real process shows, on both builds. */
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { once } from 'node:events';
import { createServer } from 'node:http';
import type { AddressInfo } from 'node:net';
import { DatabaseSync } from 'node:sqlite';
import { type TestContext, test } from 'node:test';
import { fileURLToPath } from 'node:url';
import { cliFixture, program } from '../support/cli.ts';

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

const start = (path: string, ...args: string[]) =>
	spawn(program[0], [...program.slice(1), '--db', path, ...args], { stdio: 'ignore' });

/** Answers `/fast` at once and `/slow` after a while; [slow] resolves when that one is asked. */
async function receiver(t: TestContext) {
	let ask = () => {};
	const slow = new Promise<void>((resolve) => {
		ask = resolve;
	});
	const server = createServer((request, response) => {
		if (request.url === '/fast') return response.end();
		ask();
		setTimeout(() => response.end(), 3000).unref();
	}).listen(0, '127.0.0.1');
	t.after(() => server.close().closeAllConnections());
	await once(server, 'listening');
	return { slow, url: `http://127.0.0.1:${(server.address() as AddressInfo).port}` };
}

test('a delivery is recorded while another one still waits for its answer', async (t) => {
	const { run, path } = cliFixture(t);
	const { slow, url } = await receiver(t);
	for (const place of ['slow', 'fast']) await run(['hook', 'add', `${url}/${place}`]);
	await run(['capture_rumor', '--title', 'Tea is out']);
	const tick = start(path, 'tick', '--json');
	const over = once(tick, 'close');
	await slow;
	const db = new DatabaseSync(path, { readOnly: true, timeout: 5000 });
	t.after(() => db.close());
	const states = () =>
		db
			.prepare('SELECT status FROM hook_deliveries ORDER BY target_id')
			.all()
			.map(({ status }) => status);
	const patience = Date.now() + 2500;
	while (states()[1] === 'pending' && Date.now() < patience)
		await new Promise((resolve) => setTimeout(resolve, 20));
	assert.deepEqual(states(), ['pending', 'delivered']);
	assert.deepEqual(await over, [0, null]);
	assert.deepEqual(states(), ['delivered', 'delivered']);
});

test('watch finishes its round however often it is asked to stop', async (t) => {
	if (process.platform === 'win32') return;
	const { run, path } = cliFixture(t);
	const { slow, url } = await receiver(t);
	await run(['hook', 'add', `${url}/slow`]);
	await run(['capture_rumor', '--title', 'Tea is out']);
	const watch = start(path, 'watch', '--interval', '5');
	const over = once(watch, 'close');
	await slow;
	for (let i = 0; i < 2; i++) {
		watch.kill('SIGINT');
		await new Promise((resolve) => setTimeout(resolve, 200));
	}
	assert.deepEqual(await over, [0, null]);
});

test('a database that stays locked is an error of the command', async (t) => {
	const { run, path } = cliFixture(t);
	await run(['add', 'Tea']);
	const db = new DatabaseSync(path);
	t.after(() => db.close());
	db.exec('BEGIN IMMEDIATE');
	const { code, out, err } = await run(['add', 'Milk', '--json']);
	assert.deepEqual({ code, out, err }, { code: 1, out: '', err: 'Error: database is locked\n' });
});

test('a weekly repetition since 1900 is followed to its end', async (t) => {
	const { run } = cliFixture(t);
	const repeatableQuest = {
		title: 'Wind the clock',
		objective: 'All the way',
		rrule: 'FREQ=WEEKLY;BYDAY=MO',
		anchorAt: Date.UTC(1900, 0, 1),
	};
	const input = JSON.stringify({ action: 'create', repeatableQuest });
	assert.equal((await run(['call', 'manage_repeatable', input])).code, 0);
	const { code, out, err } = await run(['tick', '--dry-run']);
	assert.equal(code, 0, err);
	assert.match(out, /^6\d{3} events found/);
});

test('times in Greenwich are labelled as the platform does', async (t) => {
	const { run } = cliFixture(t);
	await run(['hook', 'add', 'http://127.0.0.1:9/x']);
	for (const [zone, label] of [
		['GMT', 'GMT'],
		['Etc/GMT', 'GMT'],
		['Greenwich', 'GMT'],
		['UTC', 'UTC'],
	]) {
		const { out } = await run(['hook', 'list'], { env: { TZ: zone } });
		assert.match(out, new RegExp(`:\\d\\d ${label}\\b`), zone);
	}
});

test('headers named by numbers are kept in the order of JavaScript', async (t) => {
	const { run, path } = cliFixture(t);
	const headers = ['zeta: 1', '20: a', '3: b', '007: c'].flatMap((line) => ['--header', line]);
	assert.equal((await run(['hook', 'add', 'http://127.0.0.1:9/x', ...headers])).code, 0);
	const db = new DatabaseSync(path, { readOnly: true });
	t.after(() => db.close());
	const saved = db.prepare('SELECT headers FROM hook_targets').get()?.headers;
	assert.equal(saved, '{"3":"b","20":"a","zeta":"1","007":"c"}');
});

test('numbers beyond 32 bits are neither cut nor added up wrongly', async (t) => {
	const { run } = cliFixture(t);
	for (const title of ['Tea', 'Milk', 'Oats']) await run(['add', title]);
	for (const args of [
		['done', '4294967297', '--outcome', 'x'],
		['start', '4294967298'],
		['drop', '8589934594', '--reason', 'x'],
	]) {
		const { code, out, err } = await run(args);
		assert.equal(code, 3, out + err);
		assert.match(out + err, new RegExp(`${args[1]} was not found`));
	}
	const list = async (...args: string[]) =>
		JSON.parse((await run(['list', '--json', ...args])).out).data;
	for (const limit of [2147483647, 2147483648, 4294967295, Number.MAX_SAFE_INTEGER]) {
		const all = await list('--limit', String(limit));
		assert.deepEqual([all.items.length, all.limit, all.hasMore], [3, limit, false]);
		const rest = await list('--limit', String(limit), '--offset', '1');
		assert.deepEqual([rest.items.length, rest.offset, rest.hasMore], [2, 1, false]);
		assert.ok(all.items.every(({ state }: { state: string }) => state === 'open'));
	}
	assert.equal((await list('--limit', '1', '--offset', '1')).hasMore, true);
	assert.equal((await list('--offset', String(2 ** 40))).items.length, 0);
});

test(
	'closed standard streams do not end up in the database',
	{ skip: process.platform === 'win32' },
	(t) => {
		const { path } = cliFixture(t);
		const [command, ...prefix] = program;
		for (const closed of ['1>&-', '2>&-', '0<&- 1>&- 2>&-']) {
			const line = `"$0" "$@" ${closed}`;
			const { status } = spawnSync('sh', [
				'-c',
				line,
				command as string,
				...prefix,
				'--db',
				path,
				'add',
				'Tea',
			]);
			assert.equal(status, 0, closed);
		}
		const db = new DatabaseSync(path);
		assert.equal(db.prepare('PRAGMA integrity_check').get()?.integrity_check, 'ok');
		assert.equal(db.prepare('SELECT count(*) AS n FROM quests').get()?.n, 3);
		db.close();
	},
);
