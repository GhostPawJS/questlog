import type { MarkerId } from '@ghostpaw/questlog';
import { markers } from '@ghostpaw/questlog';

interface QuestMarkerProps {
	markerId: MarkerId | null;
	size?: 'sm' | 'md' | 'lg';
}

export function QuestMarker({ markerId, size = 'md' }: QuestMarkerProps) {
	if (markerId === null) return null;

	const def = markers.markerLookup[markerId];
	const familyClass = def.family === 'attention' ? 'attention' : '';

	return (
		<span
			role="img"
			class={`marker ${size} ${def.wowColor} ${familyClass} ${def.htmlClass}`}
			title={def.label}
			aria-label={def.plainText}
		>
			{def.symbol}
		</span>
	);
}
