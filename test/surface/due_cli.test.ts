import assert from 'node:assert/strict';
import { test } from 'node:test';
import { cliFixture } from '../support/cli.ts';
import { formatPlainDate, renderDue } from '../support/core.ts';

test('due CLI JSON, text, claims, release, limits and tick counts', async (t) => {
	const { run } = cliFixture(t);
	assert.equal(
		(await run(['add', 'late', '--due', '1970-01-01T00:00:00.100Z', '--tag', 'work'])).code,
		0,
	);
	assert.equal((await run(['add', 'also late', '--due', '1970-01-01T00:00:00.101Z'])).code, 0);
	const first = await run(['due', '--claim', 'a', '--tag', 'work', '--json']);
	assert.equal(first.code, 0, first.err);
	const data = JSON.parse(first.out).data;
	assert.equal(data.items.length, 1);
	assert.equal(data.hasMore, false);
	assert.equal(data.items[0].dueAt, 100);
	assert.deepEqual(data.items[0].tags, ['work']);
	assert.equal(
		(await run(['due'])).out,
		`quest:1  overdue  ${formatPlainDate(100, true)}  late #work\nquest:2  overdue  ${formatPlainDate(101, true)}  also late\n`,
	);
	assert.equal((await run(['due', '--claim', 'a', '--tag', 'work'])).out, '');
	assert.equal(
		(await run(['due', '--claim', 'a', '--release', String(data.items[0].questId)])).code,
		0,
	);
	assert.equal(
		(await run(['due', '--claim', 'a', '--tag', 'work'])).out.trim().split('\n').length,
		1,
	);
	assert.equal(JSON.parse((await run(['due', '--limit', '1', '--json'])).out).data.hasMore, true);
	assert.notEqual((await run(['due', '--limit', '1001'])).code, 0);
	assert.notEqual((await run(['due', '--within', '-1h'])).code, 0);
	assert.match((await run(['tick', '--claim', 'tick'])).out, /2 due items claimed/);
	assert.match((await run(['tick', '--claim', 'tick'])).out, /0 due items claimed/);
	const help = await run(['due', '--help']);
	assert.match(help.out, /--release/);
	assert.match(help.out, /--within/);
});

test('due text formats occurrence keys, local dates, tags and single-line titles', () => {
	const dueAt = new Date(2026, 9, 24, 1, 2).getTime();
	const item = {
		kind: 'occurrence',
		key: 'occurrence:1:1792796520000',
		repeatableId: 1,
		occurrenceAt: 1792796520000,
		dueAt,
		overdue: true,
		title: 'nightly\r\nreview',
		tags: [],
	};
	assert.equal(
		renderDue({ data: { items: [item] } }),
		'occurrence:1:1792796520000  overdue  24 Oct 2026 01:02  nightly review\n',
	);
	assert.equal(
		renderDue({ data: { items: [{ ...item, overdue: false, tags: ['ops', 'social'] }] } }),
		'occurrence:1:1792796520000  due  24 Oct 2026 01:02  nightly review #ops #social\n',
	);
	assert.equal(renderDue({ data: { items: [] } }), '');
	assert.equal(renderDue({ summary: 'Released', data: { released: true } }), 'Released\n');
});
