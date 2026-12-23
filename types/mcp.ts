/** @ghostpaw/questlog/mcp: Model Context Protocol servers for questlog and for custom tools. */
import type { Readable, Writable } from 'node:stream';
import type { QuestlogDb } from './database.ts';

declare const questlogMcpInstructions =
	'Questlog manages local tasks, calendar commitments, and recurring work. Search before creating work, inspect before changing it, and keep uncertain work as rumors. Use unlock prerequisites to sequence work. run_quest refuses blocked starts unless force is true. Review commitments and resolve work with an honest outcome.';

declare function serveQuestlogMcp(options?: { db?: QuestlogDb; dbPath?: string }): Promise<void>;

interface JsonSchema {
	type?: string | readonly string[] | undefined;
	description?: string | undefined;
	properties?: Record<string, JsonSchema> | undefined;
	required?: readonly string[] | undefined;
	enum?: readonly unknown[] | undefined;
	items?: JsonSchema | undefined;
	oneOf?: readonly JsonSchema[] | undefined;
}
interface SurfaceTool<TCtx> {
	name: string;
	title?: string;
	description: string;
	inputSchema: JsonSchema & {
		type: 'object';
	};
	whenToUse?: string;
	whenNotToUse?: string;
	readOnly?: boolean;
	sideEffects?: string;
	handler(ctx: TCtx, input: Record<string, unknown>): unknown | Promise<unknown>;
}
interface ToolAnnotations {
	readOnlyHint: boolean;
	destructiveHint: boolean;
	idempotentHint: boolean;
	openWorldHint: boolean;
}
interface JsonRpcRequest {
	jsonrpc: '2.0';
	id?: string | number | null;
	method: string;
	params?: Record<string, unknown>;
}
interface JsonRpcError {
	code: number;
	message: string;
	data?: unknown;
}
type JsonRpcResponse = {
	jsonrpc: '2.0';
	id: string | number | null;
} & (
	| {
			result: object;
	  }
	| {
			error: JsonRpcError;
	  }
);
interface McpServer {
	handleMessage(msg: unknown): Promise<object | undefined>;
	handleLine(line: string): Promise<string | undefined>;
}
declare function isErrorResult(result: unknown): boolean;

declare const MCP_LATEST_PROTOCOL_VERSION = '2026-07-28';
declare const MCP_SUPPORTED_PROTOCOL_VERSIONS: readonly [
	'2026-07-28',
	'2025-11-25',
	'2025-06-18',
	'2025-03-26',
	'2024-11-05',
];
interface McpServerOptions<TCtx> {
	name: string;
	version: string;
	title?: string;
	description?: string;
	instructions?: string;
	tools: readonly SurfaceTool<TCtx>[];
	context: () => TCtx | Promise<TCtx>;
	annotations?: (tool: SurfaceTool<TCtx>) => ToolAnnotations;
	isErrorResult?: (result: unknown) => boolean;
}
declare function createMcpServer<TCtx>(options: McpServerOptions<TCtx>): McpServer;

declare function serveMcpStdio(
	server: McpServer,
	options?: {
		input?: Readable;
		output?: Writable;
	},
): Promise<void>;

declare function createQuestlogMcpServer(options?: { db?: QuestlogDb; dbPath?: string }): McpServer;

export {
	type JsonRpcError,
	type JsonRpcRequest,
	type JsonRpcResponse,
	type JsonSchema,
	MCP_LATEST_PROTOCOL_VERSION,
	MCP_SUPPORTED_PROTOCOL_VERSIONS,
	type McpServer,
	type McpServerOptions,
	type SurfaceTool,
	type ToolAnnotations,
	createMcpServer,
	createQuestlogMcpServer,
	isErrorResult,
	questlogMcpInstructions,
	serveMcpStdio,
	serveQuestlogMcp,
};
