// One library call, with its answer in a form that every run and every build shares.
import { createHmac } from 'node:crypto';
import { timeless } from './database.mjs';

/**
 * Without what is drawn at random: ids, claims, secrets and the jitter below one second; nor the
 * number of the release.
 */
export const steady = (value) => {
	const text = JSON.stringify(value, (key, item) => {
		if (key === 'next_attempt_at' || key === 'nextAttemptAt') return Math.floor(item / 1000);
		// Events of the same moment are in the order of their ids, some of which are random.
		const events = key === 'events' && typeof item === 'string' ? JSON.parse(item) : item;
		if (key !== 'events' || typeof events[0] !== 'object') return events;
		const text = (event) =>
			event.occurredAt + JSON.stringify({ ...event, id: event.id.replace(/_[0-9a-f]{32}$/, '') });
		return events.toSorted((a, b) => (text(a) < text(b) ? -1 : 1));
	});
	return (
		text &&
		timeless(text)
			.replaceAll(/\b(d|e_claim|e_test)_[0-9a-f]{32}/g, '$1')
			.replaceAll(/"[0-9a-f]{32}([0-9a-f]{32})?"/g, '"hex"')
	);
};

/**
 * Calls `library[space][name]`. Webhooks go to a stand-in that checks the signature and answers with
 * `plan`: statuses, or the names of errors. The answer holds the result and what was sent.
 */
export async function perform(library, db, [space, name, ...args], plan) {
	const sent = [];
	const fetch = async (url, options) => {
		const { signal, headers, body, ...rest } = options;
		const { events, ...message } = JSON.parse(body);
		const secrets = db.prepare('SELECT secret FROM hook_targets').all();
		const text = `${headers['x-questlog-timestamp']}.${body}`;
		const isSigned = secrets.some(
			({ secret }) =>
				headers['x-questlog-signature'] ===
				`sha256=${createHmac('sha256', secret).update(text).digest('hex')}`,
		);
		sent.push([
			url,
			{ ...headers, 'x-questlog-signature': isSigned },
			message,
			{ events },
			rest,
			signal instanceof AbortSignal,
		]);
		const answer = plan[sent.length - 1] ?? 200;
		if (typeof answer === 'string') throw Object.assign(new Error('secret'), { name: answer });
		return new Response(null, { status: answer });
	};
	const given = structuredClone(args);
	if (name === 'tickQuestlog' || name === 'testHook') given.at(-1).fetch = fetch;
	let result;
	try {
		result = await library[space][name](db, ...given);
	} catch (error) {
		result = `${error.constructor.name}: ${error.message}`;
	}
	return steady([result, sent, result === undefined]);
}
