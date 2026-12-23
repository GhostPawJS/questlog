/**
 * Random sessions of library and tool calls, answered by release 0.15.0 in Berlin's time zone.
 * `test/parity/library.mjs` and `test/parity/tools.mjs` record them again.
 */
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { DatabaseSync } from 'node:sqlite';
import { describe, it } from 'node:test';
import * as questlog from '@ghostpaw/questlog';
import { perform } from './parity/perform.mjs';

process.env.TZ = 'Europe/Berlin';
const recorded = (name: string) =>
	JSON.parse(readFileSync(new URL(`./recorded_${name}.json`, import.meta.url), 'utf8'));

function database() {
	const db = new DatabaseSync(':memory:');
	questlog.initQuestlogTables(db);
	return db;
}

describe('library calls recorded from 0.15.0', () => {
	for (const [index, calls] of recorded('library').entries())
		it(`session ${index}`, async (t) => {
			const db = database();
			for (const [now, call, plan, expected] of calls) {
				t.mock.method(Date, 'now', () => now);
				assert.equal(await perform(questlog, db, call, plan), expected, JSON.stringify(call));
			}
		});
});

describe('tool calls recorded from 0.15.0', () => {
	let now = Date.parse('2026-03-20T08:00:00Z');
	for (const [index, calls] of recorded('tools').entries())
		it(`session ${index}`, async (t) => {
			const db = database();
			t.mock.method(Date, 'now', () => now);
			for (const [name, input, expected] of calls) {
				now += 1000;
				const tool = questlog.tools.getQuestlogToolByName(name);
				const answer = await tool?.handler(db, JSON.parse(input));
				assert.equal(JSON.stringify(answer), expected, `${name} ${input}`);
			}
		});
});
