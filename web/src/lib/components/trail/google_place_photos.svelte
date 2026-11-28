<script lang="ts">
	import { safeCreditHref } from "#lib/util/safe_credit_href.ts";
	import { onMount } from "svelte";

	export interface GooglePlacePhoto {
		name: string;
		widthPx?: number;
		heightPx?: number;
		authorName?: string;
		authorUri?: string;
		googleMapsUri?: string;
		rating?: number;
		userRatingCount?: number;
		proxyUrl: string;
	}

	export interface GooglePlacePhotosPayload {
		configured?: boolean;
		placeId?: string;
		displayName?: string;
		googleMapsUri?: string;
		rating?: number;
		userRatingCount?: number;
		photos?: GooglePlacePhoto[];
	}

	interface Props {
		trailId: string;
		googlePlaceId?: string;
		initialData?: GooglePlacePhotosPayload | null;
	}
	let { trailId, googlePlaceId, initialData = null }: Props = $props();

	let fetchedData = $state<GooglePlacePhotosPayload | null>(null);
	let payload = $derived(fetchedData ?? initialData);
	let photos = $derived(payload?.photos ?? []);
	let activePhoto = $state<GooglePlacePhoto | null>(null);

	let placeMapsHref = $derived(safeCreditHref(payload?.googleMapsUri ?? photos[0]?.googleMapsUri));
	let rating = $derived(payload?.rating ?? photos[0]?.rating);
	let userRatingCount = $derived(payload?.userRatingCount ?? photos[0]?.userRatingCount);

	onMount(() => {
		if (!trailId || !googlePlaceId) {
			return;
		}
		void fetch(`/api/v1/trails/${encodeURIComponent(trailId)}/google-photos`)
			.then((r) => (r.ok ? r.json() : null))
			.then((d: GooglePlacePhotosPayload | null) => {
				if (d && d.configured !== false && Array.isArray(d.photos)) {
					fetchedData = d;
				}
			})
			.catch(() => {});
	});
</script>

{#if photos.length > 0}
	<section data-testid="google-place-photos" class="my-4 space-y-2">
		<div class="flex flex-wrap items-center justify-between gap-2">
			<div class="flex flex-wrap items-center gap-2">
				<span class="text-xs font-semibold uppercase tracking-wide text-content/70">
					Fotografii comunitate
				</span>
				<span
					data-testid="google-maps-badge"
					class="inline-flex items-center gap-1 rounded-full border border-input-border/70 bg-content/[0.04] px-2 py-0.5 text-[11px] font-medium text-content/80"
				>
					Google Maps
				</span>
				{#if typeof rating === "number" && rating > 0}
					<span data-testid="google-place-rating" class="text-xs text-content/70">
						★ {rating.toFixed(1)}{#if typeof userRatingCount === "number" && userRatingCount > 0} ({userRatingCount}){/if}
					</span>
				{/if}
			</div>
			{#if placeMapsHref}
				<a
					data-testid="google-maps-place-link"
					href={placeMapsHref}
					target="_blank"
					rel="noopener noreferrer nofollow"
					class="text-xs font-medium text-primary underline hover:opacity-80"
				>
					Vezi pe Google Maps
				</a>
			{/if}
		</div>
		<div class="flex gap-2.5 overflow-x-auto pb-1">
			{#each photos as p (p.name)}
				{@const authorHref = safeCreditHref(p.authorUri)}
				<div class="w-40 shrink-0 space-y-1">
					<button
						type="button"
						onclick={() => (activePhoto = p)}
						class="group relative h-24 w-full overflow-hidden rounded-xl border border-input-border/60 bg-content/5 text-left cursor-pointer"
					>
						<img
							src={p.proxyUrl}
							alt={p.authorName ? `Fotografie Google Maps — ${p.authorName}` : "Fotografie Google Maps"}
							loading="lazy"
							class="h-full w-full object-cover transition group-hover:scale-105"
						/>
					</button>
					{#if p.authorName}
						<div class="truncate text-[11px] text-content/65">
							{#if authorHref}
								<a
									href={authorHref}
									target="_blank"
									rel="noopener noreferrer nofollow"
									class="underline hover:text-content"
								>
									{p.authorName}
								</a>
							{:else}
								<span>{p.authorName}</span>
							{/if}
						</div>
					{/if}
				</div>
			{/each}
		</div>
	</section>
{/if}

{#if activePhoto}
	{@const activeAuthorHref = safeCreditHref(activePhoto.authorUri)}
	{@const activeMapsHref = safeCreditHref(activePhoto.googleMapsUri) ?? placeMapsHref}
	<div
		role="dialog"
		aria-modal="true"
		aria-label="Fotografie Google Maps"
		class="fixed inset-0 z-50 flex items-center justify-center bg-black/75 p-4"
	>
		<button
			type="button"
			aria-label="Închide"
			class="fixed inset-0 h-full w-full cursor-default"
			onclick={() => (activePhoto = null)}
		></button>
		<div
			class="relative z-10 max-w-3xl overflow-hidden rounded-2xl border border-input-border/60 bg-menu-background shadow-2xl"
		>
			<img
				src={activePhoto.proxyUrl}
				alt={activePhoto.authorName ? `Fotografie Google Maps — ${activePhoto.authorName}` : "Fotografie Google Maps"}
				class="max-h-[75vh] w-auto object-contain"
			/>
			<div class="flex flex-wrap items-center justify-between gap-2 px-4 py-2.5 text-xs text-content">
				<div class="flex flex-wrap items-center gap-2">
					<span class="font-medium">Google Maps</span>
					{#if activePhoto.authorName}
						<span>·</span>
						{#if activeAuthorHref}
							<a
								href={activeAuthorHref}
								target="_blank"
								rel="noopener noreferrer nofollow"
								class="underline"
							>
								{activePhoto.authorName}
							</a>
						{:else}
							<span>{activePhoto.authorName}</span>
						{/if}
					{/if}
					{#if activeMapsHref}
						<span>·</span>
						<a
							href={activeMapsHref}
							target="_blank"
							rel="noopener noreferrer nofollow"
							class="underline"
						>
							Deschide în Google Maps
						</a>
					{/if}
				</div>
				<button
					type="button"
					class="rounded-lg bg-content/10 px-3 py-1 font-medium cursor-pointer"
					onclick={() => (activePhoto = null)}
				>
					Închide
				</button>
			</div>
		</div>
	</div>
{/if}
