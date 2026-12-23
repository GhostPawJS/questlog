/**
 * Command lines with the complete output of release 0.15.0 in Berlin's time zone; the first session
 * goes through every command. `test/parity/cli.mjs` records them again.
 */
import assert from 'node:assert/strict';
import { readFileSync, writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { describe, it } from 'node:test';
import { neutral } from '../parity/database.mjs';
import { type CliResult, cliFixture, clockIsFixed, runCli } from '../support/cli.ts';

type Command = [now: number, args: string[], input: string, env: object, expected: CliResult];
const sessions: Command[][] = JSON.parse(
	readFileSync(new URL('./recorded_cli.json', import.meta.url), 'utf8'),
);

describe('commands recorded from 0.15.0', { concurrency: true, skip: clockIsFixed }, () => {
	for (const [index, commands] of sessions.entries())
		it(`session ${index}`, async (t) => {
			const { dir } = cliFixture(t);
			writeFileSync(join(dir, 'note.txt'), 'from a file\nwith two lines');
			for (const [now, args, input, env, expected] of commands) {
				const result = await runCli(args, {
					cwd: dir,
					input,
					now,
					env: { HOME: dir, TZ: 'Europe/Berlin', ...env },
				});
				const [out, err] = [neutral(result.out, dir), neutral(result.err, dir)];
				assert.deepEqual({ code: result.code, out, err }, expected, args.join(' '));
			}
		});
});
