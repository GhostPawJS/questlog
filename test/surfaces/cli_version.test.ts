import assert from 'node:assert/strict';
import { test } from 'node:test';
import { isNative, runCli } from '../support/cli.ts';
import { questlogVersion } from '../support/core.ts';

const platform = process.platform === 'win32' ? 'windows' : process.platform;
const target = `${platform}-${process.arch}`;

test('human version identifies binary and npm execution', async () => {
	const variant = isNative ? `binary, ${target}` : 'npm';
	for (const flag of ['--version', '-v'])
		assert.deepEqual(await runCli([flag]), {
			code: 0,
			out: `questlog ${questlogVersion} (${variant})\n`,
			err: '',
		});
});

test('machine version formats work with the flags in every order', async () => {
	const permutations = (items: string[]): string[][] =>
		items.length === 0
			? [[]]
			: items.flatMap((item, index) =>
					permutations(items.filter((_, i) => i !== index)).map((rest) => [item, ...rest]),
				);
	const machine = JSON.stringify({
		name: 'questlog',
		version: questlogVersion,
		variant: isNative ? 'binary' : 'npm',
		target,
	});
	for (const flag of ['--version', '-v'])
		for (const formats of [['--short'], ['--json'], ['--short', '--json']])
			for (const args of permutations([flag, ...formats]))
				assert.deepEqual(await runCli(args), {
					code: 0,
					out: `${formats.includes('--json') ? machine : questlogVersion}\n`,
					err: '',
				});
	const help = await runCli(['--help']);
	assert.equal(help.code, 0, help.err);
	assert.match(help.out, /Version formats: --version --short, --version --json/);
});
