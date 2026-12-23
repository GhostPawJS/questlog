import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import type { ToolResult } from '@ghostpaw/questlog';
import { skills, tools } from '@ghostpaw/questlog';
import { createQuestlogMcpServer, type JsonSchema } from '@ghostpaw/questlog/mcp';
import { runCli } from '../support/cli.ts';
import { renderSkillMarkdown, validateInput } from '../support/core.ts';
import { createInitializedQuestlogDb } from '../support/db.ts';

const { questlogSkills } = skills;
const { getQuestlogToolByName, questlogTools } = tools;

test('skill commands embed every committed guide and explain usage errors', async () => {
	const run = async (args: string[]) => {
		const { code, out, err } = await runCli(['--db', '/missing/work.db', 'skill', ...args]);
		return { code, output: out + err };
	};
	for (const guide of questlogSkills) {
		assert.deepEqual(await run([guide.name]), {
			code: 0,
			output: readFileSync(`skills/questlog/references/${guide.name}.md`, 'utf8'),
		});
	}
	assert.equal(
		(await run(['--list'])).output.split('\n').filter(Boolean).length,
		questlogSkills.length,
	);
	assert.match((await run(['--help'])).output, /skill <guide>/);
	assert.deepEqual(await run(['missing']), {
		code: 2,
		output: 'unknown guide missing; run ghostpaw-questlog skill --list\n',
	});
});

test('every rendered call example validates against its tool schema', () => {
	const markdown = renderSkillMarkdown();
	const examples = [...markdown.matchAll(/^ghostpaw-questlog call (\w+) '(.*)'$/gm)];
	assert.ok(examples.length >= questlogTools.length);
	for (const [, name, json] of examples) {
		const tool = getQuestlogToolByName(name ?? '');
		assert.ok(tool);
		assert.deepEqual(validateInput(tool.inputSchema, JSON.parse(json ?? '')), [], name);
	}
	const opening = markdown.split('## Without the binary')[0] ?? '';
	assert.doesNotMatch(opening, /\bnpx\b|\bnpm\b|Node\.js 24/);
	assert.match(markdown, /\| quest.title \| string \| yes \|/);
});

test('all surface tools reject missing and partial inputs without system errors', async () => {
	const db = await createInitializedQuestlogDb();
	try {
		for (const tool of questlogTools) {
			const cases: Record<string, unknown>[] = [{}];
			for (const action of (tool.inputSchema as JsonSchema).properties?.action?.enum ?? [
				undefined,
			]) {
				const base = action === undefined ? {} : { action };
				cases.push(base);
				for (const [name, property] of Object.entries(
					(tool.inputSchema as JsonSchema).properties ?? {},
				)) {
					if (
						property.type === 'object' ||
						property.oneOf?.some((branch) => branch.type === 'object')
					)
						cases.push({ ...base, [name]: {} });
				}
			}
			for (const input of cases) {
				const result = (await tool.handler(db, input as never)) as ToolResult<unknown>;
				assert.ok(result, `${tool.name} ${JSON.stringify(input)}`);
				if (result.outcome === 'error') {
					assert.notEqual(result.error.kind, 'system', `${tool.name}: ${result.error.message}`);
					assert.notEqual(result.error.code, 'system_error');
					if (result.error.code === 'invalid_input') assert.ok(result.error.recovery);
				}
			}
		}
	} finally {
		db.close();
	}
});

test('CLI and MCP validation name the missing nested path and supply a valid shape', async () => {
	const { code, out, err } = await runCli([
		'--db',
		'/missing/work.db',
		'call',
		'shape_work',
		'{"action":"create_quest","quest":{}}',
	]);
	assert.equal(code, 2, err);
	const output = out + err;
	assert.match(output, /quest.title: required/);
	assert.match(output, /pass {"action":"create_quest","quest":/);
	const server = createQuestlogMcpServer({ dbPath: '/missing/work.db' });
	const response = await server.handleLine(
		JSON.stringify({
			jsonrpc: '2.0',
			id: 1,
			method: 'tools/call',
			params: {
				_meta: {
					'io.modelcontextprotocol/protocolVersion': '2026-07-28',
					'io.modelcontextprotocol/clientCapabilities': {},
				},
				name: 'shape_work',
				arguments: { action: 'create_quest', quest: {} },
			},
		}),
	);
	assert.ok(response);
	const result = JSON.parse(response).result;
	assert.equal(result.isError, true);
	assert.match(result.content[0].text, /quest.title: required/);
	assert.match(result.content[0].text, /pass {"action":"create_quest","quest":/);
});
