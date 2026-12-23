import { strictEqual, throws } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { assertNonNegative } from './support/core.ts';

describe('assertNonNegativeNumber', () => {
	it('allows null, undefined, and non-negative numbers', () => {
		strictEqual(assertNonNegative(null, 'x'), undefined);
		strictEqual(assertNonNegative(undefined, 'x'), undefined);
		strictEqual(assertNonNegative(0, 'x'), 0);
		strictEqual(assertNonNegative(3.5, 'x'), 3.5);
	});

	it('throws on negative finite values', () => {
		throws(() => assertNonNegative(-1, 'Offset'), /Offset must not be negative/);
		throws(() => assertNonNegative(-0.0001, 'Offset'), /Offset must not be negative/);
	});
});
