import type { QuestlogDb } from '../database.ts';
import { createMcpServer } from '../surfaces/mcp_server.ts';
import { openQuestlogDb } from './open_questlog_db.ts';
import { questlogMcpOptions } from './questlog_mcp_options.ts';
import { resolveQuestlogDbPath } from './resolve_questlog_db_path.ts';

export function questlogOwnedMcpServer(options: { db?: QuestlogDb; dbPath?: string }) {
	const path = resolveQuestlogDbPath(options.dbPath === undefined ? {} : { flag: options.dbPath });
	let memory: QuestlogDb | undefined;
	const config = questlogMcpOptions(() => options.db as QuestlogDb);
	const tools = config.tools.map((tool) => ({
		...tool,
		handler: async (_ctx: QuestlogDb, input: Record<string, unknown>) => {
			const owned = await openQuestlogDb(path, { readOnly: tool.readOnly });
			try {
				return await tool.handler(owned, input);
			} finally {
				owned.close();
			}
		},
	}));
	const server = options.db
		? createMcpServer(config)
		: path === ':memory:'
			? createMcpServer(
					questlogMcpOptions(async () => {
						memory = await openQuestlogDb(path);
						return memory;
					}),
				)
			: createMcpServer({ ...config, tools });
	return { server, close: () => memory?.close() };
}
