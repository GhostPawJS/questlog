// The npm package behind the same interface as calls.ml: node test/calls.mjs <package> <database>
import { createInterface } from 'node:readline';
import { DatabaseSync } from 'node:sqlite';
import { pathToFileURL } from 'node:url';
import { handlerOf } from './handlers.mjs';

const [library, path] = process.argv.slice(2);
const { initQuestlogTables, tools } = await import(pathToFileURL(library).href);
const db = new DatabaseSync(path);
initQuestlogTables(db);
for await (const line of createInterface({ input: process.stdin })) {
	for (const start = Date.now(); Date.now() === start; );
	const tab = line.indexOf('\t');
	try {
		const run = handlerOf(tools, line.slice(0, tab));
		console.log(JSON.stringify(await run(db, JSON.parse(line.slice(tab + 1)))));
	} catch (error) {
		console.log(`!${error.message}`);
	}
}
db.close();
