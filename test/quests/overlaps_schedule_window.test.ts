import { strictEqual } from 'node:assert/strict';
import { describe, it } from 'node:test';
import { read } from '@ghostpaw/questlog';
import { openInitializedDb } from '../support/db.ts';

/** Whether a quest with such a schedule is listed for the window. */
function overlapsScheduleWindow(
	start: number | null,
	end: number | null,
	windowStart: number,
	windowEnd: number,
): boolean {
	const db = openInitializedDb();
	try {
		db.prepare(
			`INSERT INTO quests (title, objective, created_at, updated_at, scheduled_start_at, scheduled_end_at)
			 VALUES ('T', 'O', 0, 0, ?, ?)`,
		).run(start, end);
		return read.listScheduledForDay(db, windowStart, windowEnd).length === 1;
	} finally {
		db.close();
	}
}

describe('overlapsScheduleWindow', () => {
	it('returns false when start is null', () => {
		strictEqual(overlapsScheduleWindow(null, null, 0, 200), false);
	});

	it('treats null end as start (instant event)', () => {
		strictEqual(overlapsScheduleWindow(50, null, 0, 200), true);
		strictEqual(overlapsScheduleWindow(50, null, 60, 200), false);
	});

	it('detects overlap boundaries (half-open style)', () => {
		strictEqual(overlapsScheduleWindow(100, 200, 150, 250), true);
		strictEqual(overlapsScheduleWindow(100, 200, 0, 99), false);
		strictEqual(overlapsScheduleWindow(100, 200, 200, 300), true);
	});
});
