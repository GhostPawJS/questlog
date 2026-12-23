import { run } from '#melange/main.js';
import { serveQuestlogMcp } from './mcp.js';

run((dbPath) => serveQuestlogMcp({ dbPath }));
