import assert from 'node:assert/strict';
import { test } from 'node:test';
import { createMcpServer } from '@ghostpaw/questlog/mcp';

test('default error predicate includes clarification but accepts ordinary objects', async () => {
	let value: unknown;
	const server = createMcpServer({
		name: 'test',
		version: '1',
		tools: [
			{ name: 'answer', description: '', inputSchema: { type: 'object' }, handler: () => value },
		],
		context: () => null,
	});
	await server.handleMessage({ jsonrpc: '2.0', id: 1, method: 'initialize' });
	const isErrorResult = async () => {
		const response = await server.handleMessage({
			jsonrpc: '2.0',
			id: 2,
			method: 'tools/call',
			params: { name: 'answer', arguments: {} },
		});
		return (response as unknown as { result: { isError: boolean } }).result.isError;
	};
	for (value of [
		{ ok: false, outcome: 'error' },
		{ ok: false, outcome: 'needs_clarification' },
	])
		assert.equal(await isErrorResult(), true);
	for (value of [null, [], 0, { ok: true }, { error: 'text' }])
		assert.equal(await isErrorResult(), false);
});
