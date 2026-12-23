// Logical content of a database: schema, and every table in the order of its rows.
import { join } from 'node:path';
import { DatabaseSync } from 'node:sqlite';

/** Without the number of the release that ran. */
export const timeless = (text) =>
	text.replace(/(^|questlog(?:[ /]|\\*",\\*"version\\*":\\*"))\d+\.\d+\.\d+/g, '$1<version>');

/** Ids, secrets and tokens that no two runs share. */
export const steady = (text) =>
	timeless(text)
		.replace(/\b(e_claim|e_test|d)_[0-9a-f]{32}\b/g, '$1_<random>')
		.replace(/\b[0-9a-f]{64}\b/g, '<secret>')
		.replace(/("claim":\s*)"[0-9a-f]{32}"/g, '$1"<token>"');

/** Output of a program that ran in `cwd`: only paths and the build variant may differ. */
export const neutral = (text, cwd) =>
	steady(text)
		.replaceAll(join('/private', cwd), '<cwd>')
		.replaceAll(cwd, '<cwd>')
		.replace(/\((npm|binary, [a-z0-9-]+|library)\)/g, '(<variant>)')
		.replace(/"variant":"\w+","target":("[\w-]+"|null)/g, '<variant>');

export function dump(path) {
	const db = new DatabaseSync(path, { readOnly: true });
	try {
		const all = (sql) =>
			db
				.prepare(sql)
				.all()
				.map((row) => steady(JSON.stringify(row)));
		const tables = db
			.prepare(
				"SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE '%fts%' AND name NOT LIKE 'sqlite_%' ORDER BY name",
			)
			.all()
			.map((row) => row.name);
		const has = db.prepare('SELECT 1 FROM sqlite_master WHERE name = ?');
		const indexed = (table) =>
			has.get(table) &&
			all(
				`SELECT rowid, rank FROM ${table} WHERE ${table} MATCH 'a* OR d* OR t* OR c* OR r*' ORDER BY rowid`,
			);
		return {
			schema: all(
				"SELECT type, name, sql FROM sqlite_master WHERE name NOT LIKE '%_fts_%' ORDER BY name",
			),
			...Object.fromEntries(
				tables.map((name) => {
					const rows = all(`SELECT * FROM ${name} ORDER BY rowid`);
					// Those of one moment come in the order of their random ids.
					return [name, name.startsWith('hook_') ? rows.sort() : rows];
				}),
			),
			types: all(
				'SELECT typeof(created_at), typeof(due_at), typeof(started_at), typeof(spawned_for_at) FROM quests ORDER BY id',
			),
			quests_index: indexed('quests_fts'),
			rumors_index: indexed('rumors_fts'),
			integrity: all('PRAGMA integrity_check'),
		};
	} finally {
		db.close();
	}
}

/** Names of the parts that differ. */
export function differences(left, right) {
	const [a, b] = [dump(left), dump(right)];
	return Object.keys({ ...a, ...b })
		.filter((part) => JSON.stringify(a[part]) !== JSON.stringify(b[part]))
		.map((part) => {
			const [x = [], y = []] = [a[part], b[part]];
			const at = x.findIndex((row, index) => row !== y[index]);
			return `${part}[${at}] of ${x.length}/${y.length}:\n  new: ${x[at]?.slice(0, 500)}\n  old: ${y[at]?.slice(0, 500)}`;
		});
}
