// Upgrades identical databases of older releases with both CLIs, and compares what they say before and
// after with the resulting files. A native candidate needs FROZEN_CLOCK, see cli.mjs.
//   node test/parity/migrate.mjs <candidate> <built checkout of 0.15.0> [shape]
import { spawnSync } from 'node:child_process';
import { chmodSync, copyFileSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';
import { differences, neutral } from './database.mjs';

const [candidate, checkout] = process.argv.slice(2, 4).map((path) => resolve(path));
const reference = join(checkout, 'dist/cli.js');
const { initQuestlogTables, write, hooks } = await import(
	pathToFileURL(join(checkout, 'dist/index.js')).href
);
const frozen = new URL('./frozen_clock.mjs', import.meta.url).pathname;
const root = mkdtempSync(join(tmpdir(), 'questlog-migrate-'));
const now = Date.parse('2026-03-20T08:00:00Z');

const withoutDue = `DROP TABLE due_claims; DROP INDEX idx_quests_due_selection;
	DROP INDEX idx_questlines_due_selection;`;
const withoutZones = 'ALTER TABLE repeatable_quests DROP COLUMN tz;';
const withoutHeaders = 'ALTER TABLE hook_targets DROP COLUMN headers;';
const withoutHooks = `DROP TABLE hook_assignments; DROP TABLE hook_deliveries; DROP TABLE hook_events;
	DROP TABLE hook_targets; DROP TABLE hook_settings;`;
const withoutSearch = ['quests', 'rumors']
	.map(
		(name) => `DROP TRIGGER ${name}_fts_insert; DROP TRIGGER ${name}_fts_update;
	DROP TABLE ${name}_fts;`,
	)
	.join('');
/** What to take away from a file of 0.15.0, the latest releases first. */
const shapes = {
	current: '',
	'no due claims': withoutDue,
	'no zones': withoutDue + withoutZones,
	'no headers': withoutDue + withoutZones + withoutHeaders,
	'no hooks': withoutDue + withoutZones + withoutHooks,
	'no search': withoutDue + withoutZones + withoutHooks + withoutSearch,
	'one index less': 'DROP INDEX idx_quests_lifecycle',
};

function build(path, sql) {
	const db = new DatabaseSync(path);
	initQuestlogTables(db);
	const line = write.createQuestline(db, { title: 'House', dueAt: now + 864e5, now: now - 9e8 });
	for (const [index, title] of ['Make tea', 'Fix roof', 'Call Karo'].entries())
		write.createQuest(db, {
			title,
			objective: 'Do it',
			tags: ['home', `t${index}`],
			questlineId: index ? line.id : undefined,
			dueAt: index === 1 ? now - 1000 : undefined,
			createdAt: now - 8e8 + index,
			now: now - 8e8 + index,
		});
	write.finishQuest(db, 1, 'Hot', now - 7e8);
	write.captureRumor(db, { title: 'Tea is out', now: now - 6e8 });
	write.createRepeatableQuest(db, {
		title: 'Water',
		objective: 'All plants',
		rrule: 'FREQ=DAILY',
		anchorAt: now - 2 * 864e5,
		now: now - 5e8,
	});
	if (!sql.includes('DROP TABLE hook_targets'))
		hooks.addHook(db, { url: 'http://127.0.0.1:1/', now: now - 5e8 });
	db.exec(sql);
	db.close();
}

const reads = [
	['search', 'tea'],
	['list', '--json'],
	['due', '--within', '2d', '--json'],
	['call', 'manage_repeatable', '{"action":"preview_due"}'],
	['hook', 'list', '--json'],
	['list', '--view', 'quests.overdue'],
];
const upgrades = [
	['migrate'],
	['migrate', '--json'],
	['add', 'New'],
	['tick', '--dry-run', '--json'],
	['call', 'manage_repeatable', '{"action":"spawn_due"}'],
];
let failures = 0;
let total = 0;
for (const [shape, sql] of Object.entries(shapes)) {
	if (process.argv[4] && process.argv[4] !== shape) continue;
	const source = join(root, 'source.db');
	rmSync(source, { force: true });
	build(source, sql);
	for (const upgrade of upgrades)
		for (const mode of [0o644, 0o444]) {
			total++;
			const [a, b] = [candidate, reference].map((file, side) => {
				const path = join(root, `${side}.db`);
				for (const suffix of ['', '-wal', '-shm']) rmSync(path + suffix, { force: true });
				copyFileSync(source, path);
				chmodSync(path, mode);
				const log = [...reads, upgrade, ...reads, ['migrate']].map((args) => {
					const [bin, prefix] = file.endsWith('.js')
						? [process.execPath, ['--import', frozen, file]]
						: [file, []];
					const { stdout, stderr, status } = spawnSync(bin, [...prefix, '--db', path, ...args], {
						encoding: 'utf8',
						input: '',
						env: {
							PATH: process.env.PATH,
							HOME: root,
							TZ: 'Europe/Berlin',
							QUESTLOG_TEST_NOW: String(now),
							DYLD_INSERT_LIBRARIES: process.env.FROZEN_CLOCK ?? '',
							LD_PRELOAD: process.env.FROZEN_CLOCK ?? '',
						},
					});
					return `${args.join(' ')} -> ${status}\n${neutral(`${stdout}${stderr}`, root).replaceAll(`${side}.db`, '<db>')}`;
				});
				chmodSync(path, 0o644);
				return { path, log };
			});
			const problems = a.log
				.flatMap((entry, index) =>
					entry === b.log[index] ? [] : [`output\n  new: ${entry}\n  old: ${b.log[index]}`],
				)
				.concat(differences(a.path, b.path));
			if (problems.length) {
				failures++;
				console.log(
					`✗ ${shape}, ${mode.toString(8)}, ${upgrade.join(' ')}\n${problems.slice(0, 3).join('\n')}`,
				);
			}
		}
}
rmSync(root, { recursive: true });
console.log(`${total} upgrades, ${failures} differ`);
process.exitCode = failures ? 1 : 0;
