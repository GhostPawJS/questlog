import type { QuestlogDb } from '../database.ts';
import { serveMcpStdio } from '../surfaces/mcp_stdio.ts';
import { questlogOwnedMcpServer } from './questlog_owned_mcp_server.ts';

export async function serveQuestlogMcp(
	options: { db?: QuestlogDb; dbPath?: string } = {},
): Promise<void> {
	const { server, close } = questlogOwnedMcpServer(options);
	try {
		await serveMcpStdio(server);
	} finally {
		close();
	}
}
