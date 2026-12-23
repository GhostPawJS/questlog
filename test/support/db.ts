import { DatabaseSync } from 'node:sqlite';
import { initQuestlogTables } from '@ghostpaw/questlog';

/** An empty in-memory database. */
export async function openTestDatabase(): Promise<DatabaseSync> {
	return new DatabaseSync(':memory:');
}

/** An in-memory database with the full questlog schema. */
export function openInitializedDb(): DatabaseSync {
	const db = new DatabaseSync(':memory:');
	initQuestlogTables(db);
	return db;
}

export async function createInitializedQuestlogDb(): Promise<DatabaseSync> {
	return openInitializedDb();
}
