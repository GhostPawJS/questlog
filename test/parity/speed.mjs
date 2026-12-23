// Times every hot path of the native library, the npm build and a reference build side by side, call
// by call in turns, so that all see the same machine. CPU time leaves out what other programs take.
//   opam exec -- dune build ./test/speed.exe
//   node test/parity/speed.mjs <candidate dist> <reference dist> [quests] [rounds] [name filter]
// FIRST=1 times the first, second and fifth call on new connections instead.
import { spawn } from 'node:child_process';
import { copyFileSync, mkdtempSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { performance } from 'node:perf_hooks';
import { createInterface } from 'node:readline';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';
import { createServer, searchRequest } from '../../scripts/guard/config.mjs';

const [candidate, reference, quests = '10000', rounds = '15', filter = ''] = process.argv.slice(2);
const folder = mkdtempSync(join(tmpdir(), 'questlog-speed-'));
const load = (directory, file) => import(pathToFileURL(resolve(directory, file)));

const HOUR = 3_600_000;
const start = Date.now();

/** 0.15.0 cannot list more than 32,766 quests. */
const tolerate = (error) => {
	if (!/too many SQL variables/.test(error.message)) throw error;
	return [Number.NaN, Number.NaN];
};

/** One database for all, written by the reference: its own schema is what users have. */
async function seed(path) {
	const { initQuestlogTables, write, hooks } = await load(reference, 'index.js');
	const db = new DatabaseSync(path);
	db.exec('PRAGMA journal_mode=WAL; PRAGMA synchronous=OFF');
	initQuestlogTables(db);
	let state = 42;
	const random = () => {
		state = (Math.imul(state, 1664525) + 1013904223) >>> 0;
		return state / 4294967296;
	};
	const pick = (list) => list[Math.floor(random() * list.length)];
	const verbs = ['Review', 'Ship', 'Plan', 'Call', 'Fix', 'Write', 'Order', 'Test'];
	const nouns = ['planning', 'release', 'invoice', 'garden', 'server', 'report', 'trip', 'kitchen'];
	const names = ['work', 'home', 'ops', 'deep', 'errand', 'review', 'team', 'later'];
	const count = Number(quests);
	for (let i = 0; i < 40; i++)
		write.createQuestline(db, {
			title: `Line ${i}`,
			...(i % 3 ? {} : { dueAt: start + i * 24 * HOUR }),
		});
	for (let i = 1; i <= count; i++) {
		const created = start - Math.floor((count - i) * ((400 * 24 * HOUR) / count)) - 1000;
		const quest = write.createQuest(db, {
			title: `${pick(verbs)} ${pick(nouns)} project ${i}`,
			objective: `${pick(verbs)} the ${pick(nouns)} notes for project ${i}`,
			now: created,
			...(random() < 0.3 ? { questlineId: 1 + Math.floor(random() * 40) } : {}),
			...(random() < 0.4
				? { dueAt: created + Math.floor(random() * 420 * 24) * HOUR }
				: random() < 0.1
					? { notBeforeAt: created + Math.floor(random() * 400 * 24) * HOUR }
					: {}),
			...(random() < 0.05 ? { scheduledStartAt: created, scheduledEndAt: created + HOUR } : {}),
			tags: [
				...new Set([
					...(random() < 0.6 ? [pick(names)] : []),
					...(i % 500 === 5 ? ['rare'] : []),
					'all',
				]),
			],
			...(random() < 0.1 ? { rewards: [{ kind: 'xp', name: 'Points', quantity: 5 }] } : {}),
		});
		if (random() < 0.1 && i > 1) write.addUnlock(db, i - 1, i, created);
		if (i % 10 < 3) write.finishQuest(db, quest.id, 'Done', created + HOUR);
		else if (i % 10 === 4) write.startQuest(db, quest.id, created + HOUR);
		if (i % 10 === 0)
			write.captureRumor(db, { title: `Heard of ${pick(nouns)} ${i}`, now: created });
	}
	for (let i = 0; i < 20; i++)
		write.createRepeatableQuest(db, {
			title: `Habit ${i}`,
			objective: 'Keep going',
			rrule: pick(['FREQ=DAILY', 'FREQ=WEEKLY;BYDAY=MO,TH', 'FREQ=MONTHLY']),
			anchorAt: start - 60 * 24 * HOUR,
			...(i % 2 ? { tz: 'Europe/Berlin' } : {}),
			tags: ['habit'],
		});
	write.spawnDueRepeatableQuests(db, start - 5 * 24 * HOUR);
	hooks.addHook(db, { url: 'https://hooks.example/a' });
	const fetch = async () => new Response(null, { status: 204 });
	await hooks.tickQuestlog(db, { fetch }).catch(tolerate);
	db.close();
}

const open = (path) => {
	const db = new DatabaseSync(path);
	db.exec('PRAGMA journal_mode=WAL; PRAGMA synchronous=OFF');
	return db;
};

async function node(directory, path) {
	const [api, mcp] = [await load(directory, 'index.js'), await load(directory, 'mcp.js')];
	const { read, write, hooks, tools } = api;
	let db = open(path);
	let server = createServer(mcp, db);
	const other = open(path);
	const tool = (name, input) => () => tools.getQuestlogToolByName(name).handler(db, input);
	const fetch = async () => new Response(null, { status: 204 });
	const draft = (title) => ({ title, objective: `Review release notes for ${title}` });
	const operations = {
		createQuest: (i) => write.createQuest(db, draft(`project ${i}`)),
		'createQuest with tags': (i) =>
			write.createQuest(db, { ...draft(`tagged ${i}`), tags: ['work', 'deep', 'ops'] }),
		startQuest: (i) => write.startQuest(db, 1003 + 10 * i),
		finishQuest: (i) => write.finishQuest(db, 2003 + 10 * i, 'Done'),
		tagQuest: (i) => write.tagQuest(db, 3003 + 10 * i, ['late']),
		addUnlock: (i) => write.addUnlock(db, 4003 + 10 * i, 4006 + 10 * i),
		captureRumor: (i) => write.captureRumor(db, { title: `Rumor ${i}` }),
		'searchQuestlog, common': () => read.searchQuestlog(db, 'planning'),
		'searchQuestlog, one hit': () => read.searchQuestlog(db, '"project 4242"'),
		getQuestDetail: (i) => read.getQuestDetail(db, 77 + i),
		listActiveQuests: () => read.listActiveQuests(db),
		listAvailableQuests: () => read.listAvailableQuests(db),
		listBlockedQuests: () => read.listBlockedQuests(db),
		listDeferredQuests: () => read.listDeferredQuests(db),
		listOverdueQuests: () => read.listOverdueQuests(db),
		listDueSoonQuests: () => read.listDueSoonQuests(db, 24 * HOUR),
		listInProgressQuests: () => read.listInProgressQuests(db),
		listResolvedQuests: () => read.listResolvedQuests(db),
		listScheduledForDay: () => read.listScheduledForDay(db, Date.now(), Date.now() + 24 * HOUR),
		'listActiveQuests, one tag': () => read.listActiveQuests(db, { tagNames: ['rare'] }),
		getQuestlineDetail: () => read.getQuestlineDetail(db, 7),
		listQuestlines: () => read.listQuestlines(db),
		listRumors: () => read.listRumors(db),
		listDueRepeatableQuestAnchors: () => read.listDueRepeatableQuestAnchors(db, Date.now()),
		spawnDueRepeatableQuests: () => write.spawnDueRepeatableQuests(db, Date.now()),
		'review quests.open': tool('review_questlog', { view: 'quests.open', limit: 20 }),
		'review quests.available': tool('review_questlog', { view: 'quests.available', limit: 20 }),
		'review duplicates': tool('review_questlog', { view: 'quests.duplicates', limit: 20 }),
		search_questlog: tool('search_questlog', { query: 'jasmine tea' }),
		inspect_questlog_item: tool('inspect_questlog_item', { target: { kind: 'quest', id: 77 } }),
		due: tool('due', { within: '7d', limit: 20 }),
		'due, claimed': tool('due', { within: '7d', limit: 5, claim: 'bot' }),
		tick: () => hooks.tickQuestlog(db, { fetch }),
		'tick, dry run': () => hooks.tickQuestlog(db, { dryRun: true }),
		'MCP tools/call': () => server.handleLine(JSON.stringify(searchRequest)),
		'new connection, detail': () => {
			const fresh = new DatabaseSync(path);
			read.getQuestDetail(fresh, 5);
			fresh.close();
		},
		'foreign write, detail': (i) => {
			other.exec(`UPDATE quests SET effort_seconds = ${i} WHERE id = 9`);
			read.getQuestDetail(db, 5);
		},
		initQuestlogTables: () => api.initQuestlogTables(db),
	};
	return {
		names: Object.keys(operations),
		renew() {
			db.close();
			db = open(path);
			server = createServer(mcp, db);
		},
		async time(name, i) {
			const [before, start] = [process.cpuUsage(), performance.now()];
			try {
				await operations[name](i);
			} catch (error) {
				return tolerate(error);
			}
			const used = process.cpuUsage(before);
			return [(used.user + used.system) / 1000, performance.now() - start];
		},
		close: () => {
			other.close();
			db.close();
		},
	};
}

function native(path) {
	const program = new URL('../../_build/default/test/speed.exe', import.meta.url).pathname;
	const begin = () => {
		const child = spawn(program, [path], { stdio: ['pipe', 'pipe', 'inherit'] });
		return { child, lines: createInterface({ input: child.stdout })[Symbol.asyncIterator]() };
	};
	let { child, lines } = begin();
	return {
		renew() {
			child.stdin.end();
			({ child, lines } = begin());
		},
		async time(name, i) {
			child.stdin.write(`${name} ${i}\n`);
			const { value, done } = await lines.next();
			if (done) throw new Error(`native ${name} failed`);
			return value.split(' ').map(Number);
		},
		close: () => child.stdin.end(),
	};
}

const median = (samples) => samples.sort((a, b) => a - b)[samples.length >> 1];
const round = (value) => Number(value.toPrecision(3));
const saved = (time, reference) => `${(100 * (1 - time / reference)).toFixed(1)}%`;

/** Turns through all sides; `isMeasured` tells which calls count. */
async function sample(sides, name, calls, isMeasured) {
	const samples = sides.map(() => ({ cpu: [], wall: [] }));
	const begin = performance.now();
	for (let i = 0; i < calls; i++) {
		if (samples.every(({ cpu }) => cpu.length > 0) && performance.now() - begin > 4000) break;
		for (let turn = 0; turn < sides.length; turn++) {
			const side = (i + turn) % sides.length;
			const [cpu, wall] = await sides[side].time(name, i);
			if (!isMeasured(i, performance.now() - begin)) continue;
			samples[side].cpu.push(cpu);
			samples[side].wall.push(wall);
		}
	}
	return samples;
}

try {
	const paths = ['native', 'npm', 'reference'].map((name) => join(folder, `${name}.db`));
	await seed(paths[2]);
	for (const path of paths.slice(0, 2)) {
		copyFileSync(paths[2], path);
		const db = new DatabaseSync(path);
		(await load(candidate, 'index.js')).initQuestlogTables(db);
		db.close();
	}
	const sides = [
		native(paths[0]),
		await node(candidate, paths[1]),
		await node(reference, paths[2]),
	];
	const rows = {};
	const names = sides[1].names.filter((name) => name.includes(filter));
	for (const name of names) {
		if (process.env.FIRST) {
			const calls = [0, 1, 4].map(() => sides.map(() => []));
			for (let round = 0; round < Number(rounds); round++) {
				for (const side of sides) side.renew();
				for (let i = 0; i < 5; i++)
					for (const [index, side] of sides.entries()) {
						const [cpu] = await side.time(name, round * 5 + i);
						calls[[0, 1, 4].indexOf(i)]?.[index].push(cpu);
					}
			}
			rows[name] = Object.fromEntries(
				calls.flatMap((times, index) => {
					const [a, b, c] = times.map(median);
					const label = ['1st', '2nd', '5th'][index];
					return [
						[`${label} ref/npm/native`, [c, b, a].map(round).join(' / ')],
						[`${label} saves`, `${saved(b, c)} ${saved(a, c)}`],
					];
				}),
			);
			continue;
		}
		// The first calls prepare statements and warm up. An operation that takes seconds in one of
		// the builds is measured less often, and says so.
		const samples = await sample(
			sides,
			name,
			Number(rounds) + 3,
			(i, spent) => i >= 3 || spent >= 2000,
		);
		const [a, b, c] = samples.map(({ cpu }) => median(cpu));
		rows[name] = {
			'reference ms': round(c),
			'npm ms': round(b),
			'native ms': round(a),
			'npm saves': saved(b, c),
			'native saves': saved(a, c),
			'npm ×': round(c / b),
			'native ×': round(c / a),
			samples: samples[0].cpu.length,
		};
	}
	console.table(rows);
	for (const side of sides) side.close();
} finally {
	rmSync(folder, { recursive: true, force: true });
}
