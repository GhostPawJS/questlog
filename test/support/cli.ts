/**
 * Drives the command line as a user does: a real process with real streams and exit codes.
 * `QUESTLOG_CLI` selects the program, so one suite covers the npm build and the native binary.
 */
import { spawn } from 'node:child_process';
import { mkdtempSync, rmSync } from 'node:fs';
import { createServer, type IncomingHttpHeaders } from 'node:http';
import type { AddressInfo } from 'node:net';
import { tmpdir } from 'node:os';
import { resolve as absolute, join } from 'node:path';
import type { TestContext } from 'node:test';
import { fileURLToPath } from 'node:url';

// The settings of whoever runs the tests must neither change them nor lead them to real data.
for (const name of Object.keys(process.env))
	if (name.startsWith('GHOSTPAW_')) delete process.env[name];

const at = (path: string) => fileURLToPath(new URL(path, import.meta.url));
const path = process.env.QUESTLOG_CLI
	? absolute(process.env.QUESTLOG_CLI)
	: at('../../dist/cli.js');
export const isNative = !path.endsWith('.js');
/** What starts the program: the command and its first arguments. */
export const program: [string, ...string[]] = isNative ? [path] : [process.execPath, path];

/** Reason to skip tests that pin the clock: nothing can be loaded into a static executable. */
export const clockIsFixed =
	process.env.QUESTLOG_CLI_STATIC !== undefined && 'a static executable has only the real clock';

export interface CliOptions {
	input?: string | Uint8Array;
	/** What the program writes to instead of a pipe. */
	stdout?: number;
	cwd?: string;
	env?: Record<string, string | undefined>;
	/** Pins the wall clock; the native binary needs the library built by `dune build @clock`. */
	now?: number;
}
export interface CliResult {
	code: number | null;
	out: string;
	err: string;
}

function frozen(now: number): Record<string, string | undefined> {
	const library = at('../../_build/default/test/frozen_clock.so');
	const clock = isNative
		? { DYLD_INSERT_LIBRARIES: library, LD_PRELOAD: library }
		: { NODE_OPTIONS: `--import=${new URL('../parity/frozen_clock.mjs', import.meta.url).href}` };
	return { ...clock, QUESTLOG_TEST_NOW: String(now) };
}

export function runCli(args: readonly string[], options: CliOptions = {}): Promise<CliResult> {
	const { input = '', stdout = 'pipe', cwd = process.cwd(), env = {}, now } = options;
	const [command, ...prefix] = program;
	return new Promise((resolve, reject) => {
		const child = spawn(command, [...prefix, ...args], {
			cwd,
			env: { ...process.env, ...(now === undefined ? {} : frozen(now)), ...env },
			stdio: ['pipe', stdout, 'pipe'],
		});
		const result: CliResult = { code: null, out: '', err: '' };
		child.stdout?.setEncoding('utf8').on('data', (text) => {
			result.out += text;
		});
		child.stderr?.setEncoding('utf8').on('data', (text) => {
			result.err += text;
		});
		child.on('error', reject);
		child.on('close', (code) => resolve({ ...result, code }));
		// A command that needs no input may exit first.
		child.stdin?.on('error', () => {});
		child.stdin?.end(input);
	});
}

/** A directory of its own with a database path in it, removed after the test. */
export function cliFixture(t: TestContext) {
	const dir = mkdtempSync(join(tmpdir(), 'questlog-cli-'));
	t.after(() => rmSync(dir, { recursive: true, force: true }));
	const path = join(dir, 'work.db');
	return {
		dir,
		path,
		run: (args: readonly string[], options?: CliOptions) =>
			runCli(['--db', path, ...args], options),
	};
}

/** A webhook receiver on this machine that answers with `status`. */
export async function receiver(t: TestContext) {
	const state = {
		url: '',
		status: 204,
		requests: [] as { headers: IncomingHttpHeaders; body: string }[],
	};
	const server = createServer(async (request, response) => {
		let body = '';
		for await (const chunk of request.setEncoding('utf8')) body += chunk;
		state.requests.push({ headers: request.headers, body });
		response.writeHead(state.status).end();
	});
	await new Promise<void>((listening) => server.listen(0, '127.0.0.1', listening));
	t.after(() => server.close());
	state.url = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
	return state;
}
