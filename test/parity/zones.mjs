// Compares the table of time zones in the native engine with Intl, for every name of every zone: at
// random times and one millisecond before and at every change since 1840. Runs with the Node.js
// release that scripts/zones/generate.mjs ran with; others may know other rules.
//   node test/parity/zones.mjs [seed]
import { spawnSync } from 'node:child_process';
import { readFileSync } from 'node:fs';

let state = Number(process.argv[2] ?? 1);
const random = () => {
	state = (state * 1103515245 + 12345) % 2147483648;
	return state / 2147483648;
};
const table = readFileSync('native/zones_data.ml', 'utf8');
const names = [...table.matchAll(/^ {2}\("([^"]+)", \d+\);/gm)].map((match) => match[1]);
const odd =
	'+05,+0530,+05:30,-00,+00:00,-23:59,+24,+5,-05:30:00,05:00,\u221205:00,GMT+5,UTC+1,Etc/Unknown,Factory, UTC,UTC ,,+0060,+12:60,posix/UTC,right/UTC,-1230,+1:30,x,Europe,Europe/,\u221223,+0a,--05,+05:3'.split(
		',',
	);
const all = [
	...names,
	...names.filter(() => random() < 0.3).map((name) => name.toUpperCase()),
	...odd,
];

/** Mostly the last and the next century, some far from both. */
function time() {
	const kind = random();
	if (kind < 0.5) return Math.round(Date.UTC(1890, 0, 1) + random() * 8.2e12);
	if (kind < 0.7) return Math.round(Date.UTC(2037, 0, 1) + random() * 4e11);
	if (kind < 0.8) return Math.round(Date.UTC(1800, 0, 1) + random() * 3e12);
	return Math.round(random() * 8.6e15);
}
function offset(format, at) {
	const [, sign, hours = 0, minutes = 0, seconds = 0] =
		/GMT(?:([+-])(\d+):(\d+)(?::(\d+))?)?$/.exec(format.format(at)) ?? [];
	const value = (Number(hours) * 3600 + Number(minutes) * 60 + Number(seconds)) * 1000;
	return sign === '-' ? -value : value;
}

const requests = [];
const expected = [];
let instants = 0;
for (const name of all) {
	const times = Array.from({ length: 200 }, time);
	requests.push([name, times]);
	let long;
	let short;
	try {
		long = new Intl.DateTimeFormat('en-US', { timeZone: name, timeZoneName: 'longOffset' });
		short = new Intl.DateTimeFormat('en-GB', { timeZone: name, timeZoneName: 'short' });
	} catch {
		expected.push('none');
		continue;
	}
	if (names.includes(name)) {
		let before = Date.UTC(1840, 0, 1);
		let known = offset(long, before);
		for (let after = before + 3e9; after < Date.UTC(2045, 0, 1); after += 3e9) {
			const next = offset(long, after);
			if (next !== known) {
				let [low, high] = [before, after];
				while (high - low > 1) {
					const middle = Math.floor((low + high) / 2);
					if (offset(long, middle) === known) low = middle;
					else high = middle;
				}
				times.push(low, high);
			}
			before = after;
			known = next;
		}
	}
	instants += times.length;
	const label = (at) => short.formatToParts(at).find((part) => part.type === 'timeZoneName').value;
	expected.push(times.map((at) => `${offset(long, at)} ${label(at)}`).join(','));
}
const { stdout } = spawnSync('_build/default/test/probe.exe', {
	input: requests
		.map(([name, times]) => `zone ${Buffer.from(name).toString('hex')} ${times.join(' ')}\n`)
		.join(''),
	encoding: 'utf8',
	maxBuffer: 1 << 30,
});
const answers = stdout.split('\n').map((line) => Buffer.from(line, 'hex').toString());
let failures = 0;
expected.forEach((wanted, index) => {
	if (wanted === answers[index]) return;
	const [a, b] = [wanted.split(','), answers[index].split(',')];
	const at = a.findIndex((value, position) => value !== b[position]);
	if (++failures <= 20)
		console.log(
			`✗ ${JSON.stringify(all[index])} at ${requests[index][1][at]}: ${a[at]} | ${b[at]}`,
		);
});
console.log(`${all.length} names, ${instants} times, ${failures} differ`);
process.exitCode = failures ? 1 : 0;
