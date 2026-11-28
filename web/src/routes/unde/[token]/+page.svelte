<script lang="ts">
	import {
		WATCH_POLL_INTERVAL_MS,
		computeMembersBounds,
		createVisibilityAwarePoller,
		fetchWatchSnapshot,
		formatWatchUpdatedAge,
		type WatchMemberDto,
		type WatchPayloadDto,
	} from "#lib/live/watch_view.ts";
	import { formatClock24h, formatElevation } from "#lib/util/format_util.ts";
	import { massifFor } from "#lib/util/massif_util.ts";
	import {
		absolutizeStyleTransform,
		baseMapStyles,
	} from "#lib/vendor/maplibre-layer-manager/layers.ts";
	import * as M from "maplibre-gl";
	import "maplibre-gl/dist/maplibre-gl.css";
	import "#lib/util/maplibre_worker.ts";
	import { onDestroy, onMount } from "svelte";
	import { _ } from "svelte-i18n";
	import type { PageData } from "./$types";

	interface Props {
		data: PageData;
	}

	const MARKER_PALETTE = ["#1F5A4E", "#4A9183", "#8A9A94"] as const;

	let { data }: Props = $props();

	let mapContainer = $state<HTMLDivElement | null>(null);
	let loading = $state(true);
	let notFound = $state(false);
	let errorKind = $state<"rate_limited" | "error" | null>(null);
	let snapshot = $state<WatchPayloadDto | null>(null);
	let nowMs = $state(Date.now());
	let lastFetchedAtMs = $state<number | null>(null);

	let map: M.Map | null = null;
	let markers: M.Marker[] = [];
	let mapResizeObserver: ResizeObserver | null = null;
	let hasFittedInitialBounds = false;
	let poller: { start: () => void; stop: () => void } | null = null;
	let activeController: AbortController | null = null;

	function memberInitial(name: string): string {
		const trimmed = name.trim();
		return trimmed ? trimmed.charAt(0).toUpperCase() : "D";
	}

	function markerColorFor(member: WatchMemberDto, index: number): string {
		if (member.offTrail) return "#B62F24";
		return MARKER_PALETTE[index % MARKER_PALETTE.length];
	}

	function clearMarkers() {
		for (const marker of markers) {
			marker.remove();
		}
		markers = [];
	}

	function syncMarkers(members: readonly WatchMemberDto[]) {
		if (!map) return;
		clearMarkers();

		members.forEach((member, index) => {
			const el = document.createElement("button");
			el.type = "button";
			el.className =
				"w-9 h-9 rounded-full flex items-center justify-center text-xs font-extrabold text-white border-[2.5px] border-white shadow-md cursor-pointer";
			el.style.backgroundColor = markerColorFor(member, index);
			el.textContent = memberInitial(member.displayName);
			el.setAttribute("aria-label", member.displayName);

			const popupEl = document.createElement("div");
			popupEl.className = "p-2 text-xs text-ink";
			const nameEl = document.createElement("div");
			nameEl.className = "font-bold";
			nameEl.textContent = member.displayName;
			popupEl.appendChild(nameEl);

			const coordsEl = document.createElement("div");
			coordsEl.className = "text-[11px] text-text-muted mt-0.5 font-mono";
			coordsEl.textContent = `${member.lat.toFixed(5)}, ${member.lon.toFixed(5)}`;
			popupEl.appendChild(coordsEl);

			const marker = new M.Marker({ element: el, anchor: "center" })
				.setLngLat([member.lon, member.lat])
				.setPopup(new M.Popup({ offset: 22 }).setDOMContent(popupEl))
				.addTo(map!);
			markers.push(marker);
		});

		if (!hasFittedInitialBounds && members.length > 0) {
			const bounds = computeMembersBounds(members);
			if (bounds) {
				hasFittedInitialBounds = true;
				if (members.length === 1) {
					map.flyTo({ center: bounds[0], zoom: 14, duration: 500 });
				} else {
					map.fitBounds(bounds, { padding: 64, maxZoom: 15, duration: 500 });
				}
			}
		}
	}

	function focusMember(member: WatchMemberDto) {
		if (!map) return;
		map.flyTo({
			center: [member.lon, member.lat],
			zoom: Math.max(map.getZoom(), 14),
			duration: 450,
		});
	}

	async function pollOnce() {
		activeController?.abort();
		const controller = new AbortController();
		activeController = controller;

		const res = await fetchWatchSnapshot(data.token, fetch, controller.signal);
		if (controller.signal.aborted) return;

		loading = false;
		nowMs = Date.now();

		if (res.ok) {
			notFound = false;
			errorKind = null;
			snapshot = res.data;
			lastFetchedAtMs = nowMs;
			syncMarkers(res.data.members);
			return;
		}

		if (res.kind === "not_found") {
			notFound = true;
			errorKind = null;
			snapshot = null;
			clearMarkers();
			poller?.stop();
			return;
		}

		errorKind = res.kind;
	}

	function formatExpiryTime(iso: string): string {
		const ms = Date.parse(iso);
		if (!Number.isFinite(ms)) return "";
		return formatClock24h(new Date(ms));
	}

	function memberElevation(member: WatchMemberDto): number | null {
		const m = member as WatchMemberDto & {
			ele?: unknown;
			altitude?: unknown;
			elevation?: unknown;
			elevationM?: unknown;
		};
		for (const raw of [m.elevationM, m.ele, m.altitude, m.elevation]) {
			if (typeof raw === "number" && Number.isFinite(raw)) return raw;
		}
		return null;
	}

	function memberStatusLabel(member: WatchMemberDto): string {
		if (member.offTrail) return $_("family.status_off_trail");
		if (member.stationary) return $_("family.status_stationary");
		const ele = memberElevation(member);
		if (ele !== null) {
			return $_("family.on_trail_ele", {
				values: { ele: formatElevation(ele) },
				default: `pe traseu, la ${formatElevation(ele)}`,
			});
		}
		return "pe traseu";
	}

	const headerAgeMinutes = $derived.by(() => {
		if (lastFetchedAtMs === null) return 0;
		return Math.max(0, Math.floor((nowMs - lastFetchedAtMs) / 60_000));
	});

	const memberCountLabel = $derived.by(() => {
		const count = snapshot?.members.length ?? 0;
		if (count === 0) return $_("family.no_members");
		return count === 1 ? "1 om" : `${count} oameni`;
	});

	const resolvedMassif = $derived.by(() => {
		for (const member of snapshot?.members ?? []) {
			const massif = massifFor(member.lat, member.lon);
			if (massif?.name) return massif.name;
		}
		return "";
	});

	const headerSubtitle = $derived.by(() => {
		const trailTitle = snapshot?.trailName?.trim() ?? "";
		const includeMassif =
			Boolean(resolvedMassif) &&
			!trailTitle.toLowerCase().includes(resolvedMassif.toLowerCase());
		return includeMassif
			? `${resolvedMassif} · ${memberCountLabel}`
			: memberCountLabel;
	});

	onMount(() => {
		if (mapContainer) {
			map = new M.Map({
				container: mapContainer,
				center: [25.45, 45.44],
				zoom: 11,
				attributionControl: false,
			});
			map.setStyle(baseMapStyles["hiiko"] ?? "/styles/hiiko.json", {
				transformStyle: absolutizeStyleTransform,
			});
			map.addControl(new M.AttributionControl({ compact: true }), "bottom-left");
			map.addControl(new M.NavigationControl({ showCompass: false }), "top-right");
			map.on("load", () => map?.resize());
			if (typeof ResizeObserver !== "undefined") {
				mapResizeObserver = new ResizeObserver(() => map?.resize());
				mapResizeObserver.observe(mapContainer);
			}
		}

		poller = createVisibilityAwarePoller({
			intervalMs: WATCH_POLL_INTERVAL_MS,
			onTick: pollOnce,
			getVisibilityState: () => document.visibilityState,
			addVisibilityListener: (cb) => {
				document.addEventListener("visibilitychange", cb);
				return () => document.removeEventListener("visibilitychange", cb);
			},
		});
		poller.start();
	});

	onDestroy(() => {
		poller?.stop();
		activeController?.abort();
		mapResizeObserver?.disconnect();
		clearMarkers();
		map?.remove();
		map = null;
	});
</script>

<svelte:head>
	<meta name="robots" content="noindex" />
	<title>{snapshot?.trailName ? `${snapshot.trailName} · ${$_("family.page_title")}` : $_("family.page_title")}</title>
</svelte:head>

<div class="min-h-dvh flex flex-col bg-menu-background dark:bg-background text-ink dark:text-content">
	<!-- Minimal Header (W08PaginaFamilie canvas) -->
	<header class="border-b border-border/50 dark:border-input-border bg-menu-background/95 dark:bg-background/95">
		<div class="max-w-5xl mx-auto px-4 sm:px-6 h-14 sm:h-16 flex items-center justify-between gap-4">
			<a
				href="/"
				aria-label={$_("site-nav-home-aria", { default: "hiiko — Acasă" })}
				class="text-ink dark:text-content hover:opacity-85 transition-opacity"
			>
				<svg viewBox="0 0 162 56" fill="none" class="h-8 w-auto" role="img" aria-label="hiiko">
					<g stroke="currentColor" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round">
						<path d="M16 10V44" />
						<path d="M16 31.5C16 25 21 23.2 26.5 23.2C32 23.2 37 25 37 31.5V39.5C37 43.2 39.4 44 42.5 44C46.8 44 50.8 41.6 54 38.5" />
						<path d="M54 23.5V39.5C54 43.2 56.4 44 59.5 44C63.8 44 67.8 41.6 71 38.5" />
						<path d="M71 23.5V39.5C71 43.2 73.8 44 77.5 44C82.5 44 87.4 41.6 91 38.5" />
						<path d="M91 10V44" />
						<path d="M111.5 23.5L91 36.5" />
						<path d="M98.5 31.8L110.2 42.2C112.6 44.2 115.6 44.2 119.2 43.2C122.2 42.3 124.6 40.8 126.62 38.88" />
						<circle cx="135.5" cy="33.75" r="10.25" />
					</g>
					<circle cx="54" cy="14" r="2.5" fill="#1F5A4E" />
					<circle cx="71" cy="14" r="2.5" fill="#1F5A4E" />
				</svg>
			</a>

			{#if !notFound && snapshot}
				<span class="text-xs sm:text-sm text-text-muted dark:text-content/70 font-medium tabular-nums">
					{headerAgeMinutes === 0
						? "actualizat chiar acum"
						: `actualizat acum ${headerAgeMinutes} min`}
				</span>
			{/if}
		</div>
	</header>

	{#if notFound}
		<main class="flex-1 flex items-center justify-center p-6">
			<div
				class="max-w-md w-full rounded-[24px] border border-border dark:border-input-border bg-menu-background dark:bg-menu-background p-8 text-center shadow-sm space-y-4"
				data-testid="watch-not-found"
			>
				<div class="mx-auto flex h-14 w-14 items-center justify-center rounded-full bg-mint dark:bg-secondary-hover text-forest dark:text-primary">
					<svg class="w-6 h-6" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
						<path d="m9 17 6-6" />
						<path d="M15 7h2a5 5 0 0 1 0 10h-2" />
						<path d="M9 17H7A5 5 0 0 1 7 7h2" />
						<line x1="2" x2="22" y1="2" y2="22" />
					</svg>
				</div>
				<h1 class="text-xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
					{$_("family.not_found_title")}
				</h1>
				<p class="text-sm text-text-muted dark:text-content/75 leading-relaxed">
					{$_("family.not_found_body")}
				</p>
				<div class="pt-2">
					<a
						href="/map"
						class="h-12 px-6 rounded-full bg-forest hover:bg-forest-hover text-white font-bold text-sm inline-flex items-center justify-center transition-colors"
					>
						{$_("site-error-back-map", { default: "Înapoi la hartă" })}
					</a>
				</div>
			</div>
		</main>
	{:else}
		<main class="flex-1 w-full max-w-5xl mx-auto px-4 sm:px-6 py-4 sm:py-8 space-y-4 sm:space-y-5">
			<div class="flex flex-wrap items-start justify-between gap-3">
				<div>
					<h1 class="text-[26px] leading-tight sm:text-3xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
						{snapshot?.trailName || $_("family.live_location")}
					</h1>
					<p class="text-sm sm:text-base text-text-muted dark:text-content/75 mt-1">
						{headerSubtitle}
					</p>
				</div>

				{#if errorKind}
					<div class="flex items-center gap-2 rounded-full bg-danger-bg px-3.5 py-1.5 text-xs font-semibold text-danger-text">
						<span>
							{errorKind === "rate_limited"
								? $_("family.rate_limited")
								: $_("family.error_loading")}
						</span>
						<button
							type="button"
							onclick={pollOnce}
							class="underline font-bold cursor-pointer"
						>
							{$_("family.retry")}
						</button>
					</div>
				{/if}
			</div>

			<div class="grid grid-cols-1 lg:grid-cols-[1fr_360px] gap-4 sm:gap-6 items-start">
				<div class="relative h-[220px] sm:h-[360px] lg:h-[480px] rounded-[24px] overflow-hidden border border-border dark:border-input-border bg-sage dark:bg-menu-background">
					<div bind:this={mapContainer} class="h-full w-full" data-testid="watch-map"></div>
					{#if loading}
						<div class="pointer-events-none absolute inset-0 flex items-center justify-center bg-background/60 backdrop-blur-[1px]">
							<div class="rounded-full bg-menu-background border border-border px-4 py-2 text-sm font-semibold text-ink dark:text-content shadow-sm">
								{$_("family.loading")}
							</div>
						</div>
					{/if}
				</div>

				<div class="space-y-4 sm:space-y-5">
					<!-- Member list card -->
					<section class="rounded-[24px] border border-border dark:border-input-border bg-menu-background overflow-hidden">
						{#if !snapshot || snapshot.members.length === 0}
							<p class="p-5 text-sm text-text-muted dark:text-content/75">
								{$_("family.no_members")}
							</p>
						{:else}
							<ul class="divide-y divide-border dark:divide-input-border" data-testid="watch-member-list">
								{#each snapshot.members as member, idx (`${member.displayName}-${idx}`)}
									{@const age = formatWatchUpdatedAge(member.updatedAt, nowMs)}
									<li>
										<button
											type="button"
											onclick={() => focusMember(member)}
											class="w-full text-left px-4 py-3 hover:bg-sage/70 dark:hover:bg-secondary-hover/60 transition-colors cursor-pointer flex items-center justify-between gap-3"
										>
											<div class="flex items-center gap-3 min-w-0">
												<span
													class="w-10 h-10 rounded-full shrink-0 flex items-center justify-center text-sm font-extrabold text-white"
													style={`background-color: ${markerColorFor(member, idx)}`}
													aria-hidden="true"
												>
													{memberInitial(member.displayName)}
												</span>
												<div class="min-w-0">
													<p class="font-bold text-[15px] leading-snug text-ink dark:text-content truncate">
														{member.displayName}
													</p>
													<p class={`text-[13px] truncate ${member.offTrail ? "text-danger-text dark:text-record font-semibold" : "text-text-muted dark:text-content/70"}`}>
														{memberStatusLabel(member)}
													</p>
												</div>
											</div>
											<span class={`text-xs shrink-0 tabular-nums ${age.isStale ? "text-danger-text dark:text-record font-semibold" : "text-text-muted dark:text-content/65"}`}>
												{age.minutes === 0
													? "acum"
													: `acum ${age.minutes} min`}
											</span>
										</button>
									</li>
								{/each}
							</ul>
						{/if}
					</section>

					<!-- ETA & Privacy line -->
					<div class="space-y-1 px-1">
						{#if snapshot?.etaAt && formatExpiryTime(snapshot.etaAt)}
							<p class="text-base font-extrabold text-ink dark:text-content tabular-nums" data-testid="watch-eta-banner">
								{$_("family.eta_approx", {
									values: { time: formatExpiryTime(snapshot.etaAt) },
									default: `Estimare sosire: în jur de ${formatExpiryTime(snapshot.etaAt)}`,
								})}
							</p>
						{:else if snapshot?.statusBanner}
							<p class="text-base font-extrabold text-ink dark:text-content" data-testid="watch-eta-banner">
								{snapshot.statusBanner}
							</p>
						{/if}

						{#if snapshot?.expiresAt && formatExpiryTime(snapshot.expiresAt)}
							<p class="text-sm text-text-muted dark:text-content/75 tabular-nums">
								{$_("family.expires_privacy", {
									values: { time: formatExpiryTime(snapshot.expiresAt) },
									default: `Linkul expiră la ${formatExpiryTime(snapshot.expiresAt)}. Nu păstrăm istoricul.`,
								})}
							</p>
						{/if}
					</div>

					<!-- Emergency 112 Block -->
					<section class="rounded-[24px] bg-sage dark:bg-menu-background border border-transparent dark:border-input-border p-4 sm:p-5 space-y-3 text-center">
						<p class="text-sm font-bold text-ink dark:text-content">
							{$_("family.emergency_prompt", {
								default: "Dacă nu răspund și e o urgență, sună la 112.",
							})}
						</p>
						<a
							href="tel:112"
							class="h-14 w-full rounded-full bg-forest hover:bg-forest-hover text-white font-bold text-base inline-flex items-center justify-center gap-2 transition-colors"
						>
							<svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
								<path d="M22 16.92v3a2 2 0 0 1-2.18 2 19.79 19.79 0 0 1-8.63-3.07 19.5 19.5 0 0 1-6-6 19.79 19.79 0 0 1-3.07-8.67A2 2 0 0 1 4.11 2h3a2 2 0 0 1 2 1.72 12.84 12.84 0 0 0 .7 2.81 2 2 0 0 1-.45 2.11L8.09 9.91a16 16 0 0 0 6 6l1.27-1.27a2 2 0 0 1 2.11-.45 12.84 12.84 0 0 0 2.81.7A2 2 0 0 1 22 16.92z" />
							</svg>
							<span>{$_("family.call_112", { default: "Sună 112" })}</span>
						</a>
					</section>
				</div>
			</div>
		</main>
	{/if}
</div>
