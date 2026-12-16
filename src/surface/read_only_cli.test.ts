import assert from 'node:assert/strict';
import {
	chmodSync,
	copyFileSync,
	existsSync,
	mkdtempSync,
	readdirSync,
	readFileSync,
	rmSync,
	statSync,
	symlinkSync,
} from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { Readable, Writable } from 'node:stream';
import { type TestContext, test } from 'node:test';
import { pathToFileURL } from 'node:url';
import { initQuestlogTables } from '../init_questlog_tables.ts';
import { createQuestlogMcpServer } from '../mcp.ts';
import { runToolCli } from '../surfaces/cli.ts';
import { openQuestlogDb } from './open_questlog_db.ts';
import { questlogCliOptions } from './questlog_cli_options.ts';
import { questlogOwnedMcpServer } from './questlog_owned_mcp_server.ts';

function fixture(t: TestContext) {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-reader-'));
	t.after(() => {
		chmodSync(dir, 0o700);
		rmSync(dir, { recursive: true, force: true });
	});
	return { dir, path: join(dir, 'a #.db') };
}
async function invoke(path: string, ...args: string[]) {
	const chunks = { out: '', err: '' };
	const capture = (key: keyof typeof chunks) =>
		new Writable({
			write(chunk, _encoding, done) {
				chunks[key] += chunk;
				done();
			},
		});
	const code = await runToolCli(['--db', path, ...args], {
		...questlogCliOptions,
		stdin: Readable.from([]),
		stdout: capture('out'),
		stderr: capture('err'),
	});
	return { ...chunks, code };
}
function snapshot(path: string) {
	const db = new DatabaseSync(`${pathToFileURL(path).href}?immutable=1`, { readOnly: true });
	try {
		return {
			bytes: readFileSync(path),
			mtime: statSync(path, { bigint: true }).mtimeNs,
			schema: db.prepare('SELECT * FROM sqlite_master ORDER BY name').all(),
			version: db.prepare('PRAGMA user_version').get(),
			files: readdirSync(join(path, '..')).sort(),
		};
	} finally {
		db.close();
	}
}
const add = ['add', 'Deploy Tuesdays', '--json'];
function searchServer(path: string) {
	const server = createQuestlogMcpServer({ dbPath: path });
	return async () => {
		await server.handleMessage({ jsonrpc: '2.0', id: 1, method: 'initialize' });
		const response = await server.handleLine(
			JSON.stringify({
				jsonrpc: '2.0',
				id: 2,
				method: 'tools/call',
				params: { name: 'search_questlog', arguments: { query: 'deploy' } },
			}),
		);
		return JSON.parse(response as string).result;
	};
}
test('CLI and MCP read a checkpointed WAL file without touching the database or creating sidecars', async (t) => {
	const { path, dir } = fixture(t);
	assert.equal((await invoke(path, ...add)).err, '');
	const before = snapshot(path);
	assert.equal(JSON.parse((await invoke(path, 'hook', 'label', '--json')).out).label, 'a #');
	assert.deepEqual(before.files, ['a #.db']);
	if (process.platform !== 'win32') {
		chmodSync(path, 0o400);
		chmodSync(dir, 0o500);
	}
	for (const args of [
		['search', 'deploy'],
		['show', '1'],
		['list'],
		['review', 'quests.available'],
		['hook', 'list'],
		['hook', 'label'],
		['call', 'search_questlog', '{"query":"deploy"}'],
		['inspect_questlog_item', '--target', '{"kind":"quest","id":1}'],
	]) {
		const result = await invoke(path, ...args, '--json');
		assert.equal(result.code, 0, result.err);
		assert.deepEqual(snapshot(path), before);
	}
	const result = await searchServer(path)();
	assert.equal(result.structuredContent.data.items[0].title, 'Deploy Tuesdays');
	assert.deepEqual(snapshot(path), before);
});
test('missing CLI and MCP reads leave the parent directory absent; a live WAL is visible', async (t) => {
	const { dir } = fixture(t);
	const path = join(dir, 'nested', 'db');
	const search = searchServer(path);
	for (const args of [
		['search', 'deploy'],
		['show', 'd_missing'],
		['hook', 'list'],
		['hook', 'label'],
		['call', 'review_questlog', '{"view":"quests.available"}'],
	]) {
		const result = await invoke(path, ...args);
		assert.equal(result.code, 3);
		assert.equal(result.err, `Database not found: ${path} (it is created by the first write)\n`);
	}
	assert.equal((await search()).isError, true);
	assert.equal((await invoke(path, 'migrate', '--help')).code, 0);
	assert.equal((await invoke(path, 'migrate', 'unexpected')).code, 2);
	assert.equal(existsSync(join(dir, 'nested')), false);
	assert.deepEqual(await invoke(path, 'migrate'), { code: 0, out: '', err: '' });
	const writer = new DatabaseSync(path);
	try {
		writer.exec("INSERT INTO hook_settings VALUES(1,'live')");
		assert.equal(existsSync(`${path}-wal`), true);
		assert.match((await invoke(path, 'hook', 'label')).out, /live/);
		if (process.platform !== 'win32') {
			const link = join(dir, 'linked.db');
			symlinkSync(path, link);
			assert.match((await invoke(link, 'hook', 'label')).out, /live/);
		}
		assert.equal((await search()).isError, false);
	} finally {
		writer.close();
	}
});
test('legacy reads give a migrate hint; explicit and implicit upgrades report once', async (t) => {
	const { dir } = fixture(t);
	for (const command of [['migrate', '--json'], add]) {
		const path = join(dir, command[0] as string);
		const legacy = new DatabaseSync(path);
		initQuestlogTables(legacy);
		legacy.exec('ALTER TABLE hook_targets DROP COLUMN headers');
		const beforeVersion = Number(legacy.prepare('PRAGMA schema_version').get()?.schema_version);
		legacy.close();
		const before = snapshot(path);
		const result = await invoke(path, 'search', 'deploy');
		assert.equal(result.code, 1);
		assert.match(
			result.err,
			/^.*database schema needs an upgrade; run ghostpaw-questlog migrate \(questlog migrate\)\.\n$/,
		);
		assert.match(JSON.stringify(await searchServer(path)()), /ghostpaw-questlog migrate/);
		assert.deepEqual(snapshot(path), before);
		const upgrade = await invoke(path, ...command);
		assert.equal(upgrade.code, 0, upgrade.err);
		const check = new DatabaseSync(path, { readOnly: true });
		const after = Number(check.prepare('PRAGMA schema_version').get()?.schema_version);
		check.close();
		assert.ok(after > beforeVersion);
		assert.equal(
			upgrade.err,
			`Questlog database schema upgraded (${beforeVersion} -> ${after}).\n`,
		);
		if (command[0] === 'migrate')
			assert.deepEqual(JSON.parse(upgrade.out), { ok: true, before: beforeVersion, after });
		const again = await invoke(path, 'migrate', '--json');
		assert.equal(again.err, '');
		assert.deepEqual(JSON.parse(again.out), { ok: true, before: after, after });
		assert.equal((await invoke(path, ...add)).err, '');
	}
});

test('a read-only snapshot rejects writes and remains consistent across a checkpoint', async (t) => {
	const { path } = fixture(t);
	assert.equal((await invoke(path, ...add)).code, 0);
	const snapshot = await openQuestlogDb(path, { readOnly: true });
	try {
		assert.throws(() => snapshot.exec("INSERT INTO hook_settings VALUES(1,'test')"), /readonly/i);
		assert.equal((await invoke(path, 'hook', 'label', 'abc')).code, 0);
		assert.equal(snapshot.prepare('SELECT * FROM hook_settings').get(), undefined);
		assert.match((await invoke(path, 'hook', 'label')).out, /abc/);
	} finally {
		snapshot.close();
	}
});

for (const memory of [false, true])
	test(`owned MCP retains ${memory ? 'memory' : 'file'} writes for later reads in the same session`, async (t) => {
		const dbPath = memory ? ':memory:' : fixture(t).path;
		const { server, close } = questlogOwnedMcpServer({ dbPath });
		try {
			await server.handleMessage({ jsonrpc: '2.0', id: 1, method: 'initialize' });
			const call = async (name: string, args: object) =>
				JSON.parse(
					(await server.handleLine(
						JSON.stringify({
							jsonrpc: '2.0',
							id: 2,
							method: 'tools/call',
							params: { name, arguments: args },
						}),
					)) as string,
				).result;
			assert.equal(
				(
					await call('shape_work', {
						action: 'create_quest',
						quest: { title: 'Deploy Tuesdays', objective: 'Deploy Tuesdays' },
					})
				).isError,
				false,
			);
			const before = memory ? undefined : snapshot(dbPath);
			if (before) assert.deepEqual(before.files, ['a #.db']);
			assert.equal(
				(await call('search_questlog', { query: 'deploy' })).structuredContent.data.items[0].title,
				'Deploy Tuesdays',
			);
			if (before) assert.deepEqual(snapshot(dbPath), before);
		} finally {
			close();
		}
	});
test('reads preserve rollback journal mode and identify an incomplete search schema', async (t) => {
	const { path } = fixture(t);
	const db = await openQuestlogDb(path);
	db.exec('PRAGMA journal_mode=DELETE');
	db.close();
	const original = snapshot(path);
	assert.equal((await invoke(path, 'review', 'quests.available')).code, 0);
	assert.deepEqual(snapshot(path), original);
	const writer = new DatabaseSync(path);
	writer.exec('DROP TABLE quests_fts');
	writer.close();
	const incomplete = snapshot(path);
	const result = await invoke(path, 'call', 'search_questlog', '{"query":"deploy"}');
	assert.equal(result.code, 1);
	assert.match(result.err, /ghostpaw-questlog migrate/);
	assert.deepEqual(snapshot(path), incomplete);
});

test('a WAL without its index is left for a writer to recover', async (t) => {
	const { dir, path } = fixture(t);
	const db = await openQuestlogDb(path);
	const copy = join(dir, 'copy.db');
	try {
		db.exec("INSERT INTO hook_settings VALUES(1,'pending')");
		copyFileSync(path, copy);
		copyFileSync(`${path}-wal`, `${copy}-wal`);
	} finally {
		db.close();
	}
	const before = snapshot(copy);
	const result = await invoke(copy, 'list');
	assert.equal(result.code, 1);
	assert.match(result.err, /WAL index is unavailable/);
	assert.deepEqual(snapshot(copy), before);
});
