import assert from 'node:assert/strict';
import { test } from 'node:test';
import { tools } from '@ghostpaw/questlog';
import { createQuestlogMcpServer, type ToolAnnotations } from '@ghostpaw/questlog/mcp';

interface Listed {
	name: string;
	annotations: ToolAnnotations;
}

test('MCP annotations describe read, destructive, and local-only operations', async () => {
	const server = createQuestlogMcpServer({ dbPath: ':memory:' });
	await server.handleMessage({ jsonrpc: '2.0', id: 1, method: 'initialize' });
	const response = await server.handleMessage({ jsonrpc: '2.0', id: 2, method: 'tools/list' });
	const listed = (response as unknown as { result: { tools: Listed[] } }).result.tools;
	for (const tool of tools.questlogTools) {
		const annotations = listed.find(({ name }) => name === tool.name)?.annotations;
		assert.equal(annotations?.readOnlyHint, tool.readOnly);
		assert.equal(annotations?.idempotentHint, tool.readOnly);
		assert.equal(annotations?.openWorldHint, false);
		if (tool.readOnly) assert.equal(annotations?.destructiveHint, false);
		if (
			[
				'retire_work',
				'run_quest',
				'organize_work',
				'tag_work',
				'reward_work',
				'manage_repeatable',
				'shape_work',
			].includes(tool.name)
		)
			assert.equal(annotations?.destructiveHint, true);
	}
});
