import { deepStrictEqual, strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { tools } from '@ghostpaw/questlog';

const {
	captureRumorTool,
	manageRepeatableTool,
	questlogToolMappings,
	defineQuestlogTool,
	captureRumorToolName,
	questlogTools,
	toolSuccess,
} = tools;

describe('tools barrel', () => {
	it('re-exports tool definitions, helpers, metadata, and registries', () => {
		strictEqual(tools.captureRumorTool, captureRumorTool);
		strictEqual(tools.manageRepeatableTool, manageRepeatableTool);
		strictEqual(tools.defineQuestlogTool, defineQuestlogTool);
		strictEqual(tools.questlogToolMappings, questlogToolMappings);
		strictEqual(tools.captureRumorToolName, captureRumorToolName);
		strictEqual(tools.questlogTools, questlogTools);
		strictEqual(tools.toolSuccess, toolSuccess);
	});

	it('keeps registry lookup wiring reachable through the barrel', () => {
		deepStrictEqual(tools.listQuestlogToolDefinitions(), [...questlogTools]);
		strictEqual(tools.getQuestlogToolByName('capture_rumor'), captureRumorTool);
	});
});
