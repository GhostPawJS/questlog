// Compares dates and recurrence rules of the native engine with Node.js and the last TypeScript
// release: node test/parity/dates.mjs <checkout of 0.15.0> [seed] [cases]
import { spawnSync } from 'node:child_process';
import { appendFileSync } from 'node:fs';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

const [reference, seed = '1', cases = '20000'] = process.argv.slice(2);
const { generateAnchorsUntil } = await import(
	pathToFileURL(join(reference, 'src/repeatable_quests/generate_anchors_until.ts')).href
);
let state = Number(seed) * 2654435761;
const random = () => {
	state = (state + 0x6d2b79f5) | 0;
	let t = Math.imul(state ^ (state >>> 15), 1 | state);
	t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
	return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const int = (low, high) => low + Math.floor(random() * (high - low + 1));
const pick = (list) => list[int(0, list.length - 1)];
const maybe = (chance, value) => (random() < chance ? value() : '');
const pad = (value, size = 2) => String(value).padStart(size, '0');
const hex = (text) => Buffer.from(text).toString('hex');
const bits = (value) => {
	const buffer = Buffer.alloc(8);
	buffer.writeDoubleBE(value);
	return buffer.toString('hex');
};

const months = ['Jan', 'february', 'MAR', 'Sept', 'dec', 'Juni', 'octopus', 'ma'];
const clock = () =>
	`${pad(int(0, 25), int(1, 2))}:${pad(int(0, 61), int(1, 2))}${maybe(0.6, () => `:${pad(int(0, 60))}`)}${maybe(0.4, () => `.${pad(int(0, 99999), int(1, 5))}`)}`;
const zone = () =>
	pick([
		'Z',
		'z',
		' GMT',
		' UTC+2',
		'+02:00',
		'-0530',
		'+5',
		' EST',
		' PDT',
		'+25:00',
		'-00:00',
		' MEZ',
		' GMT-0330',
		'+123',
		' (CET)',
	]);
const date = () =>
	pick([
		() => `${pad(int(0, 2100), 4)}-${pad(int(0, 13))}-${pad(int(0, 32))}`,
		() => `${int(1970, 2100)}-${pad(int(1, 12))}-${pad(int(1, 28))}`,
		() => `${pick(['+', '-'])}${pad(int(0, 275761), 6)}-${pad(int(1, 12))}-${pad(int(1, 31))}`,
		() => `${pick(months)} ${int(0, 40)}${pick([',', '', '.'])} ${int(0, 2100)}`,
		() => `${int(0, 40)}${pick([' ', '-', '. '])}${pick(months)}${pick([' ', '-'])}${int(0, 2100)}`,
		() => `${int(0, 40)}/${int(0, 40)}/${int(0, 2100)}`,
		() => `${int(0, 40)}.${int(0, 13)}.${int(0, 2100)}`,
		() => `${int(1900, 2100)}/${int(0, 13)}/${int(0, 32)}`,
		() => `${pick(['Mon', 'Tuesday,', 'x', '(a(b)c)'])} ${pick(months)} ${int(1, 31)}`,
		() => `${int(1900, 2100)}${maybe(0.5, () => `-${pad(int(1, 12))}`)}`,
		() => `${int(0, 99999999)}T${int(0, 235959)}`,
	])();
const anything = () =>
	Array.from({ length: int(0, 12) }, () =>
		pick([...'0123456789TZ:-+.() ,/aGM\u00a0é😀', 'pm', ' am ', 'utc', 'may', '12', '2024', 'T1']),
	).join('');
// Numbers and names around every mix of the separators the legacy parser treats specially.
const separated = () =>
	Array.from(
		{ length: int(1, 5) },
		() =>
			`${pick([() => int(0, 40), () => int(1900, 2100), () => pick(months), () => pad(int(0, 59)), () => ''])()}${Array.from({ length: int(0, 3) }, () => pick([...'.-/,:+ ()Z'])).join('')}`,
	).join('');
const text = () => {
	const roll = random();
	if (roll < 0.15) return anything();
	if (roll < 0.35) return separated();
	return `${maybe(0.05, () => ' ')}${date()}${maybe(0.7, () => pick(['T', ' ', 't', '  ', ', ']) + clock())}${maybe(0.15, () => pick([' pm', 'AM', ' PM ']))}${maybe(0.5, zone)}${maybe(0.05, anything)}`;
};

const zones = [
	'Europe/Berlin',
	'America/New_York',
	'America/Sao_Paulo',
	'Australia/Lord_Howe',
	'Pacific/Apia',
	'Asia/Kolkata',
	'Africa/Casablanca',
	'America/St_Johns',
	'Asia/Tehran',
	'Europe/Dublin',
	'UTC',
	'Pacific/Chatham',
	'America/Havana',
	'Africa/Cairo',
	'Antarctica/Troll',
	'+05:30',
	'us/pacific',
	'Pacific/Kwajalein',
	'No/Where',
];
const names = ['SU', 'MO', 'TU', 'WE', 'TH', 'FR', 'SA'];
const amount = () => pick([1, 1, 1, 2, 2, 3, 4, 5, 6, 12, 13, 1.5, 2.5, 30, 1e9, 1e308]);
const rule = (start) => {
	const parts = [
		`FREQ=${pick(['DAILY', 'WEEKLY', 'WEEKLY', 'WEEKLY', 'MONTHLY', 'MONTHLY', 'YEARLY'])}`,
	];
	if (random() < 0.5) parts.push(`INTERVAL=${amount()}`);
	if (random() < 0.3) parts.push(`COUNT=${pick([1, 2, 3, 10, 50, 2.5])}`);
	if (random() < 0.3) {
		const end = new Date(start + int(-5, 900) * 86_400_000).toISOString();
		parts.push(
			`${pick(['UNTIL', 'UNTIL', 'UNTIL', 'until'])}=${pick([end, end.slice(0, 10), end.slice(0, 16)])}`,
		);
	}
	if (random() < 0.5)
		parts.push(`BYDAY=${Array.from({ length: int(1, 5) }, () => pick(names)).join(',')}`);
	if (random() < 0.04) {
		parts.push(
			pick([
				'INTERVAL=0',
				'INTERVAL=',
				'INTERVAL',
				'COUNT=x',
				'COUNT=0x10',
				'BYDAY=XX',
				'BYDAY=',
				'UNTIL=soon',
				'UNTIL=20240101T000000Z',
				'FREQ=HOURLY',
				'WKST=MO',
				'',
				'BYDAY= MO',
			]),
		);
	}
	if (random() < 0.1) parts.reverse();
	return parts.join(pick([';', ';', '; ']));
};

const requests = [];
const expected = [];
const ask = (request, answer, shown) => {
	requests.push(request);
	expected.push([answer, shown]);
};
const attempt = (run) => {
	try {
		return run();
	} catch (error) {
		return `! ${error.message}`;
	}
};
for (let index = 0; index < Number(cases); index++) {
	const value = text();
	ask(`date ${hex(value)}`, String(Date.parse(value)), value);
	const time = pick([int(-1e13, 1e13), int(-8.7e15, 8.7e15), random() * 1e13]);
	ask(
		`iso ${bits(time)}`,
		attempt(() => new Date(time).toISOString()),
		time,
	);
	const start = int(-3e11, 2.2e12) * (random() < 0.05 ? 2 : 1);
	const anchorAt = random() < 0.4 ? Math.floor(start / 1_800_000) * 1_800_000 : start;
	const rrule = rule(anchorAt);
	const until = anchorAt + int(-2, pick([10, 400, 1500])) * 86_400_000 + int(0, 86_400_000);
	const tz = random() < 0.25 ? null : pick(zones);
	const answer = attempt(() => {
		const anchors = generateAnchorsUntil({ rrule, tz, anchorAt }, until);
		// Where a zone skips a whole day, the release repeats a moment, which its database refuses.
		return anchors.filter((at, i) => at !== anchors[i - 1]).join(',');
	});
	ask(`rule ${hex(rrule)} ${hex(tz ?? '')} ${bits(anchorAt)} ${bits(until)}`, answer, [
		rrule,
		tz,
		anchorAt,
		until,
	]);
}
// RECORD=<path> adds the short ones to <path>.in and <path>.expected, which test/hunt/dune replays.
if (process.env.RECORD)
	for (const [index, [answer]] of expected.entries()) {
		if (answer.length > 600) continue;
		appendFileSync(`${process.env.RECORD}.in`, `${requests[index]}\n`);
		appendFileSync(`${process.env.RECORD}.expected`, `${hex(answer)}\n`);
	}
const probe = spawnSync('_build/default/test/probe.exe', {
	input: `${requests.join('\n')}\n`,
	maxBuffer: 2 ** 31,
});
const answers = probe.stdout
	.toString()
	.split('\n')
	.map((line) => Buffer.from(line, 'hex').toString());
let failures = 0;
for (const [index, [answer, shown]] of expected.entries()) {
	if (answers[index] === answer) continue;
	failures++;
	if (failures <= 15)
		console.log(
			requests[index].split(' ')[0],
			shown,
			'\n  expected',
			answer.slice(0, 300),
			'\n  received',
			answers[index]?.slice(0, 300),
		);
}
console.log(
	`${requests.length} comparisons in ${process.env.TZ ?? 'the local zone'}, ${failures} differ`,
);
process.exitCode = failures === 0 ? 0 : 1;
