import { parse } from 'node:path';
import type { QuestlogDb } from '../database.ts';

export function hookLabel(db: QuestlogDb, name?: string): string {
	return hookLabelForPath(db, name);
}

export function hookLabelForPath(db: QuestlogDb, name?: string, source?: string): string {
	if (name !== undefined) {
		if (!name.trim()) throw new Error('Expected a nonempty database label');
		db.prepare(
			'INSERT INTO hook_settings(id, label) VALUES (1, ?) ON CONFLICT(id) DO UPDATE SET label = excluded.label',
		).run(name);
	}
	const saved = db.prepare('SELECT label FROM hook_settings WHERE id = 1').get();
	if (saved) return String(saved.label);
	// SQLite lists the main database first. A memory snapshot needs its source filename.
	const path = source ?? db.prepare('PRAGMA database_list').get()?.file;
	return path ? parse(String(path)).name : 'questlog';
}
