import type { QuestlogDb } from './database.ts';
import { questlogOwnedMcpServer } from './surface/questlog_owned_mcp_server.ts';

export { questlogMcpInstructions } from './surface/questlog_mcp_instructions.ts';
export { serveQuestlogMcp } from './surface/serve_questlog_mcp.ts';
export type { McpServerOptions } from './surfaces/mcp_server.ts';
export {
	createMcpServer,
	MCP_LATEST_PROTOCOL_VERSION,
	MCP_SUPPORTED_PROTOCOL_VERSIONS,
} from './surfaces/mcp_server.ts';
export { serveMcpStdio } from './surfaces/mcp_stdio.ts';
export type * from './surfaces/surface_types.ts';

export function createQuestlogMcpServer(options: { db?: QuestlogDb; dbPath?: string } = {}) {
	return questlogOwnedMcpServer(options).server;
}
