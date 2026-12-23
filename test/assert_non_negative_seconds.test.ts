import { strictEqual, throws } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { assertNonNegative } from './support/core.ts';

describe('assertNonNegativeSeconds', () => {
	it('allows null, undefined, and non-negative integers', () => {
		strictEqual(assertNonNegative(null, 'x'), undefined);
		strictEqual(assertNonNegative(undefined, 'x'), undefined);
		strictEqual(assertNonNegative(0, 'x'), 0);
	});

	it('throws on negative seconds', () => {
		throws(() => assertNonNegative(-1, 'Quest estimate'), /Quest estimate must not be negative/);
	});
});
