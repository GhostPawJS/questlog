/** One library call, with its answer in a form that every run and every build shares. */
export function perform(
	library: object,
	db: object,
	call: readonly unknown[],
	plan: readonly (number | string)[],
): Promise<string>;
