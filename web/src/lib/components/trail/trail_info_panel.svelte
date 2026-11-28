<script lang="ts">
    import Tabs from "#lib/components/base/tabs.svelte";
    import ActiveHikersBadge from "#lib/components/trail/active_hikers_badge.svelte";
    import type { Trail, TrailMapillaryStart } from "#lib/models/trail.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { summitLogs, summit_logs_index } from "#lib/stores/summit_log_store.ts";
    import { fetchGPX } from "#lib/util/file_util.ts";
    import {
        formatDistance,
        formatElevation,
        formatTimeHHMM,
        trailDisplayDuration,
    } from "#lib/util/format_util.ts";
    import {
        resolveTrailMassifName,
        resolveWeatherPointLabel,
    } from "#lib/util/massif_util.ts";
    import { resolveTrailHeaderPhotos } from "#lib/util/photo_credit_util.ts";
    import type * as M from "maplibre-gl";
    import "photoswipe/style.css";
    import { onDestroy, onMount, untrack, type Component } from "svelte";
    import { _, locale } from "svelte-i18n";
    import Button from "../base/button.svelte";
    import Editor from "../base/lazy_editor.svelte";
    import TrailDetailAbout from "./detail/trail_detail_about.svelte";
    import TrailDetailComments from "./detail/trail_detail_comments.svelte";
    import TrailDetailCrowd from "./detail/trail_detail_crowd.svelte";
    import TrailDetailHeader from "./detail/trail_detail_header.svelte";
    import TrailDetailPhotos from "./detail/trail_detail_photos.svelte";
    import TrailDetailSummitLogs from "./detail/trail_detail_summit_logs.svelte";
    import MapWithElevationMaplibre from "./map_with_elevation_maplibre.svelte";
    import TrailTimeline from "./trail_timeline.svelte";

    interface Props {
        initTrail: Trail;
        handle: string;
        mode?: "overview" | "map" | "list";
        markers?: M.Marker[];
        activeTab?: number;
        onback?: () => void;
        navigateHref?: string;
        activeHikers30m?: number;
        liveLoading?: boolean;
        onOpenGroup?: () => void;
        onStartNavigate?: () => void;
    }

    let {
        initTrail,
        handle,
        mode = "map",
        markers = [],
        activeTab = 0,
        onback,
        navigateHref,
        activeHikers30m = 0,
        liveLoading = false,
        onOpenGroup,
        onStartNavigate,
    }: Props = $props();

    let LoadedSalvamontCard = $state<Component<{ trail: Trail }> | null>(null);
    let LoadedEnvironmentCard = $state<Component<{
        trailId: string;
        maxElevationM?: number | null;
        locationLabel?: string | null;
        weatherHeading?: string | null;
    }> | null>(null);
    let LoadedStreetPreview = $state<Component<{
        lat?: number;
        lon?: number;
        trailId?: string;
        trailName?: string;
        locationLabel?: string;
        mapillaryStart?: TrailMapillaryStart | null;
    }> | null>(null);
    let LoadedGooglePlacePhotos = $state<Component<{ trailId: string; googlePlaceId?: string }> | null>(null);

    let trail = $state(untrack(() => initTrail));
    let summitLogsSection: TrailDetailSummitLogs | undefined = $state();
    let mapCardEl: HTMLElement | undefined = $state();
    let epcContainerEl: HTMLDivElement | undefined = $state();
    let summitLogCreateLoading: boolean = $state(false);

    let reviewSummary = $state<{ averageRating: number; ratedCount: number; totalCount: number }>({
        averageRating: 0,
        ratedCount: 0,
        totalCount: 0,
    });

    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));
    const massifLabel = $derived(resolveTrailMassifName(trail));
    const weatherHeading = $derived(
        resolveWeatherPointLabel(trail, massifLabel, isEn ? "en" : "ro"),
    );

    const resolvedNavigateHref = $derived(
        navigateHref ?? `/map/trail/${handle}/${trail.id ?? ""}/navigate`,
    );

    const trailTypeLabel = $derived(
        trail.is_loop
            ? (isEn ? "Loop" : "Circuit")
            : (isEn ? "Point-to-point" : "Dus"),
    );

    const canEditTrail = $derived(
        Boolean(
            $currentUser &&
                (trail.author === $currentUser.actor ||
                    trail.expand?.trail_share_via_trail?.some(
                        (share) =>
                            share.permission === "edit" &&
                            share.actor === $currentUser.actor,
                    )),
        ),
    );

    const isUnmarkedTrail = $derived(
        trail.expand?.category?.name?.trim().toLowerCase() === "nemarcat",
    );

    const hasExtraGalleryPhotos = $derived(
        resolveTrailHeaderPhotos(trail, [], "600x0").length > 5,
    );
    const showSummitLogsTab = $derived($summitLogs.length > 0 || Boolean($currentUser));
    const bottomTabs = $derived.by(() => {
        const items: Array<{ id: "summit" | "photos"; label: string }> = [];
        if (showSummitLogsTab) {
            items.push({ id: "summit", label: $_("summit-book") });
        }
        if (hasExtraGalleryPhotos) {
            items.push({ id: "photos", label: $_("photos") });
        }
        return items;
    });
    const tabs = $derived(bottomTabs.map((item) => item.label));
    const activeBottomTab = $derived(bottomTabs[activeTab]?.id ?? bottomTabs[0]?.id ?? null);

    let loadedSummitLogsKey = "";
    $effect(() => {
        const trailKey = `${handle}:${trail.iri || trail.id || ""}`;
        if (typeof window !== "undefined" && trail.id && trailKey !== loadedSummitLogsKey) {
            loadedSummitLogsKey = trailKey;
            summitLogs.set([]);
            void summit_logs_index(
                { trail: trail.iri ? trail.iri : trail.id, category: [] },
                handle,
            ).catch(() => {});
        }
    });

    $effect(() => {
        if (bottomTabs.length > 0 && (activeTab < 0 || activeTab >= bottomTabs.length)) {
            activeTab = 0;
        }
    });

    onMount(() => {
        void import("./trail_salvamont_card.svelte").then((m) => {
            LoadedSalvamontCard = m.default;
        });
        void import("./trail_environment_card.svelte").then((m) => {
            LoadedEnvironmentCard = m.default;
        });
        void import("./trailhead_street_preview.svelte").then((m) => {
            LoadedStreetPreview = m.default;
        });
        if (trail.google_place_id) {
            void import("./google_place_photos.svelte").then((m) => {
                LoadedGooglePlacePhotos = m.default;
            });
        }
        if (mode === "overview" && !trail.expand?.gpx_data && trail.gpx) {
            void fetchGPX(trail).then((gpxData) => {
                if (!gpxData) return;
                trail.expand = { ...(trail.expand ?? {}), gpx_data: gpxData };
            });
        }
    });

    onDestroy(() => {
        epcContainerEl?.replaceChildren();
    });

    function openMarkerPopup(i: number) {
        if ((markers[i] as M.Marker)?.getPopup()?.isOpen()) return;
        (markers[i] as M.Marker)?.togglePopup();
    }

    function closeMarkerPopup(i: number) {
        if (!(markers[i] as M.Marker)?.getPopup()?.isOpen()) return;
        (markers[i] as M.Marker)?.togglePopup();
    }

    function toggleMapFullscreen() {
        if (typeof document === "undefined" || !mapCardEl) return;
        if (document.fullscreenElement) {
            void document.exitFullscreen();
        } else {
            void mapCardEl.requestFullscreen?.().catch(() => {});
        }
    }
</script>

<!-- Keep lazy_editor referenced for bundle split guard while subcomponents own editors -->
{#if false}<Editor value="" />{/if}

<div
    class="trail-info-panel mx-auto w-full {mode === 'list' ? 'bg-menu-background h-full overflow-y-auto' : ''}"
>
    {#if mode === "overview"}
        <nav
            aria-label="Breadcrumb"
            data-testid="trail-breadcrumb"
            class="flex flex-wrap items-center gap-1.5 text-[13px] text-text-muted dark:text-content/65 mb-4"
        >
            <a href="/trails" class="hover:text-ink dark:hover:text-content transition-colors">
                {isEn ? "Trails" : "Trasee"}
            </a>
            {#if massifLabel}
                <span aria-hidden="true">/</span>
                <a
                    href={`/map?q=${encodeURIComponent(massifLabel)}`}
                    class="hover:text-ink dark:hover:text-content transition-colors"
                >
                    {massifLabel}
                </a>
            {/if}
            <span aria-hidden="true">/</span>
            <span class="font-semibold text-ink dark:text-content truncate max-w-[420px]">
                {trail.name}
            </span>
        </nav>
    {/if}

    <TrailDetailPhotos {trail} {mode} variant="header" {onback} />

    <TrailDetailHeader
        bind:trail
        {handle}
        {mode}
        {massifLabel}
        {canEditTrail}
        navigateHref={resolvedNavigateHref}
        {reviewSummary}
        {onOpenGroup}
        {onStartNavigate}
    />

    <!-- 4-cell Stats Box -->
    <section
        data-testid="trail-stats-box"
        class="mt-6 rounded-2xl border border-border dark:border-input-border bg-white dark:bg-menu-background grid grid-cols-2 md:grid-cols-4 divide-y md:divide-y-0 md:divide-x divide-border dark:divide-input-border {mode === 'list' ? 'mx-5' : ''}"
    >
        <div class="px-5 py-4">
            <div class="text-xs font-medium text-text-muted dark:text-content/65">
                {isEn ? "Length" : "Lungime"}
            </div>
            <div class="text-[22px] sm:text-2xl font-extrabold tracking-tight text-ink dark:text-content tabular-nums mt-0.5">
                {formatDistance(trail.distance)}
            </div>
        </div>
        <div class="px-5 py-4">
            <div class="text-xs font-medium text-text-muted dark:text-content/65">
                {isEn ? "Elevation gain" : "Urcare"}
            </div>
            <div class="text-[22px] sm:text-2xl font-extrabold tracking-tight text-ink dark:text-content tabular-nums mt-0.5">
                {formatElevation(trail.elevation_gain)}
            </div>
        </div>
        <div class="px-5 py-4">
            <div class="text-xs font-medium text-text-muted dark:text-content/65">
                {isEn ? "Est. time" : "Timp estimat"}
            </div>
            <div class="text-[22px] sm:text-2xl font-extrabold tracking-tight text-ink dark:text-content tabular-nums mt-0.5">
                {formatTimeHHMM(trailDisplayDuration(trail))}
            </div>
        </div>
        <div class="px-5 py-4">
            <div class="text-xs font-medium text-text-muted dark:text-content/65">
                {isEn ? "Type" : "Tip"}
            </div>
            <div class="text-[22px] sm:text-2xl font-extrabold tracking-tight text-ink dark:text-content mt-0.5">
                {trailTypeLabel}
            </div>
        </div>
    </section>

    <!-- Main Body -->
    <div
        class="mt-8 grid grid-cols-1 gap-10 items-start {mode === 'overview'
            ? 'lg:grid-cols-[minmax(0,1fr)_352px]'
            : 'px-5 pb-8'}"
    >
        <div class="space-y-10 min-w-0">
            <TrailDetailAbout bind:trail {canEditTrail} />

            {#if isUnmarkedTrail}
                <div
                    data-testid="trail-unmarked-notice"
                    role="note"
                    class="flex items-start gap-2.5 rounded-2xl border border-border dark:border-input-border bg-sage dark:bg-secondary-hover px-4 py-3 text-xs text-text-secondary dark:text-content/85"
                >
                    <svg class="w-4 h-4 text-forest dark:text-primary shrink-0 mt-0.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <circle cx="12" cy="12" r="10" />
                        <polygon points="16.24 7.76 14.12 14.12 7.76 16.24 9.88 9.88 16.24 7.76" />
                    </svg>
                    <span>{$_("unmarked-trail-notice")}</span>
                </div>
            {/if}

            <TrailDetailComments
                trailId={trail.id ?? ""}
                {handle}
                active={true}
                onSummaryChange={(s) => (reviewSummary = s)}
            />

            {#if LoadedEnvironmentCard}
                <LoadedEnvironmentCard
                    trailId={trail.id ?? ""}
                    maxElevationM={trail.max_ele ?? null}
                    locationLabel={massifLabel || null}
                    {weatherHeading}
                />
            {/if}

            <TrailDetailCrowd trailId={trail.id ?? ""} />

            {#if mode === "overview"}
                <section class="space-y-4">
                    <h2 class="text-2xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
                        {isEn ? "Route map & elevation" : "Harta și profilul de altitudine"}
                    </h2>
                    <div
                        bind:this={mapCardEl}
                        data-testid="trail-route-map-card"
                        class="rounded-[24px] overflow-hidden border border-border dark:border-input-border bg-white dark:bg-menu-background"
                    >
                        <div class="relative h-[320px] sm:h-[400px] w-full">
                            <MapWithElevationMaplibre
                                trails={[trail]}
                                activeTrail={0}
                                waypoints={trail.expand?.waypoints_via_trail}
                                showElevation={true}
                                elevationProfileContainer={"epc-container"}
                                showTerrain={true}
                                showStyleSwitcher={true}
                                showFullscreen={true}
                                scalePosition="bottom-left"
                                mapOptions={{ attributionControl: { compact: true } }}
                                onfullscreen={toggleMapFullscreen}
                                bind:markers
                            ></MapWithElevationMaplibre>
                        </div>
                        <div class="border-t border-border dark:border-input-border bg-sage/50 dark:bg-menu-background px-4 py-3">
                            <div
                                bind:this={epcContainerEl}
                                class="relative w-full h-[175px] overflow-hidden text-xs"
                                id="epc-container"
                            ></div>
                        </div>
                    </div>
                </section>
            {/if}

            {#if (trail.expand?.waypoints_via_trail?.length ?? 0) > 0}
                <section class="space-y-4">
                    <h2 class="text-2xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
                        {$_("route", { values: { n: 1 } })}
                    </h2>
                    <TrailTimeline
                        {trail}
                        onmouseenter={openMarkerPopup}
                        onmouseleave={closeMarkerPopup}
                    ></TrailTimeline>
                </section>
            {/if}

            {#if bottomTabs.length > 0}
                <section class="space-y-4">
                    <div class="flex justify-between items-center flex-wrap gap-3">
                        <Tabs {tabs} bind:activeTab></Tabs>
                        {#if $currentUser && activeBottomTab === "summit" && mode != "list"}
                            <Button
                                secondary
                                type="button"
                                loading={summitLogCreateLoading}
                                disabled={summitLogCreateLoading}
                                onclick={() => summitLogsSection?.openModal()}
                            >
                                {$_("add-entry")}
                            </Button>
                        {/if}
                    </div>
                    {#if showSummitLogsTab}
                        <TrailDetailSummitLogs
                            bind:this={summitLogsSection}
                            {trail}
                            {handle}
                            active={activeBottomTab === "summit"}
                            autoFetch={false}
                            bind:loading={summitLogCreateLoading}
                        />
                    {/if}
                    {#if activeBottomTab === "photos"}
                        <TrailDetailPhotos {trail} {mode} variant="gallery" />
                    {/if}
                </section>
            {/if}
        </div>

        <aside class="min-w-0 overflow-hidden space-y-4 {mode === 'overview' ? 'lg:sticky lg:top-[96px]' : ''}">
            {#if activeHikers30m > 0}
                <div class="flex items-center">
                    <ActiveHikersBadge count={activeHikers30m} loading={liveLoading} />
                </div>
            {/if}

            {#if LoadedSalvamontCard}
                <LoadedSalvamontCard {trail} />
            {/if}

            {#if LoadedStreetPreview}
                <LoadedStreetPreview
                    lat={trail.lat}
                    lon={trail.lon}
                    trailId={trail.id}
                    trailName={trail.name}
                    locationLabel={massifLabel}
                    mapillaryStart={trail.mapillary_start ?? null}
                />
            {/if}

            {#if LoadedGooglePlacePhotos && trail.google_place_id}
                <LoadedGooglePlacePhotos
                    trailId={trail.id ?? ""}
                    googlePlaceId={trail.google_place_id}
                />
            {/if}
        </aside>
    </div>
</div>

<style>
    .trail-info-panel :global(img) {
        object-fit: cover;
    }
    [data-testid="trail-route-map-card"] :global(.maplibregl-ctrl-top-right) {
        top: 10px;
        right: 10px;
        display: flex;
        flex-direction: column;
        align-items: flex-end;
        gap: 8px;
        z-index: 10;
    }
    [data-testid="trail-route-map-card"] :global(.hiiko-style-switcher),
    [data-testid="trail-route-map-card"] :global(.hiiko-3d-ctrl) {
        border: 0 !important;
        background: transparent !important;
        box-shadow: none !important;
        margin: 0 !important;
        overflow: visible !important;
    }
    [data-testid="trail-route-map-card"] :global(.hiiko-style-pill),
    [data-testid="trail-route-map-card"] :global(.hiiko-3d-pill) {
        display: inline-flex !important;
        align-items: center;
        justify-content: center;
        gap: 6px;
        width: auto !important;
        height: 36px !important;
        padding: 0 12px !important;
        border-radius: 9999px !important;
        background: rgba(var(--menu-background)) !important;
        color: rgba(var(--content)) !important;
        font-size: 12px;
        font-weight: 700;
        border: 1px solid var(--color-border) !important;
        box-shadow: 0 3px 10px rgb(20 36 32 / 0.14);
        cursor: pointer;
        white-space: nowrap;
    }
    [data-testid="trail-route-map-card"] :global(.hiiko-3d-pill[aria-pressed="true"]) {
        background: var(--color-forest) !important;
        color: #ffffff !important;
        border-color: var(--color-forest) !important;
    }
    [data-testid="trail-route-map-card"] :global(.maplibregl-ctrl-bottom-left) {
        bottom: 10px;
        left: 10px;
    }
    [data-testid="trail-route-map-card"] :global(.maplibregl-ctrl-scale) {
        background: rgba(255, 255, 255, 0.85);
        border: none;
        border-bottom: 2px solid var(--color-forest);
        border-radius: 3px;
        color: #142420;
        font-size: 11px;
        font-weight: 700;
        padding: 1px 6px;
        box-shadow: none;
    }
</style>
