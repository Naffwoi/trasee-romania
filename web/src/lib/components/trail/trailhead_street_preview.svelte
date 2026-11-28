<script lang="ts">
	import type { TrailMapillaryStart } from "#lib/models/trail.ts";
	import { safeCreditHref } from "#lib/util/safe_credit_href.ts";
	import { onMount } from "svelte";
	import { _, locale } from "svelte-i18n";

	export interface StreetPhoto {
		id: string;
		provider: string;
		thumbUrl: string;
		fullUrl: string;
		heading?: number;
		capturedAt: string;
		distanceM?: number;
		attribution: string;
		creator?: string;
		lat?: number;
		lon?: number;
	}

	export interface HikerStartPhoto {
		id: string;
		trail?: string;
		author?: string;
		author_name?: string;
		photo_url: string;
		thumb_url?: string;
		created?: string;
		status?: string;
	}

	interface StartPhotosApiPayload {
		photos?: HikerStartPhoto[];
		mapillary_start?: TrailMapillaryStart | null;
		mapillary_photo?: StreetPhoto | null;
	}

	interface TrailheadPhotoItem {
		key: string;
		kind: "hiker" | "street";
		id: string;
		provider: string;
		thumbUrl: string;
		fullUrl: string;
		creditLabel: string;
		attributionSummary: string;
		capturedAt: string;
		distanceM?: number;
		heading?: number;
		mapillaryImageId?: string;
		reportable: boolean;
	}

	interface Props {
		lat?: number;
		lon?: number;
		initialPhotos?: StreetPhoto[];
		trailId?: string;
		trailName?: string;
		locationLabel?: string;
		mapillaryStart?: TrailMapillaryStart | null;
		initialHikerPhotos?: HikerStartPhoto[];
	}

	let {
		lat,
		lon,
		initialPhotos = [],
		trailId,
		trailName = "",
		locationLabel = "",
		mapillaryStart = null,
		initialHikerPhotos = [],
	}: Props = $props();

	const SAFE_TRAIL_ID_RE = /^[a-zA-Z0-9_-]{1,64}$/;
	const SAFE_MAPILLARY_ID_RE = /^[A-Za-z0-9_-]+$/;
	const MAPILLARY_ATTRIBUTION = "© Mapillary contributors (CC BY-SA 4.0)";

	let fetchedHikerPhotos = $state<HikerStartPhoto[] | null>(null);
	let fetchedMapillaryStart = $state<TrailMapillaryStart | null>(null);
	let fetchedMapillaryPhoto = $state<StreetPhoto | null>(null);
	let fetchedStreetPhotos = $state<StreetPhoto[]>([]);

	let activeItem = $state<TrailheadPhotoItem | null>(null);
	let modalFullFailed = $state(false);
	let modalFullLoaded = $state(false);
	let reportingId = $state<string | null>(null);
	let reportedIds = $state<string[]>([]);
	let hiddenHikerIds = $state<string[]>([]);

	function openModalItem(item: TrailheadPhotoItem | null) {
		modalFullFailed = false;
		modalFullLoaded = false;
		activeItem = item;
	}

	function t(key: string, fallback: string, values?: Record<string, string | number>): string {
		if ($locale) {
			return $_(key, values ? { values } : undefined);
		}
		if (!values) return fallback;
		return fallback.replace(/\{(\w+)\}/g, (_, k: string) =>
			values[k] !== undefined ? String(values[k]) : `{${k}}`,
		);
	}

	function safeImageUrl(url: unknown): string {
		if (typeof url !== "string") return "";
		const trimmed = url.trim();
		if (!trimmed) return "";
		if (trimmed.startsWith("/") && !trimmed.startsWith("//")) {
			return trimmed;
		}
		return safeCreditHref(trimmed) ?? "";
	}

	function formatShortDate(raw: string | number | undefined): string {
		if (typeof raw === "number" && Number.isFinite(raw) && raw > 0) {
			return new Date(raw).toISOString().slice(0, 10);
		}
		if (typeof raw === "string") {
			const trimmed = raw.trim();
			if (trimmed.length >= 10 && /^\d{4}-\d{2}-\d{2}/.test(trimmed)) {
				return trimmed.slice(0, 10);
			}
			return trimmed;
		}
		return "";
	}

	function extractMapillaryImageId(
		photo?: Pick<StreetPhoto, "id" | "provider"> | null,
		fallbackStart?: TrailMapillaryStart | null,
	): string | undefined {
		if (photo && photo.provider?.toLowerCase() === "mapillary") {
			const cleaned = photo.id.trim().replace(/^mly-/i, "");
			if (SAFE_MAPILLARY_ID_RE.test(cleaned)) {
				return cleaned;
			}
		}
		const fallbackId = fallbackStart?.image_id?.trim() ?? "";
		if (fallbackId && SAFE_MAPILLARY_ID_RE.test(fallbackId)) {
			return fallbackId;
		}
		return undefined;
	}

	function mapillaryOpenUrl(imageId: string | undefined): string | undefined {
		if (!imageId || !SAFE_MAPILLARY_ID_RE.test(imageId)) return undefined;
		return `https://www.mapillary.com/app/?pKey=${encodeURIComponent(imageId)}`;
	}

	function formatPhotoCredit(p: StreetPhoto): string {
		const attr = p.attribution?.trim() ?? "";
		const creator = p.creator?.trim() ?? "";
		if (attr && creator) return `${attr} (${creator})`;
		if (attr) return attr;
		if (creator) return creator;
		return p.provider?.trim() ?? "";
	}

	function formatHikerCredit(hp: HikerStartPhoto): string {
		const author = hp.author_name?.trim() || ($locale === "en" ? "a hiker" : "un drumeț");
		const date = formatShortDate(hp.created);
		const raw = t("start-photo-hiker-credit", "Poză de la {author} · {date}", {
			author,
			date,
		});
		return date ? raw : raw.replace(/\s*·\s*$/, "").trim();
	}

	function formatMapillaryCredit(creatorRaw?: string, dateRaw?: string | number): string {
		const creator = creatorRaw?.trim() || "Mapillary";
		const date = formatShortDate(dateRaw);
		const raw = t("start-photo-mapillary-credit", "Poză de pe Mapillary · {creator} · {date}", {
			creator,
			date,
		});
		return date ? raw : raw.replace(/\s*·\s*$/, "").trim();
	}

	let effectiveHikerPhotos = $derived(
		(fetchedHikerPhotos ?? initialHikerPhotos).filter(
			(hp) => hp && typeof hp.id === "string" && !hiddenHikerIds.includes(hp.id),
		),
	);
	let effectiveMapillaryStart = $derived(fetchedMapillaryStart ?? mapillaryStart);
	let effectiveStreetPhotos = $derived.by(() => {
		const base = fetchedStreetPhotos.length > 0 ? fetchedStreetPhotos : initialPhotos;
		const out: StreetPhoto[] = [];
		const seen = new Set<string>();
		if (fetchedMapillaryPhoto && safeImageUrl(fetchedMapillaryPhoto.thumbUrl || fetchedMapillaryPhoto.fullUrl)) {
			seen.add(fetchedMapillaryPhoto.id);
			out.push(fetchedMapillaryPhoto);
		}
		for (const p of base) {
			if (!p || !p.id || seen.has(p.id)) continue;
			seen.add(p.id);
			out.push(p);
		}
		return out;
	});

	let items = $derived.by<TrailheadPhotoItem[]>(() => {
		const list: TrailheadPhotoItem[] = [];

		for (const hp of effectiveHikerPhotos) {
			const thumb = safeImageUrl(hp.thumb_url || hp.photo_url);
			const full = safeImageUrl(hp.photo_url || hp.thumb_url);
			if (!thumb && !full) continue;
			const credit = formatHikerCredit(hp);
			list.push({
				key: `hiker-${hp.id}`,
				kind: "hiker",
				id: hp.id,
				provider: "hiker",
				thumbUrl: thumb || full,
				fullUrl: full || thumb,
				creditLabel: credit,
				attributionSummary: credit,
				capturedAt: formatShortDate(hp.created),
				reportable: true,
			});
		}

		for (const p of effectiveStreetPhotos) {
			const thumb = safeImageUrl(p.thumbUrl || p.fullUrl);
			const full = safeImageUrl(p.fullUrl || p.thumbUrl);
			if (!thumb && !full) continue;
			const isMapillary = p.provider?.toLowerCase() === "mapillary";
			const mlyId = isMapillary ? extractMapillaryImageId(p, effectiveMapillaryStart) : undefined;
			list.push({
				key: `street-${p.id}`,
				kind: "street",
				id: p.id,
				provider: p.provider,
				thumbUrl: thumb || full,
				fullUrl: full || thumb,
				creditLabel: isMapillary
					? formatMapillaryCredit(p.creator, p.capturedAt)
					: formatPhotoCredit(p),
				attributionSummary: formatPhotoCredit(p),
				capturedAt: formatShortDate(p.capturedAt),
				distanceM: typeof p.distanceM === "number" && Number.isFinite(p.distanceM) ? p.distanceM : undefined,
				heading: typeof p.heading === "number" && Number.isFinite(p.heading) ? p.heading : undefined,
				mapillaryImageId: mlyId,
				reportable: false,
			});
		}

		return list;
	});

	let mapillaryStartOnlyItem = $derived.by<TrailheadPhotoItem | null>(() => {
		if (!effectiveMapillaryStart) return null;
		const mlyId = extractMapillaryImageId(null, effectiveMapillaryStart);
		if (!mlyId) return null;
		const alreadyInItems = items.some((it) => it.mapillaryImageId === mlyId);
		if (alreadyInItems) return null;
		const credit = formatMapillaryCredit(
			effectiveMapillaryStart.creator_username,
			effectiveMapillaryStart.captured_at,
		);
		return {
			key: `mapillary-meta-${mlyId}`,
			kind: "street",
			id: `mly-${mlyId}`,
			provider: "mapillary",
			thumbUrl: "",
			fullUrl: "",
			creditLabel: credit,
			attributionSummary: `${MAPILLARY_ATTRIBUTION}${effectiveMapillaryStart.creator_username ? ` (${effectiveMapillaryStart.creator_username})` : ""}`,
			capturedAt: formatShortDate(effectiveMapillaryStart.captured_at),
			mapillaryImageId: mlyId,
			reportable: false,
		};
	});

	let primaryModalItem = $derived(items[0] ?? mapillaryStartOnlyItem);
	let hasAnyContent = $derived(items.length > 0 || mapillaryStartOnlyItem !== null);

	let creditSummary = $derived.by(() => {
		const seen = new Set<string>();
		const parts: string[] = [];
		for (const item of items) {
			if (item.attributionSummary && !seen.has(item.attributionSummary)) {
				seen.add(item.attributionSummary);
				parts.push(item.attributionSummary);
			}
		}
		if (mapillaryStartOnlyItem?.attributionSummary && !seen.has(mapillaryStartOnlyItem.attributionSummary)) {
			parts.push(mapillaryStartOnlyItem.attributionSummary);
		}
		return parts.join(" · ");
	});

	let activeIndex = $derived(
		activeItem ? items.findIndex((it) => it.key === activeItem?.key) : -1,
	);

	function stepModal(delta: number) {
		if (items.length <= 1) return;
		const cur = activeIndex >= 0 ? activeIndex : 0;
		const next = (cur + delta + items.length) % items.length;
		openModalItem(items[next] ?? activeItem);
	}

	async function fetchStreetPreviewFallback() {
		if (lat === undefined || lon === undefined || !Number.isFinite(lat) || !Number.isFinite(lon)) {
			return;
		}
		const cleanTrailId = trailId?.trim() ?? "";
		const trailParam =
			cleanTrailId && SAFE_TRAIL_ID_RE.test(cleanTrailId)
				? `&trail_id=${encodeURIComponent(cleanTrailId)}`
				: "";
		try {
			const res = await fetch(
				`/api/v1/live/street-preview?lat=${lat.toFixed(6)}&lon=${lon.toFixed(6)}${trailParam}`,
			);
			if (!res.ok) return;
			const data = (await res.json()) as { photos?: StreetPhoto[] } | null;
			if (Array.isArray(data?.photos)) {
				fetchedStreetPhotos = data.photos;
			}
		} catch {
			// Best-effort preview; keep whatever we already have.
		}
	}

	async function reportHikerPhoto(photoId: string) {
		if (!photoId || reportingId === photoId || reportedIds.includes(photoId)) {
			return;
		}
		reportingId = photoId;
		try {
			const res = await fetch(
				`/api/v1/trail-start-photos/${encodeURIComponent(photoId)}/report`,
				{
					method: "POST",
					headers: { "Content-Type": "application/json" },
					body: JSON.stringify({ reason: "not_trailhead" }),
				},
			);
			if (res.ok) {
				reportedIds = [...reportedIds, photoId];
				const payload = (await res.json().catch(() => null)) as { hidden?: boolean } | null;
				if (payload?.hidden) {
					hiddenHikerIds = [...hiddenHikerIds, photoId];
					if (activeItem?.kind === "hiker" && activeItem.id === photoId) {
						activeItem = null;
					}
				}
			}
		} catch {
			// Ignore transient report failures.
		} finally {
			reportingId = null;
		}
	}

	onMount(() => {
		const cleanTrailId = trailId?.trim() ?? "";
		if (cleanTrailId) {
			void (async () => {
				let hasRenderablePhoto = false;
				try {
					const res = await fetch(`/api/v1/trails/${encodeURIComponent(cleanTrailId)}/start-photos`);
					if (res.ok) {
						const data = (await res.json()) as StartPhotosApiPayload | null;
						if (Array.isArray(data?.photos)) {
							fetchedHikerPhotos = data.photos;
							if (data.photos.some((p) => safeImageUrl(p.thumb_url || p.photo_url))) {
								hasRenderablePhoto = true;
							}
						}
						if (data?.mapillary_start && typeof data.mapillary_start === "object") {
							fetchedMapillaryStart = data.mapillary_start;
						}
						if (data?.mapillary_photo && typeof data.mapillary_photo === "object") {
							fetchedMapillaryPhoto = data.mapillary_photo;
							if (safeImageUrl(data.mapillary_photo.thumbUrl || data.mapillary_photo.fullUrl)) {
								hasRenderablePhoto = true;
							}
						}
					}
				} catch {
					// Fall through to street preview fallback.
				}
				if (!hasRenderablePhoto) {
					await fetchStreetPreviewFallback();
				}
			})();
			return;
		}

		void fetchStreetPreviewFallback();
	});
</script>

{#if hasAnyContent}
	<section
		data-testid="trailhead-street-preview"
		class="rounded-2xl bg-white dark:bg-menu-background border border-border dark:border-input-border p-4 space-y-3"
	>
		<div class="flex flex-wrap items-center justify-between gap-2">
			<div class="flex flex-wrap items-center gap-2.5">
				<span class="text-sm font-extrabold tracking-tight text-ink dark:text-content">
					{t("start-photo-section-title", "Locul de plecare")}
				</span>
				{#if primaryModalItem}
					<button
						type="button"
						data-testid="view-trailhead-btn"
						onclick={() => openModalItem(primaryModalItem)}
						class="inline-flex items-center gap-1.5 rounded-full bg-sage hover:bg-border border border-border dark:bg-secondary-hover dark:border-input-border px-3 py-1.5 text-xs font-semibold text-ink dark:text-content transition-colors cursor-pointer"
					>
						<svg class="w-3.5 h-3.5 text-forest dark:text-primary" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
							<path d="M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3z" />
							<circle cx="12" cy="13" r="3" />
						</svg>
						<span>{t("start-photo-view-btn", "Vezi locul de plecare")}</span>
					</button>
				{/if}
			</div>
			{#if creditSummary}
				<span data-testid="street-preview-attribution" class="text-[11px] text-text-muted dark:text-content/60">
					{creditSummary}
				</span>
			{/if}
		</div>

		{#if items.length > 0}
			<div class="flex gap-2.5 overflow-x-auto pb-1">
				{#each items as item (item.key)}
					{@const isReported = item.reportable && reportedIds.includes(item.id)}
					<div class="w-40 shrink-0 space-y-1">
						<button
							type="button"
							onclick={() => openModalItem(item)}
							class="group relative h-24 w-full overflow-hidden rounded-xl border border-border dark:border-input-border bg-sage dark:bg-secondary-hover text-left cursor-pointer"
						>
							<img
								src={item.thumbUrl}
								alt={item.creditLabel || "Trailhead preview"}
								loading="lazy"
								class="h-full w-full object-cover transition group-hover:scale-105"
							/>
							<span
								class="absolute bottom-1.5 left-1.5 rounded-full bg-ink/85 px-2 py-0.5 text-[10px] font-medium text-white tabular-nums"
							>
								{#if item.distanceM !== undefined}
									{Math.round(item.distanceM)} m · {item.capturedAt || item.provider}
								{:else}
									{item.capturedAt || item.provider}
								{/if}
							</span>
						</button>
						<div class="flex items-center justify-between gap-1 text-[11px] text-text-muted dark:text-content/65">
							<span class="truncate" title={item.creditLabel}>{item.creditLabel}</span>
							{#if item.reportable}
								<button
									type="button"
									data-testid="report-start-photo-btn"
									disabled={isReported || reportingId === item.id}
									onclick={() => void reportHikerPhoto(item.id)}
									class="shrink-0 underline hover:text-ink dark:hover:text-content disabled:no-underline disabled:opacity-60 cursor-pointer"
								>
									{isReported
										? t("start-photo-report-sent", "Raport trimis")
										: t("start-photo-report", "Raportează")}
								</button>
							{/if}
						</div>
					</div>
				{/each}
			</div>
		{:else if mapillaryStartOnlyItem}
			{@const mlyHref = mapillaryOpenUrl(mapillaryStartOnlyItem.mapillaryImageId)}
			<div class="flex flex-wrap items-center justify-between gap-2 rounded-xl border border-border dark:border-input-border bg-sage dark:bg-secondary-hover px-3.5 py-2.5 text-xs text-ink dark:text-content/85">
				<span>{mapillaryStartOnlyItem.creditLabel}</span>
				{#if mlyHref}
					<a
						data-testid="open-mapillary-link"
						href={mlyHref}
						target="_blank"
						rel="noopener noreferrer nofollow"
						class="font-semibold text-forest dark:text-primary underline hover:opacity-80"
					>
						{t("start-photo-open-mapillary", "Deschide pe Mapillary")}
					</a>
				{/if}
			</div>
		{/if}
	</section>
{/if}

{#if activeItem}
	{@const modalItem = activeItem}
	{@const modalMapillaryHref = mapillaryOpenUrl(modalItem.mapillaryImageId)}
	{@const modalReported = modalItem.reportable && reportedIds.includes(modalItem.id)}
	{@const isMapillaryModal = modalItem.provider?.toLowerCase() === "mapillary"}
	{@const subtitleParts = [locationLabel, trailName].filter(Boolean)}
	<div
		role="dialog"
		aria-modal="true"
		aria-label={t("start-photo-section-title", "Locul de plecare")}
		class="fixed inset-0 z-50 flex items-center justify-center bg-ink/60 backdrop-blur-[2px] p-4"
	>
		<button
			type="button"
			aria-label="Închide"
			class="fixed inset-0 w-full h-full cursor-default"
			onclick={() => (activeItem = null)}
		></button>
		<div
			class="relative z-10 w-full max-w-4xl overflow-hidden rounded-[24px] bg-white dark:bg-menu-background border border-border dark:border-input-border shadow-2xl"
		>
			<div class="flex items-start justify-between gap-4 px-6 py-4 border-b border-border dark:border-input-border">
				<div class="min-w-0">
					<h3 class="text-lg font-extrabold text-ink dark:text-content">
						{t("start-photo-section-title", "Locul de plecare")}
					</h3>
					{#if subtitleParts.length > 0 || modalItem.distanceM !== undefined}
						<p class="text-[13px] text-text-muted dark:text-content/70 truncate mt-0.5 tabular-nums">
							{subtitleParts.join(" · ")}{#if subtitleParts.length > 0 && modalItem.distanceM !== undefined}{" · "}{/if}{#if modalItem.distanceM !== undefined}la {Math.round(modalItem.distanceM)} m de start{#if modalItem.heading !== undefined} · azimut {Math.round(modalItem.heading)}°{/if}{/if}
						</p>
					{/if}
				</div>
				<button
					type="button"
					aria-label="Închide"
					onclick={() => (activeItem = null)}
					class="w-9 h-9 rounded-full bg-sage hover:bg-border dark:bg-secondary-hover flex items-center justify-center text-ink dark:text-content shrink-0 cursor-pointer transition-colors"
				>
					<svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
						<path d="M18 6 6 18M6 6l12 12" />
					</svg>
				</button>
			</div>

			<div class="relative bg-sage dark:bg-background flex items-center justify-center min-h-[280px] sm:min-h-[420px]">
				{#if items.length > 0 && activeIndex >= 0}
					<div class="absolute top-3.5 left-3.5 z-10 rounded-full bg-white/95 dark:bg-menu-background/95 px-3.5 py-1.5 text-xs font-bold text-ink dark:text-content shadow-sm tabular-nums">
						{activeIndex + 1} / {items.length}{#if modalItem.capturedAt}{" · "}{modalItem.capturedAt}{/if}
					</div>
				{/if}

				{#if modalItem.thumbUrl}
					<img
						src={modalItem.thumbUrl}
						alt=""
						aria-hidden="true"
						class="absolute inset-0 h-full w-full object-contain"
					/>
				{/if}
				{#if modalItem.fullUrl || modalItem.thumbUrl}
					<img
						src={modalFullFailed ? (modalItem.thumbUrl || modalItem.fullUrl) : (modalItem.fullUrl || modalItem.thumbUrl)}
						alt={modalItem.creditLabel || "Street level trailhead"}
						onload={() => {
							modalFullLoaded = true;
						}}
						onerror={() => {
							if (!modalFullFailed && modalItem.thumbUrl && modalItem.thumbUrl !== modalItem.fullUrl) {
								modalFullFailed = true;
							}
						}}
						class="relative z-[1] max-h-[65vh] w-full object-contain transition-opacity duration-150 {modalFullLoaded || !modalItem.thumbUrl ? 'opacity-100' : 'opacity-0'}"
					/>
				{/if}

				{#if items.length > 1}
					<div class="absolute bottom-4 inset-x-0 z-10 flex items-center justify-center gap-2.5 pointer-events-none">
						<button
							type="button"
							aria-label="Înapoi"
							onclick={() => stepModal(-1)}
							class="pointer-events-auto w-10 h-10 rounded-full bg-white/95 hover:bg-white dark:bg-menu-background/95 text-ink dark:text-content shadow-md flex items-center justify-center cursor-pointer transition-colors"
						>
							<svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
								<path d="M12 5v14M19 12l-7 7-7-7" />
							</svg>
						</button>
						<button
							type="button"
							onclick={() => stepModal(1)}
							class="pointer-events-auto inline-flex items-center gap-1.5 rounded-full bg-forest hover:bg-forest-hover text-white h-10 px-5 text-xs font-bold shadow-md cursor-pointer transition-colors"
						>
							<svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
								<path d="M12 19V5M5 12l7-7 7 7" />
							</svg>
							<span>Mergi înainte</span>
						</button>
					</div>
				{/if}
			</div>

			<div class="flex flex-wrap items-center justify-between gap-3 px-6 py-3 border-t border-border dark:border-input-border text-xs text-text-muted dark:text-content/75">
				<div class="flex flex-wrap items-center gap-x-2 gap-y-1">
					<span>{modalItem.creditLabel}</span>
					{#if isMapillaryModal && modalItem.attributionSummary && modalItem.attributionSummary !== modalItem.creditLabel}
						<span class="text-text-muted/80 dark:text-content/60">({modalItem.attributionSummary})</span>
					{/if}
					{#if modalMapillaryHref}
						<span>·</span>
						<a
							data-testid="modal-open-mapillary-link"
							href={modalMapillaryHref}
							target="_blank"
							rel="noopener noreferrer nofollow"
							class="font-semibold text-forest dark:text-primary underline hover:opacity-80"
						>
							{t("start-photo-open-mapillary", "Deschide pe Mapillary")}
						</a>
					{/if}
				</div>
				<div class="flex items-center gap-3">
					{#if isMapillaryModal}
						<span class="text-[11px] text-text-muted dark:text-content/60">
							Fețele și numerele de mașini sunt blurate de Mapillary.
						</span>
					{/if}
					{#if modalItem.reportable}
						<button
							type="button"
							data-testid="modal-report-start-photo-btn"
							disabled={modalReported || reportingId === modalItem.id}
							onclick={() => void reportHikerPhoto(modalItem.id)}
							class="rounded-full border border-border dark:border-input-border px-3 py-1 font-medium text-ink dark:text-content hover:bg-sage disabled:opacity-60 cursor-pointer"
						>
							{modalReported
								? t("start-photo-report-sent", "Raport trimis")
								: t("start-photo-report", "Raportează")}
						</button>
					{/if}
				</div>
			</div>
		</div>
	</div>
{/if}
