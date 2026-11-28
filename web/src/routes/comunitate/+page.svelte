<script lang="ts">
	import CommunityPhotoCard from "#lib/components/community/community_photo_card.svelte";
	import CommunitySidebar from "#lib/components/community/community_sidebar.svelte";
	import { PRELAUNCH_PHOTOS } from "#lib/components/prelaunch/prelaunch_photos.ts";
	import { page } from "$app/state";
	import { currentUser } from "#lib/stores/user_store.ts";
	import { untrack } from "svelte";
	import { _ } from "svelte-i18n";
	import {
		_parseCommunityReelsPayload,
		type CommunityReelItem,
		type CommunityReelsPageData,
	} from "./+page.ts";

	type FeedTab = "nearby" | "country" | "friends";

	let { data }: { data: CommunityReelsPageData } = $props();

	const viewer = $derived($currentUser === undefined ? page.data.user : $currentUser);

	let activeTab = $state<FeedTab>("country");
	let items = $state<CommunityReelItem[]>(untrack(() => data.items));
	let nextCursor = $state<string>(untrack(() => data.nextCursor));
	let hasMore = $state<boolean>(untrack(() => data.hasMore));
	let loadError = $state<boolean>(untrack(() => data.loadError));
	let loadingTab = $state<boolean>(false);
	let loadingMore = $state<boolean>(false);

	let nearbyCoords = $state<{ lat: number; lon: number } | null>(null);
	let locating = $state<boolean>(false);
	let geoPromptNeeded = $state<boolean>(false);

	let activeRequestId = 0;

	const tabs: Array<{ id: FeedTab; labelKey: string }> = [
		{ id: "nearby", labelKey: "site-community-tab-near-me" },
		{ id: "country", labelKey: "site-community-tab-recent" },
		{ id: "friends", labelKey: "site-community-tab-friends" },
	];

	const prelaunchShowcase = [
		{
			id: "preview-piatra-craiului",
			photo: PRELAUNCH_PHOTOS.tower,
			title: "Piatra Craiului",
			massif: "Carpații Meridionali",
			aspect: "aspect-[3/4]",
		},
		{
			id: "preview-valea-cerbului",
			photo: PRELAUNCH_PHOTOS.clouds,
			title: "Valea Cerbului",
			massif: "Bucegi",
			aspect: "aspect-[4/5]",
		},
		{
			id: "preview-ciucas",
			photo: PRELAUNCH_PHOTOS.rocks,
			title: "Ciucaș",
			massif: "Carpații de Curbură",
			aspect: "aspect-square",
		},
		{
			id: "preview-creasta-bucegilor",
			photo: PRELAUNCH_PHOTOS.ridge,
			title: "Creasta Bucegilor",
			massif: "Bucegi",
			aspect: "aspect-[4/5]",
		},
	] as const;

	function buildQueryUrl(tab: FeedTab, cursor?: string): string {
		const params = new URLSearchParams({
			tab,
			limit: "18",
		});
		if (tab === "nearby" && nearbyCoords) {
			params.set("lat", nearbyCoords.lat.toFixed(5));
			params.set("lon", nearbyCoords.lon.toFixed(5));
		}
		if (cursor) {
			params.set("cursor", cursor);
		}
		return `/api/v1/community/reels?${params.toString()}`;
	}

	async function fetchReels(tab: FeedTab, opts: { append?: boolean; cursor?: string } = {}) {
		const requestId = ++activeRequestId;
		if (opts.append) {
			loadingMore = true;
		} else {
			loadingTab = true;
			loadError = false;
		}

		try {
			const res = await fetch(buildQueryUrl(tab, opts.cursor), {
				headers: { Accept: "application/json" },
			});
			if (requestId !== activeRequestId) return;
			if (!res.ok) {
				if (!opts.append) {
					items = [];
					nextCursor = "";
					hasMore = false;
				}
				loadError = true;
				return;
			}
			const parsed = _parseCommunityReelsPayload(await res.json());
			if (requestId !== activeRequestId) return;

			if (opts.append) {
				const seen = new Set(items.map((entry) => entry.id));
				const uniqueNew = parsed.items.filter((entry) => !seen.has(entry.id));
				items = [...items, ...uniqueNew];
			} else {
				items = parsed.items;
			}
			nextCursor = parsed.nextCursor;
			hasMore = parsed.hasMore;
			loadError = false;
		} catch {
			if (requestId !== activeRequestId) return;
			if (!opts.append) {
				items = [];
				nextCursor = "";
				hasMore = false;
			}
			loadError = true;
		} finally {
			if (requestId === activeRequestId) {
				loadingTab = false;
				loadingMore = false;
			}
		}
	}

	function requestNearbyLocation() {
		if (typeof navigator === "undefined" || !("geolocation" in navigator)) {
			geoPromptNeeded = true;
			locating = false;
			return;
		}
		locating = true;
		geoPromptNeeded = false;
		loadError = false;

		navigator.geolocation.getCurrentPosition(
			(pos) => {
				locating = false;
				nearbyCoords = {
					lat: pos.coords.latitude,
					lon: pos.coords.longitude,
				};
				geoPromptNeeded = false;
				if (activeTab === "nearby") {
					void fetchReels("nearby");
				}
			},
			() => {
				locating = false;
				geoPromptNeeded = true;
			},
			{
				enableHighAccuracy: false,
				timeout: 10_000,
				maximumAge: 300_000,
			},
		);
	}

	function selectTab(tab: FeedTab) {
		if (tab === activeTab && !loadError && !(tab === "nearby" && geoPromptNeeded)) {
			return;
		}
		activeTab = tab;
		loadError = false;

		if (tab === "friends" && !viewer) {
			activeRequestId++;
			items = [];
			nextCursor = "";
			hasMore = false;
			loadingTab = false;
			return;
		}

		if (tab === "nearby") {
			if (nearbyCoords) {
				geoPromptNeeded = false;
				void fetchReels("nearby");
			} else {
				items = [];
				nextCursor = "";
				hasMore = false;
				requestNearbyLocation();
			}
			return;
		}

		void fetchReels(tab);
	}

	function handleLoadMore() {
		if (!hasMore || !nextCursor || loadingMore) return;
		void fetchReels(activeTab, { append: true, cursor: nextCursor });
	}
</script>

<svelte:head>
	<title>{$_("site-community-title")}</title>
</svelte:head>

<main class="bg-menu-background dark:bg-background text-content">
	<div class="max-w-[1440px] mx-auto px-4 sm:px-8 lg:px-[88px] py-8 sm:py-12 space-y-8 sm:space-y-10">
		<header class="flex flex-col lg:flex-row lg:items-end justify-between gap-6">
			<div class="space-y-3">
				<h1
					class="text-[40px] sm:text-[56px] lg:text-[72px] font-extrabold tracking-[-0.03em] leading-[1.02] text-content"
				>
					{$_("site-community-heading")}
				</h1>
				<p class="text-[16px] sm:text-[18px] text-text-muted dark:text-content/75 leading-relaxed max-w-[540px]">
					{$_("site-community-subtitle-photos")}
				</p>
			</div>

			<div
				role="tablist"
				aria-label={$_("site-community-heading")}
				class="flex flex-wrap items-center gap-2.5 lg:pb-1 shrink-0"
			>
				{#each tabs as tab (tab.id)}
					<button
						type="button"
						role="tab"
						aria-selected={activeTab === tab.id}
						onclick={() => selectTab(tab.id)}
						class={`min-h-11 px-5 rounded-full text-[14px] font-semibold border transition-colors ${
							activeTab === tab.id
								? "bg-ink text-white border-ink dark:bg-primary dark:text-content-inverse dark:border-primary"
								: "bg-menu-background text-content border-border hover:bg-secondary-hover"
						}`}
					>
						{$_(tab.labelKey)}
					</button>
				{/each}
			</div>
		</header>

		<div class="grid grid-cols-1 lg:grid-cols-[1fr_340px] gap-10 items-start">
			<div class="min-w-0">
				{#if activeTab === "friends" && !viewer}
					<section
						class="rounded-3xl bg-sage dark:bg-menu-background border border-border p-7 sm:p-10 text-center space-y-4"
					>
						<p class="text-base text-text-secondary dark:text-content/80">
							{$_("site-community-friends-login")}
						</p>
						<a
							href="/login?r=/comunitate"
							class="inline-flex items-center justify-center h-11 px-6 rounded-full bg-forest hover:bg-forest-hover text-white font-semibold text-sm transition-colors"
						>
							{$_("site-nav-login")}
						</a>
					</section>
				{:else if activeTab === "nearby" && geoPromptNeeded && !nearbyCoords}
					<section
						class="rounded-3xl bg-sage dark:bg-menu-background border border-border p-7 sm:p-10 text-center space-y-4"
					>
						<p class="text-base text-text-secondary dark:text-content/80">
							{$_("site-community-nearby-prompt")}
						</p>
						<button
							type="button"
							onclick={requestNearbyLocation}
							class="inline-flex items-center justify-center gap-2 h-11 px-6 rounded-full bg-forest hover:bg-forest-hover text-white font-semibold text-sm transition-colors"
						>
							<svg
								class="w-4 h-4"
								viewBox="0 0 24 24"
								fill="none"
								stroke="currentColor"
								stroke-width="2"
								stroke-linecap="round"
								stroke-linejoin="round"
								aria-hidden="true"
							>
								<circle cx="12" cy="12" r="3" />
								<path d="M12 2v4m0 12v4M2 12h4m12 0h4" />
							</svg>
							<span>{$_("site-community-nearby-enable")}</span>
						</button>
					</section>
				{:else if loadingTab || locating}
					<div
						class="rounded-3xl bg-sage dark:bg-menu-background border border-border p-10 flex items-center justify-center gap-3 text-sm text-text-muted dark:text-content/75"
						aria-live="polite"
					>
						<span class="spinner-small" aria-hidden="true"></span>
						<span>{$_("site-community-loading")}</span>
					</div>
				{:else if loadError && items.length === 0}
					<section
						class="rounded-3xl bg-sage dark:bg-menu-background border border-border p-7 sm:p-10 text-center space-y-4"
					>
						<p class="text-base text-text-secondary dark:text-content/80">
							{$_("site-community-error")}
						</p>
						<button
							type="button"
							onclick={() => fetchReels(activeTab)}
							class="inline-flex items-center justify-center h-11 px-6 rounded-full bg-forest hover:bg-forest-hover text-white font-semibold text-sm transition-colors"
						>
							{$_("site-community-retry")}
						</button>
					</section>
				{:else if items.length === 0}
					<section aria-label={$_("site-community-heading")} class="space-y-6">
						<div class="rounded-2xl bg-sage dark:bg-menu-background border border-border px-5 py-4 flex flex-col sm:flex-row sm:items-center justify-between gap-3">
							<p class="text-[14px] text-text-secondary dark:text-content/80">
								{$_("site-community-preview-note")}
							</p>
							<a
								href="/map"
								class="text-[13.5px] font-semibold text-forest dark:text-primary hover:underline shrink-0"
							>
								{$_("site-community-open-map")}
							</a>
						</div>

						<!-- Temporary illustrative gallery when no live community photos exist yet -->
						<div class="columns-1 sm:columns-2 xl:columns-3 gap-5">
							{#each prelaunchShowcase as card (card.id)}
								<article class="break-inside-avoid mb-6">
									<div
										class={`relative ${card.aspect} rounded-[24px] sm:rounded-[28px] overflow-hidden bg-sage dark:bg-menu-background`}
									>
										<img
											src={card.photo.src}
											alt={card.photo.alt}
											loading="lazy"
											decoding="async"
											class="w-full h-full object-cover"
										/>
										<a
											href="/map"
											class="absolute bottom-3.5 right-3.5 inline-flex items-center px-3.5 py-1.5 rounded-full bg-white/95 hover:bg-white text-ink text-[12.5px] font-bold shadow-sm transition-colors"
										>
											{$_("map-view-trail")}
										</a>
									</div>
									<div class="pt-3 px-0.5 space-y-1">
										<h2 class="text-[15.5px] font-extrabold leading-snug text-content">
											{card.title}
										</h2>
										<p class="text-[13.5px] text-text-muted dark:text-content/75">
											{$_("photo-credit-illustrative", { values: { massif: card.massif } })}
										</p>
									</div>
								</article>
							{/each}
						</div>
					</section>
				{:else}
					<section aria-label={$_("site-community-heading")} class="space-y-8">
						<div class="columns-1 sm:columns-2 xl:columns-3 gap-5">
							{#each items as item, idx (item.id)}
								<CommunityPhotoCard {item} index={idx} />
							{/each}
						</div>

						{#if hasMore && nextCursor}
							<div class="flex justify-center">
								<button
									type="button"
									onclick={handleLoadMore}
									disabled={loadingMore}
									class="h-12 px-7 rounded-full bg-forest hover:bg-forest-hover text-white font-semibold text-[14.5px] disabled:opacity-60 transition-colors"
								>
									{loadingMore ? $_("site-community-loading") : $_("site-community-load-more")}
								</button>
							</div>
						{/if}
					</section>
				{/if}
			</div>

			<CommunitySidebar />
		</div>
	</div>
</main>
