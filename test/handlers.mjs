/** What runs a tool: its definition or, with BARE, the exported function that trusts its input. */
export const handlerOf = (tools, name) => {
	const camel = name.replace(/_(.)/g, (_, letter) => letter.toUpperCase());
	return (
		(process.env.BARE && tools[`${camel}ToolHandler`]) || tools.getQuestlogToolByName(name).handler
	);
};
