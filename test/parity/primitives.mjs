// Compares the native engine's own versions of JavaScript's primitives with Node.js:
// node test/parity/primitives.mjs [seed] [cases]
import { spawnSync } from 'node:child_process';
import { createHmac } from 'node:crypto';
import { appendFileSync } from 'node:fs';

const [seed = '1', cases = '20000'] = process.argv.slice(2);
let state = Number(seed) * 2654435761;
const random = () => {
	state = (state + 0x6d2b79f5) | 0;
	let t = Math.imul(state ^ (state >>> 15), 1 | state);
	t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
	return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
};
const int = (low, high) => low + Math.floor(random() * (high - low + 1));
const pick = (list) => list[int(0, list.length - 1)];
const some = (most, list) => Array.from({ length: int(0, most) }, () => pick(list));
const hex = (text) => Buffer.from(text).toString('hex');
const bits = (value) => {
	const buffer = Buffer.alloc(8);
	buffer.writeDoubleBE(value);
	return buffer.toString('hex');
};
const attempt = (run) => {
	try {
		return run();
	} catch (error) {
		return `! ${error.message}`;
	}
};

const letters = [
	...'aAbBzZ019 _-.,:;!?/\\"\'{}[]()+*=#@$%^&|~<>`\t\n\r',
	...'éÉäßıİſKΣσςαЖжßŒœæÆøØłŁñÑ、。日本語한글あア１Ａ–—…“”€©\u00a0\u2003\ufeff\u0301\u200d😀👩🏽',
	'ab',
	'the ',
	'Quest',
	'quest',
	'  ',
	'00',
	'12',
	'ﬁ',
	'Å',
	'A\u030a',
];
const words = () => some(pick([3, 8, 20]), letters).join('');
const value = (depth) =>
	pick([
		() => words(),
		() => int(-5, 5),
		() => random() * 10 ** int(-9, 25),
		() => null,
		() => true,
		() => false,
		() => (depth > 3 ? 0 : some(4, [0]).map(() => value(depth + 1))),
		() =>
			depth > 3
				? {}
				: Object.fromEntries(
						some(4, [0]).map(() => [
							pick([words(), 'a', '1', '10', '__proto__']),
							value(depth + 1),
						]),
					),
	])();
const broken = (text) => {
	const at = int(0, text.length);
	return (
		text.slice(0, at) +
		pick(['', '"', ',', '}', '\\', 'x', '0', '\n', '\\u12', 'é', '-']) +
		text.slice(at + int(0, 2))
	);
};
const pieces = [
	...'abcxyz0189.:/?#@[]%\\ -_~!$&\'()*+,;=|^`{}<>"\t',
	'http://',
	'https:',
	'//',
	'HTTP:',
	'example.com',
	'localhost',
	'127.0.0.1',
	'0x7f.1',
	'[::1]',
	'[1:2::3]',
	'[::ffff:1.2.3.4]',
	':80',
	':443',
	':8080',
	':65536',
	'%41',
	'%2e',
	'/..',
	'/./',
	'/a/b',
	'?q=1',
	'#f',
	'user:pw@',
	'münchen.de',
	'ÄÖ',
	'é',
	'日本.jp',
	'😀',
	'ftp:',
	'mailto:',
	'256.1',
	'1.2.3.4.5',
	'.',
	'..',
];
const address = () =>
	random() < 0.5
		? some(7, pieces).join('')
		: `${pick(['http', 'https', 'HTTPS', 'ftp', 'foo'])}:${pick(['//', '//', '//', '/', '', '///', '\\\\'])}${some(3, pieces).join('')}${pick(['', ':81', ':', ':0443'])}${pick(['', '/'])}${some(5, pieces).join('')}`;

const requests = [];
const expected = [];
const ask = (request, answer, shown) => {
	requests.push(request);
	expected.push([answer, shown]);
};
for (let index = 0; index < Number(cases); index++) {
	const text = words().toWellFormed();
	ask(
		`text ${hex(text)}`,
		JSON.stringify([
			text.toLowerCase(),
			text.trim(),
			text.trimStart(),
			text.replace(/\s+/g, ' ').trim(),
			text.replace(/\s+/g, ' '),
			text.slice(0, 5),
			String(text.trim() === ''),
			String(Number(text)),
			String(text.length),
			text.split('a').join('|'),
			text.trim().toLowerCase().replace(/\s+/g, ' '),
		]),
		text,
	);
	const json = JSON.stringify(value(0), null, pick([0, 0, 1]));
	const source = random() < 0.6 ? json : broken(json).toWellFormed();
	ask(
		`parse ${hex(source)}`,
		attempt(() => {
			const parsed = JSON.parse(source);
			return `${JSON.stringify(parsed)}${JSON.stringify(parsed, null, 2)}${Object(parsed) === parsed && !Array.isArray(parsed) ? '[object Object]' : String(parsed)}`;
		}).toWellFormed(),
		source,
	);
	const number =
		pick([
			() => random() * 10 ** int(-20, 25),
			() => int(-1e6, 1e6) / 8,
			() => int(-1e15, 1e15) / 1000,
			() => 2 ** int(-60, 90),
		])() * pick([1, -1]);
	ask(
		`number ${bits(number)}`,
		`${number} ${Math.abs(number) < 1e15 ? number.toFixed(2) : '-'} ${Math.round(number)}`
			.replaceAll('-0 ', '0 ')
			.replace(/-0$/, '0'),
		number,
	);
	const key = () =>
		pick([
			() => `quest:${int(0, 200)}`,
			() => `occurrence:${int(1, 12)}:${int(-20, 200)}`,
			() => new Date(int(-7e13, 3e14)).toISOString(),
			() =>
				`e_${pick(['quest.due', 'quest.overdue', 'rumor.captured'])}_${int(1, 30)}_${pick(['', int(1, 9)])}_${int(1, 300)}`,
		])();
	const [a, b] = [key(), key()];
	ask(`order ${hex(a)} ${hex(b)}`, String(Math.sign(a.localeCompare(b))), [a, b]);
	const target = address().toWellFormed();
	const url = URL.parse(target);
	const href = url?.href;
	const secret = url ? url.username !== '' || url.password !== '' : false;
	if (url) {
		url.username = '';
		url.password = '';
		url.search = '';
		url.hash = '';
	}
	const web = ['http:', 'https:'].includes(url?.protocol);
	ask(
		`url ${hex(target)}`,
		url === null
			? 'none'
			: web
				? `${url.protocol} ${secret} ${secret ? '' : href} ${url.href}`
				: url.protocol,
		target,
	);
	if (index % 20 === 0) {
		const long = words().toWellFormed().repeat(int(1, 9));
		ask(`sign ${hex(text)} ${hex(long)}`, createHmac('sha256', text).update(long).digest('hex'), [
			text,
			long,
		]);
	}
}
// RECORD=<path> adds them to <path>.in and <path>.expected, which test/hunt/dune replays.
if (process.env.RECORD) {
	appendFileSync(`${process.env.RECORD}.in`, requests.map((line) => `${line}\n`).join(''));
	const answers = expected.map(([answer]) => `${hex(answer)}\n`);
	appendFileSync(`${process.env.RECORD}.expected`, answers.join(''));
}
const probe = spawnSync('_build/default/test/probe.exe', {
	input: `${requests.join('\n')}\n`,
	maxBuffer: 2 ** 31,
});
const answers = probe.stdout
	.toString()
	.split('\n')
	.map((line) => Buffer.from(line, 'hex').toString());
const failures = {};
for (const [index, [answer, shown]] of expected.entries()) {
	if (answers[index] === answer) continue;
	const [kind] = requests[index].split(' ');
	failures[kind] = (failures[kind] ?? 0) + 1;
	if (failures[kind] <= 8)
		console.log(
			kind,
			JSON.stringify(shown),
			'\n  expected',
			answer.slice(0, 300),
			'\n  received',
			answers[index]?.slice(0, 300),
		);
}
console.log(`${requests.length} comparisons, differences:`, failures);
process.exitCode = Object.keys(failures).length === 0 ? 0 : 1;
