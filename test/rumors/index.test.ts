import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { read, write } from '@ghostpaw/questlog';

const rumors = { ...read, ...write };

describe('rumors barrel', () => {
	it('exports rumor capture and resolution helpers', () => {
		strictEqual(typeof rumors.captureRumor, 'function');
		strictEqual(typeof rumors.getRumorDetail, 'function');
		strictEqual(typeof rumors.dismissRumor, 'function');
	});
});
