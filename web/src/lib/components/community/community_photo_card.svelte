<script lang="ts">
	import type { CommunityReelItem } from "../../../routes/comunitate/+page.ts";
	import {
		formatDistance,
		formatElevation,
		formatGroupedInt,
		formatTimeHHMM,
	} from "#lib/util/format_util.ts";
	import { _ } from "svelte-i18n";

	interface Props {
		item: CommunityReelItem;
		index: number;
	}

	let { item, index }: Props = $props();

	function cleanHandle(handle: string): string {
		return handle.trim().replace(/^@+/, "");
	}

	const handle = $derived(cleanHandle(item.authorHandle));

	const trailHref = $derived.by(() => {
		if (!item.trailId) return "/map";
		const author = handle || "romania";
		return `/map/trail/@${encodeURIComponent(author)}/${encodeURIComponent(item.trailId)}`;
	});

	const aspectClass = $derived.by(() => {
		const mod = index % 3;
		if (mod === 0) return "aspect-[3/4]";
		if (mod === 1) return "aspect-[4/5]";
		return "aspect-square";
	});

	const caption = $derived.by(() => {
		const author = item.authorName.trim() || (handle ? `@${handle}` : "");
		if (item.text.trim()) {
			return author ? `${author}: ${item.text.trim()}` : item.text.trim();
		}
		const parts = [
			item.location.trim(),
			item.distanceM && item.distanceM > 0 ? formatDistance(item.distanceM) : "",
			item.elevationGainM && item.elevationGainM > 0
				? `↑${formatElevation(item.elevationGainM)}`
				: "",
			item.durationS && item.durationS > 0 ? formatTimeHHMM(item.durationS) : "",
		].filter((part) => part && part !== "-");
		return parts.join(" · ");
	});
</script>

<article class="break-inside-avoid mb-6">
	<div
		class={`relative ${aspectClass} rounded-[24px] sm:rounded-[28px] overflow-hidden bg-sage dark:bg-menu-background`}
	>
		{#if item.photoUrl}
			<img
				src={item.photoUrl}
				alt={item.trailName || $_("site-community-heading")}
				loading="lazy"
				decoding="async"
				class="w-full h-full object-cover"
			/>
		{:else}
			<svg
				viewBox="0 0 300 360"
				class="w-full h-full"
				preserveAspectRatio="xMidYMid slice"
				aria-hidden="true"
			>
				<rect width="300" height="360" fill="#EEF2EC" />
				<path d="M-10 260 L90 155 L175 215 L240 130 L315 260 L315 370 L-10 370 Z" fill="#DDE9DF" />
				<path d="M-10 310 L110 215 L210 265 L315 205 L315 370 L-10 370 Z" fill="#CFE0D2" />
			</svg>
		{/if}

		{#if item.photoCount > 1}
			<span
				class="absolute top-3.5 right-3.5 px-2.5 py-1 rounded-full bg-ink/75 text-white text-[11.5px] font-semibold tabular-nums backdrop-blur-xs"
			>
				{item.photoIndex + 1}/{item.photoCount}
			</span>
		{/if}

		<a
			href={trailHref}
			class="absolute bottom-3.5 right-3.5 inline-flex items-center px-3.5 py-1.5 rounded-full bg-white/95 hover:bg-white text-ink text-[12.5px] font-bold shadow-sm transition-colors"
		>
			{$_("map-view-trail")}
		</a>
	</div>

	<div class="pt-3 px-0.5 space-y-1">
		<div class="flex items-baseline justify-between gap-2">
			<h2 class="text-[15.5px] font-extrabold leading-snug text-content line-clamp-1">
				{item.trailName}
			</h2>

			<span
				class="inline-flex items-center gap-1 text-[13px] font-semibold text-text-muted dark:text-content/75 tabular-nums shrink-0"
				aria-label={`${$_("site-community-likes")}: ${formatGroupedInt(item.likeCount)}`}
			>
				<svg
					class="w-3.5 h-3.5"
					viewBox="0 0 24 24"
					fill="currentColor"
					aria-hidden="true"
				>
					<path
						d="M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z"
					/>
				</svg>
				<span>{formatGroupedInt(item.likeCount)}</span>
			</span>
		</div>

		{#if caption}
			<p class="text-[13.5px] text-text-muted dark:text-content/75 leading-relaxed line-clamp-2">
				{caption}
			</p>
		{/if}
	</div>
</article>
