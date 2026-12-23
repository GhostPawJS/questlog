import { run } from '#melange/main.js';
import { serveQuestlogMcp } from './mcp.js';

const { node } = process.versions;
if (Number(node.split('.')[0]) >= 24) run((dbPath) => serveQuestlogMcp({ dbPath }));
else {
	process.stderr.write(
		`questlog needs Node 24+ (found ${node}). Install Node 24+ (e.g. via nvm, mise or your package manager) or put it first on PATH.\n`,
	);
	process.exitCode = 2;
}
