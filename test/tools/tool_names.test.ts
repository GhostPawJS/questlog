import { deepStrictEqual, strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { tools } from '@ghostpaw/questlog';
import { toolNames } from '../support/core.ts';

const { questlogTools } = tools;

describe('tool_names', () => {
	it('exports unique canonical tool names that match the registry set', () => {
		const names = toolNames;

		strictEqual(names.length, 14);
		strictEqual(new Set(names).size, names.length);
		for (const name of names) {
			strictEqual(/^[a-z]+(?:_[a-z]+)*$/.test(name), true);
		}

		deepStrictEqual([...names].sort(), questlogTools.map((tool) => tool.name).sort());
	});
});
