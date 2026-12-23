import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { test } from 'node:test';
import { cliFixture, program, receiver } from '../support/cli.ts';

test('CLI add/list/label/test/remove, dry-run, secret redaction, and watch signal handling', async (t) => {
	const { path, run } = cliFixture(t);
	const hook = await receiver(t);
	let result = await run(['hook', 'add', `${hook.url}/wake?token=hidden`, '--json']);
	assert.equal(result.code, 0);
	const created = JSON.parse(result.out) as { id: number; secret: string };
	assert.match(created.secret, /^[a-f0-9]{64}$/);
	const all: string[] = [];
	for (const args of [
		['hook', 'list'],
		['hook', 'list', '--json'],
		['hook', 'label', 'work'],
		['tick', '--dry-run'],
		['tick', '--dry-run', '--json'],
		['review', 'deliveries'],
		['hook', 'test', String(created.id)],
		['hook', 'test', '999'],
		['hook', 'add', 'file:///private'],
		['hook', 'add', 'https://example.org', '--secret', created.secret],
	]) {
		result = await run(args);
		all.push(result.out, result.err);
	}
	assert.equal(hook.requests.length, 1);
	for (const sentinel of [created.secret, 'password', 'hidden'])
		assert.ok(!all.join('').includes(sentinel));
	result = await run(['hook', 'add', 'https://example.org', '--secret-stdin', '--json'], {
		input: 'supplied-secret\n',
	});
	assert.equal(JSON.parse(result.out).secret, 'supplied-secret');
	assert.ok(!(await run(['hook', 'list', '--json'])).out.includes('supplied-secret'));
	assert.equal((await run(['hook', 'remove', String(created.id)])).code, 0);
	assert.equal(JSON.parse((await run(['hook', 'list', '--json'])).out).length, 1);
	assert.equal((await run(['watch', '--interval', '0.01'])).code, 2);
	if (process.platform === 'win32') return;
	for (const json of [[], ['--json']]) {
		const [command, ...first] = program;
		const watch = spawn(command, [...first, '--db', path, 'watch', '--interval', '5', ...json]);
		let out = '';
		watch.stdout.setEncoding('utf8').on('data', (text) => {
			out += text;
			watch.kill('SIGTERM');
		});
		assert.equal(await new Promise((ended) => watch.on('close', ended)), 0);
		assert.equal(out.trim().split('\n').length, 1);
		if (json.length) assert.ok(Array.isArray(JSON.parse(out).events));
		else assert.match(out, /events/);
	}
});

test('missing hook ids exit 3 through plain, direct tool, and call commands', async (t) => {
	const { run } = cliFixture(t);
	for (const args of [
		['hook', 'remove', '999'],
		['hook', 'test', '999'],
		['manage_hooks', '--action', 'remove', '--id', '999'],
		['call', 'manage_hooks', '{"action":"remove","id":999}'],
	]) {
		const { code, out: output, err: errors } = await run(args);
		assert.equal(code, 3, args.join(' '));
		assert.match(output + errors, /Hook 999 not found/);
		if (args[0] !== 'hook') {
			const result = JSON.parse(output);
			assert.equal(result.ok, false);
			assert.equal(result.outcome, 'error');
			assert.equal(result.error.code, 'not_found');
		}
	}
});
