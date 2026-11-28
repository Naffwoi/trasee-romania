<script lang="ts">
	import {
		formatRoPhoneDisplay,
		resolveTrailSalvamontSummary,
	} from "#lib/emergency/salvamont_resolver.ts";
	import GPX from "#lib/models/gpx/gpx.ts";
	import type { Trail } from "#lib/models/trail.ts";
	import { extractRawTrackPoints } from "#lib/navigation/geo_math.ts";
	import { formatDistance } from "#lib/util/format_util.ts";
	import { decodePolyline } from "#lib/util/polyline_util.ts";
	import { locale } from "svelte-i18n";

	interface Props {
		trail: Trail;
	}

	let { trail }: Props = $props();

	let showLocalDispatches = $state(false);
	const isRo = $derived(($locale ?? "ro").toLowerCase().startsWith("ro"));

	const trackPoints = $derived.by(() => {
		if (trail.expand?.gpx) {
			const pts = extractRawTrackPoints(trail.expand.gpx);
			if (pts.length > 0) return pts;
		}
		if (trail.expand?.gpx_data) {
			try {
				const parsed = GPX.parse(trail.expand.gpx_data);
				const pts = extractRawTrackPoints(parsed);
				if (pts.length > 0) return pts;
			} catch {
				// Fallback below
			}
		}
		if (trail.polyline) {
			return decodePolyline(trail.polyline, 5).map(([lon, lat]) => ({ lat, lon }));
		}
		if (trail.lat !== undefined && trail.lon !== undefined) {
			return [{ lat: trail.lat, lon: trail.lon }];
		}
		return [];
	});

	const summary = $derived(
		resolveTrailSalvamontSummary(trackPoints, isRo ? "ro" : "en"),
	);
</script>

{#if summary}
	<div
		data-testid="trail-salvamont-card"
		class="rounded-2xl bg-white dark:bg-menu-background border border-border dark:border-input-border p-4 text-ink dark:text-content space-y-3"
	>
		<div class="flex flex-wrap items-start justify-between gap-2">
			<div class="flex items-start gap-2.5">
				<span
					class="w-8 h-8 rounded-full bg-forest text-white flex items-center justify-center text-sm font-extrabold shrink-0"
					aria-hidden="true"
				>
					+
				</span>
				<div>
					<h5 class="text-sm font-extrabold tracking-tight text-ink dark:text-content">
						{isRo ? "Acoperire Salvamont" : "Mountain Rescue (Salvamont)"}
					</h5>
					<p class="text-xs text-text-muted dark:text-content/70 tabular-nums mt-0.5">
						{summary.nearestBase.point.name} · {formatDistance(
							Math.round(summary.nearestBase.distanceM),
							{ compact: true },
						)}
						{#if summary.nearestRefuge}
							· {summary.nearestRefuge.point.name} ({formatDistance(
								Math.round(summary.nearestRefuge.distanceM),
								{ compact: true },
							)})
						{/if}
					</p>
				</div>
			</div>

			{#if summary.isRidgeBorderTrail}
				<span
					class="px-2.5 py-0.5 rounded-full bg-mint text-forest dark:bg-secondary-hover dark:text-primary text-[11px] font-semibold"
				>
					{isRo ? "Graniță montană" : "Multi-jurisdiction ridge"}
				</span>
			{/if}
		</div>

		<div class="flex flex-wrap items-center gap-2">
			<a
				href="tel:112"
				class="inline-flex items-center gap-1.5 px-3.5 min-h-10 rounded-full bg-sos hover:opacity-90 text-white text-xs font-extrabold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-sos transition-opacity"
			>
				<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
					<path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
				</svg>
				<span>112</span>
			</a>
			<a
				href="tel:+40725826668"
				class="inline-flex items-center gap-1.5 px-3.5 min-h-10 rounded-full bg-ink hover:bg-ink/90 text-white text-xs font-bold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-forest transition-colors"
			>
				<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
					<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z" />
				</svg>
				<span>0-SALVAMONT (0725 826 668)</span>
			</a>
			{#if summary.services.length > 0}
				<button
					type="button"
					aria-expanded={showLocalDispatches}
					onclick={() => (showLocalDispatches = !showLocalDispatches)}
					class="inline-flex items-center gap-1.5 px-3.5 min-h-10 rounded-full bg-sage hover:bg-border border border-border dark:bg-secondary-hover dark:border-input-border text-ink dark:text-content text-xs font-semibold cursor-pointer focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-forest transition-colors"
				>
					<span>
						{isRo
							? `Dispecerate locale (${summary.services.length})`
							: `Local dispatches (${summary.services.length})`}
					</span>
					<svg
						class="w-3.5 h-3.5 transition-transform {showLocalDispatches ? 'rotate-180' : ''}"
						viewBox="0 0 24 24"
						fill="none"
						stroke="currentColor"
						stroke-width="2"
						stroke-linecap="round"
						stroke-linejoin="round"
						aria-hidden="true"
					>
						<path d="m6 9 6 6 6-6" />
					</svg>
				</button>
			{/if}
		</div>

		{#if showLocalDispatches && summary.services.length > 0}
			<div class="flex flex-wrap items-center gap-1.5 pt-1">
				{#each summary.services as entry (entry.service.id)}
					<a
						href={`tel:${entry.service.primaryPhone}`}
						class="inline-flex items-center gap-1.5 px-3 min-h-9 rounded-full bg-sage hover:bg-border border border-border dark:bg-secondary-hover dark:border-input-border text-ink dark:text-content text-xs font-semibold focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-forest"
					>
						<svg class="w-3 h-3 opacity-70" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
							<path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
						</svg>
						<span>{entry.service.shortName}: {formatRoPhoneDisplay(entry.service.primaryPhone)}</span>
					</a>
				{/each}
			</div>
		{/if}
	</div>
{/if}
