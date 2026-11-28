<script lang="ts">
    import { replaceState } from "$app/navigation";
    import { page } from "$app/state";
    import GroupSheet from "#lib/components/navigation/group_sheet.svelte";
    import { rankBestTrails } from "#lib/components/trail/map_card_util.ts";
    import MapDesktopPanel from "#lib/components/trail/map_desktop_panel.svelte";
    import TrailSearchBar from "#lib/components/trail/trail_search_bar.svelte";
    import TrailResultControls from "#lib/components/trail/trail_result_controls.svelte";
    import TrailMapResults, { type MapCamera } from "#lib/components/trail/trail_map_results.svelte";
    import { normalizeGroupCode } from "#lib/live/live_client.ts";
    import type { Trail, TrailFilter } from "#lib/models/trail.ts";
    import {
        activeGroupBusy,
        activeGroupSession,
        createSharedGroup,
        groupSheetInitialCode,
        groupSheetOpen,
        groupSheetTrailId,
        groupSheetTrailName,
        joinSharedGroup,
        leaveSharedGroup,
        openSharedGroupSheet,
        restoreSharedGroupSession,
    } from "#lib/stores/group_store.ts";
    import { loadSearchLayout } from "#lib/stores/search_layout_store.ts";
    import { trails_search_filter, trails_search_map_data } from "#lib/stores/trail_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { sanitizeTrailFilter } from "#lib/util/trail_filter_util.ts";
    import { isTrailSearchBounds, trailSearchBoundsFromUrl, type TrailSearchBounds } from "#lib/util/trail_search_util.ts";
    import type { Snapshot } from "@sveltejs/kit";
    import type { FeatureCollection } from "geojson";
    import { onMount, tick, untrack } from "svelte";
    import { _ } from "svelte-i18n";
    import { MediaQuery } from "svelte/reactivity";

    const PAGE_SIZE = 48;
    const DEFAULT_ROMANIA_BOUNDS: TrailSearchBounds = {
        northEast: { lat: 48.3, lng: 29.8 },
        southWest: { lat: 43.6, lng: 20.2 },
    };

    type MapSnapshot = { filter: TrailFilter; viewport?: TrailSearchBounds; zoom?: number; camera?: MapCamera; expanded?: boolean };
    let filter: TrailFilter = $state(untrack(() => page.state.mapSearchFilter
        ? { ...sanitizeTrailFilter(page.state.mapSearchFilter, page.data.filter), ...(page.state.mapSearchFilter.shared === undefined ? { shared: undefined } : {}) }
        : { ...page.data.filter, sort: "like_count", sortOrder: "-" }));
    let viewport = $state<TrailSearchBounds | undefined>(trailSearchBoundsFromUrl(page.url.searchParams));
    let zoom = 6.5;
    let restoredCamera = $state<MapCamera>();
    let renderedViewport: TrailSearchBounds | undefined;
    const initialCenter = untrack(() => {
        const params = page.url.searchParams;
        if (!params.get("lat")?.trim() || !params.get("lon")?.trim()) return;
        const lat = Number(params.get("lat"));
        const lon = Number(params.get("lon"));
        if (Number.isFinite(lat) && Math.abs(lat) <= 90 && Number.isFinite(lon) && Math.abs(lon) <= 180) return { lat, lon };
    });
    let mapResults: TrailMapResults | undefined = $state();
    let searchBar: TrailSearchBar | undefined = $state();
    let activeFilterCount = $state(0);
    let showMap = $state(true);
    let expanded = $state(false);
    let fullscreenOwned = $state(false);
    let fullscreen = false;
    let fullscreenDisplay: MediaQueryList | undefined;
    const mobile = new MediaQuery("(width < 768px)", false);
    const expandedLayout = $derived(expanded && (!mobile.current || showMap));
    let resultDisplay = $state<"cards" | "list" | "table">("cards");
    let trails: Trail[] = $state([]);
    let mapTrails: Trail[] = $state([]);
    let clusters = $state<FeatureCollection>();
    let selectedTrail = $state<Trail | null>(null);
    let totalCount = $state(0);
    let areaDirty = $state(false);
    let pagination = $state({ page: 1, totalPages: 1 });
    let loading = $state(true);
    let refreshing = $state(false);
    let loadingMore = $state(false);
    let mapLoading = $state(false);
    let resultError = $state(false);
    let markerError = $state(false);
    let moreError = $state(false);
    let scheduled = $state<ReturnType<typeof setTimeout>>();
    let searchController: AbortController | undefined;
    let mapController: AbortController | undefined;
    let loadedSearchKey = "";
    let pendingSearchKey = "";
    let loadedMapKey = "";
    let pendingMapKey = "";
    let mounted = false;
    let routerReady = false;
    let appliedPlace = untrack(() => placeKey(filter));
    let displayedTrails = $derived(
        filter.sort === "like_count" && filter.sortOrder === "-"
            ? rankBestTrails(trails)
            : trails,
    );
    let hasMore = $derived(pagination.page < pagination.totalPages);
    const sortKeys = ["name", "distance", "duration", "difficulty", "elevation_gain", "elevation_loss", "like_count", "created", "date"] as const;
    let sortOptions = $derived([
        ...(filter.q.trim() ? [{ text: $_("trail-results-relevance"), value: "relevance" }] : []),
        ...sortKeys.map(key => ({ value: key, text: $_(({ elevation_gain: "elevation-gain", elevation_loss: "elevation-loss", like_count: "likes", created: "creation-date" } as Record<string, string>)[key] ?? key) })),
    ]);

    function initialMountViewport(): { bounds: TrailSearchBounds; zoom: number } {
        if (viewport) return { bounds: viewport, zoom: 11 };
        if (initialCenter) {
            return {
                bounds: {
                    northEast: { lat: Math.min(90, initialCenter.lat + 0.25), lng: Math.min(180, initialCenter.lon + 0.35) },
                    southWest: { lat: Math.max(-90, initialCenter.lat - 0.25), lng: Math.max(-180, initialCenter.lon - 0.35) },
                },
                zoom: 12,
            };
        }
        const bb = page.data.boundingBox;
        const hasTrails = bb?.has_trails ?? Boolean(bb && (bb.min_lon !== 0 || bb.max_lon !== 0 || bb.min_lat !== 0 || bb.max_lat !== 0));
        if (page.data.settings?.mapFocus === "trails" && hasTrails && bb) {
            return {
                bounds: {
                    northEast: { lat: bb.max_lat, lng: bb.max_lon },
                    southWest: { lat: bb.min_lat, lng: bb.min_lon },
                },
                zoom: 8,
            };
        }
        return { bounds: DEFAULT_ROMANIA_BOUNDS, zoom: 6.5 };
    }

    export const snapshot: Snapshot<MapSnapshot | TrailFilter> = {
        capture: () => $state.snapshot({ filter, viewport, zoom, camera: mapResults?.captureView(), expanded: expanded && !fullscreenOwned }),
        restore: value => {
            const savedFilter = "filter" in value ? value.filter : value;
            filter = { ...sanitizeTrailFilter(savedFilter, page.data.filter), ...(savedFilter.shared === undefined ? { shared: undefined } : {}) };
            searchBar?.restoreFilter(filter);
            if ("filter" in value) {
                if (isTrailSearchBounds(value.viewport)) viewport = value.viewport;
                if (value.zoom !== undefined && Number.isFinite(value.zoom)) zoom = value.zoom;
                restoredCamera = value.camera;
                expanded = value.expanded === true;
                fullscreenOwned = false;
                fullscreen = false;
                updateFullscreenLayout();
            }
            renderedViewport = undefined;
            appliedPlace = placeKey(filter);
            if (mounted) {
                cancelScheduled();
                void tick().then(() => {
                    const positioned = restoredCamera ? mapResults?.focusCamera(restoredCamera)
                        : viewport ? mapResults?.focusBounds(viewport) : false;
                    if (positioned) refresh();
                });
            }
        },
    };
    onMount(() => {
        mounted = true;
        fullscreenDisplay = window.matchMedia("(display-mode: fullscreen)");
        fullscreenDisplay.addEventListener("change", updateFullscreenLayout);
        window.addEventListener("resize", updateFullscreenLayout);
        updateFullscreenLayout();
        loadSearchLayout();
        const urlGroupCode = normalizeGroupCode(page.url.searchParams.get("group"));
        if (urlGroupCode) {
            openSharedGroupSheet({ joinCode: urlGroupCode });
        } else {
            void restoreSharedGroupSession();
        }
        window.addEventListener("keydown", handleEscape, true);
        try {
            const stored = localStorage.getItem("mapResultsDisplay");
            if (stored === "cards" || stored === "list" || stored === "table") resultDisplay = stored;
        } catch { /* Keep the default view when storage is unavailable. */ }

        // Request clusters & initial trails at mount instead of waiting for map.on('load').
        const eager = initialMountViewport();
        if (!viewport) viewport = eager.bounds;
        renderedViewport = eager.bounds;
        zoom = eager.zoom;
        void searchResults();
        void refreshMapData();

        const frame = requestAnimationFrame(() => { routerReady = true; syncUrl(); });
        return () => {
            mounted = false;
            fullscreenDisplay?.removeEventListener("change", updateFullscreenLayout);
            window.removeEventListener("resize", updateFullscreenLayout);
            window.removeEventListener("keydown", handleEscape, true);
            cancelAnimationFrame(frame);
            cancelScheduled();
            abortRequests();
        };
    });

    function updateFullscreenLayout() {
        const value = fullscreenDisplay?.matches ?? false;
        if (value === fullscreen) return;
        fullscreen = value;
        if (value) {
            if (!expanded) { expanded = true; fullscreenOwned = true; }
        } else {
            if (fullscreenOwned) expanded = false;
            fullscreenOwned = false;
        }
    }

    function handleEscape(event: KeyboardEvent) {
        if (fullscreenOwned || !expandedLayout || event.key !== "Escape" || event.defaultPrevented || event.isComposing) return;
        if (document.querySelector("dialog:modal")) return;
        const focused = document.activeElement;
        if (focused?.closest('input, textarea, select, [contenteditable]:not([contenteditable="false"])')) return;
        if (document.querySelector('.map-page .search-form.expanded, .map-search-toolbar [aria-expanded="true"], .map-page .dropdown .menu')) return;
        setTimeout(() => { if (!event.defaultPrevented) expanded = false; }, 0);
    }

    function placeKey(value: TrailFilter) {
        return Number.isFinite(value.near.lat) && Number.isFinite(value.near.lon)
            ? `${value.near.lat},${value.near.lon},${value.near.radius}` : "";
    }
    function setAreaParams(params: URLSearchParams, area: TrailSearchBounds) {
        params.set("tl_lat", String(area.northEast.lat));
        params.set("tl_lon", String(area.northEast.lng));
        params.set("br_lat", String(area.southWest.lat));
        params.set("br_lon", String(area.southWest.lng));
    }
    function syncUrl(clearLinkFilters = false) {
        if (!routerReady || !viewport) return;
        const url = new URL(window.location.href);
        for (const key of ["lat", "lon", "view", "page", ...(clearLinkFilters ? ["author", "category", "subcategory"] : [])]) url.searchParams.delete(key);
        const linkedBounds = trailSearchBoundsFromUrl(url.searchParams);
        if (!linkedBounds || searchKey(filter, linkedBounds) !== searchKey()) setAreaParams(url.searchParams, viewport);
        if (url.search !== window.location.search) replaceState(url, $state.snapshot(page.state));
    }
    function searchKey(value = filter, area = viewport) {
        const rounded = area && [area.northEast.lat, area.northEast.lng, area.southWest.lat, area.southWest.lng]
            .map(coordinate => Math.round(coordinate * 1e7) / 1e7);
        return JSON.stringify([value, rounded]);
    }
    function mapKey() {
        return JSON.stringify([searchKey(filter, renderedViewport ?? viewport), Math.round(zoom * 1e6) / 1e6]);
    }
    function cancelScheduled() {
        if (scheduled !== undefined) clearTimeout(scheduled);
        scheduled = undefined;
    }
    function abortRequests() {
        searchController?.abort();
        searchController = undefined;
        mapController?.abort();
        mapController = undefined;
        pendingSearchKey = "";
        pendingMapKey = "";
        refreshing = false;
        loadingMore = false;
        mapLoading = false;
    }
    function onViewport(next: TrailSearchBounds, nextZoom: number, userInitiated = false) {
        if (document.querySelector("dialog:modal") || document.body.style.position === "fixed") {
            onMapRender(nextZoom, next);
            return;
        }
        const previous = searchKey();
        viewport = renderedViewport = next;
        zoom = nextZoom;
        if (userInitiated) areaDirty = true;
        if (previous !== searchKey()) {
            searchController?.abort();
            searchController = undefined;
            pendingSearchKey = "";
            loadingMore = false;
            if (loadedSearchKey === searchKey()) refreshing = false;
            loading = !loadedSearchKey;
        }
        if (pendingMapKey && pendingMapKey !== mapKey()) {
            mapController?.abort();
            mapController = undefined;
            pendingMapKey = "";
            mapLoading = false;
        }
        cancelScheduled();
        scheduled = setTimeout(() => { syncUrl(); refresh(); }, 200);
    }
    function onMapRender(nextZoom: number, bounds: TrailSearchBounds) {
        zoom = nextZoom;
        renderedViewport = bounds;
        if (pendingMapKey && pendingMapKey !== mapKey()) {
            mapController?.abort();
            mapController = undefined;
            pendingMapKey = "";
            mapLoading = false;
        }
        cancelScheduled();
        scheduled = setTimeout(() => { scheduled = undefined; void refreshMapData(); }, 200);
    }
    function searchThisArea() {
        areaDirty = false;
        loadedSearchKey = "";
        loadedMapKey = "";
        syncUrl();
        refresh();
    }
    function refresh() {
        cancelScheduled();
        if (!viewport) return;
        if (loadedSearchKey !== searchKey() && pendingSearchKey !== searchKey()) void searchResults();
        void refreshMapData();
    }
    async function searchResults(reset = true) {
        if (!viewport) return;
        searchController?.abort();
        const controller = new AbortController();
        searchController = controller;
        const key = searchKey();
        pendingSearchKey = key;
        const currentFilter = JSON.parse(JSON.stringify(filter)) as TrailFilter;
        const area = viewport;
        const nextPage = reset ? 1 : pagination.page + 1;
        refreshing = reset;
        loadingMore = !reset;
        loading = !loadedSearchKey;
        resultError = false;
        moreError = false;
        try {
            const result = await trails_search_filter(currentFilter, nextPage, PAGE_SIZE,
                (url, options) => fetch(url, { ...options, signal: controller.signal }), area);
            if (controller !== searchController || key !== searchKey()) return;
            if (reset) trails = result.items;
            else {
                const ids = new Set(trails.map(trail => trail.id));
                trails = [...trails, ...result.items.filter(trail => !ids.has(trail.id))];
            }
            totalCount = result.totalHits ?? result.items.length;
            pagination = { page: result.page, totalPages: result.totalPages };
            loadedSearchKey = key;
        } catch {
            if (controller === searchController) {
                if (reset) resultError = true;
                else moreError = true;
            }
        } finally {
            if (controller === searchController) {
                pendingSearchKey = "";
                loading = false;
                refreshing = false;
                loadingMore = false;
            }
        }
    }
    async function refreshMapData() {
        if (!viewport) return;
        const key = mapKey();
        if (key === loadedMapKey || key === pendingMapKey) return;
        mapController?.abort();
        const controller = new AbortController();
        mapController = controller;
        pendingMapKey = key;
        mapLoading = true;
        markerError = false;
        const area = renderedViewport ?? viewport;
        const currentFilter = JSON.parse(JSON.stringify(filter)) as TrailFilter;
        try {
            const data = await trails_search_map_data(
                { lat: area.northEast.lat, lng: area.northEast.lng },
                { lat: area.southWest.lat, lng: area.southWest.lng }, currentFilter, zoom,
                (url, options) => fetch(url, { ...options, signal: controller.signal }));
            if (controller !== mapController || key !== mapKey()) return;
            mapTrails = data.mapTrails;
            clusters = data.clusters;
            loadedMapKey = key;
        } catch {
            if (controller === mapController) markerError = true;
        } finally {
            if (controller === mapController) { pendingMapKey = ""; mapLoading = false; }
        }
    }
    function applySearch(next: TrailFilter, resetBounds = false) {
        filter = next;
        areaDirty = false;
        const place = placeKey(next);
        const focus = Boolean(place && (place !== appliedPlace || resetBounds));
        appliedPlace = place;
        cancelScheduled();
        abortRequests();
        syncUrl(true);
        if (focus) mapResults?.focusPlace(next.near);
        else refresh();
    }
    function handleTrailsUpdated(updatedTrails: Trail[] = []) {
        if (updatedTrails.length) {
            const updates = new Map(updatedTrails.filter(trail => trail.id).map(trail => [trail.id, trail]));
            const mergeUpdated = (trail: Trail) => {
                const updated = updates.get(trail.id);
                return updated ? { ...trail, ...updated, author: trail.author, expand: { ...trail.expand, ...updated.expand } } : trail;
            };
            trails = trails.map(mergeUpdated);
            mapTrails = mapTrails.map(mergeUpdated);
            return;
        }
        cancelScheduled();
        abortRequests();
        loadedSearchKey = "";
        loadedMapKey = "";
        refresh();
    }
    function loadMore() {
        if (loading || refreshing || loadingMore || scheduled !== undefined || !hasMore) return;
        void searchResults(false);
    }
    function sortTable(sort: string) {
        const sortOrder = sort === filter.sort && filter.sortOrder === "+" ? "-" : "+";
        applySearch({ ...filter, sort: sort as TrailFilter["sort"], sortOrder });
    }
</script>

<svelte:head><title>{$_("map")} | hiiko</title></svelte:head>

<main class="map-page lg:flex" class:show-map={showMap} class:expanded={expandedLayout}>
    {#snippet loadMoreControls()}
        {#if hasMore}
            <div class="load-more">
                {#if moreError}<p role="alert">{$_("trail-search-error")}</p>{/if}
                <button type="button" disabled={loadingMore || refreshing || scheduled !== undefined} onclick={loadMore}>
                    {$_(loadingMore ? "trail-results-loading-more" : moreError ? "trail-search-retry" : "trail-results-load-more")}
                </button>
            </div>
        {/if}
    {/snippet}

    <MapDesktopPanel
        trails={displayedTrails}
        {loading}
        {selectedTrail}
        bind:filter
        defaults={page.data.filter}
        categories={page.data.categories}
        subcategories={page.data.subcategories}
        filterSections={page.data.settings?.behavior?.searchFilterSections}
        bind:activeFilterCount
        {totalCount}
        onapply={applySearch}
        onplaceselect={location => mapResults?.focusLocation(location)}
        onSelectTrail={(t) => mapResults?.selectTrail(t)}
        onHoverTrail={(t) => mapResults?.hoverTrail(t)}
        moreResults={loadMoreControls}
    />

    <div class="map-search-header lg:hidden">
        <div class="map-search-pill">
            <TrailSearchBar
                bind:this={searchBar}
                mobilePill={true}
                bind:activeFilterCount
                categories={page.data.categories}
                subcategories={page.data.subcategories}
                bind:filter
                defaults={page.data.filter}
                onapply={applySearch}
                onplaceselect={location => mapResults?.focusLocation(location)}
                trailSuggestions
                layout="overlay"
                filterSections={page.data.settings?.behavior?.searchFilterSections}
            />
        </div>
        <div class="map-chip-row">
            <button
                type="button"
                class="filter-stadium-chip"
                onclick={() => searchBar?.toggleFilterPanel()}
                aria-label={$_("filter")}
            >
                <i class="fa fa-filter text-xs opacity-75" aria-hidden="true"></i>
                <span>{$_("filter")}</span>
                {#if activeFilterCount > 0}
                    <span class="filter-badge">{activeFilterCount}</span>
                {/if}
            </button>
            <TrailResultControls
                mobileChip={true}
                showResultOptions={true}
                sort={filter.sort === "relevance" && !filter.q.trim() ? "created" : filter.sort}
                order={filter.sortOrder}
                {sortOptions}
                onsort={(sort, sortOrder) => applySearch({ ...filter, sort: sort as TrailFilter["sort"], sortOrder })}
            />
            <button
                type="button"
                data-testid="map-top-group-btn"
                class="filter-stadium-chip"
                onclick={() => openSharedGroupSheet()}
                aria-label="Grup Live"
            >
                {#if $activeGroupSession}
                    <span class="w-2 h-2 rounded-full bg-forest shrink-0" aria-hidden="true"></span>
                {/if}
                <i class="fa-solid fa-user-group text-xs opacity-80" aria-hidden="true"></i>
                <span>{$activeGroupSession ? $activeGroupSession.code : "Grup"}</span>
            </button>
        </div>
        {#if resultError || markerError}
            <p class="map-error" role="alert">{$_("trail-search-error")} <button type="button" onclick={refresh}>{$_("trail-search-retry")}</button></p>
        {/if}
    </div>

    <div class="map-content lg:flex-1 lg:min-w-0">
        <div class="map-results-container" aria-busy={loading || refreshing}>
            <TrailMapResults bind:this={mapResults} bind:showMap bind:selectedTrail
                trails={displayedTrails} {mapTrails} {clusters} {loading} {mapLoading} {areaDirty} onsearcharea={searchThisArea}
                expanded={expandedLayout} onenlarge={() => (expanded = !expanded)}
                initialBounds={viewport} initialCamera={restoredCamera} {initialCenter} boundingBox={page.data.boundingBox}
                settings={page.data.settings} display={resultDisplay} near={filter.near} onviewport={onViewport}
                ongroup={(t) => openSharedGroupSheet({ trailId: t.id, trailName: t.name })}
                onupdate={handleTrailsUpdated} {filter} tableHeader={sortOptions.filter(option => option.value !== "elevation_loss" && option.value !== "relevance")} onsort={sortTable}
                moreResults={loadMoreControls}
            />
        </div>
    </div>
</main>

<GroupSheet
    bind:open={$groupSheetOpen}
    groupSession={$activeGroupSession}
    busy={$activeGroupBusy}
    initialDisplayName={$currentUser?.preferred_username || $currentUser?.username || ""}
    initialTrailName={$groupSheetTrailName}
    initialJoinCode={$groupSheetInitialCode}
    onCreateGroup={(name) => void createSharedGroup(name, $groupSheetTrailId)}
    onJoinGroup={(code, name) => void joinSharedGroup(code, name, $groupSheetTrailId)}
    onLeaveGroup={() => void leaveSharedGroup()}
/>

<style>
    .map-page {
        position: fixed;
        top: 76px;
        left: 0;
        right: 0;
        bottom: 0;
        width: 100vw;
        height: calc(100dvh - 76px);
        overflow: hidden;
    }
    @media (display-mode: fullscreen) {
        .map-page {
            inset: 0;
            height: 100dvh;
        }
    }
    .map-content,
    .map-results-container {
        width: 100%;
        height: 100%;
    }
    .map-search-header {
        position: fixed;
        top: calc(76px + 12px + env(safe-area-inset-top, 0px));
        left: 16px;
        right: 16px;
        max-width: 520px;
        margin-inline: auto;
        z-index: 38;
        pointer-events: none;
    }
    .map-search-pill {
        pointer-events: auto;
    }
    .map-chip-row {
        display: inline-flex;
        align-items: center;
        gap: 0.5rem;
        margin-top: 0.5rem;
        pointer-events: auto;
    }
    .filter-stadium-chip {
        display: inline-flex;
        align-items: center;
        gap: 0.45rem;
        min-height: 2.25rem;
        padding: 0.4rem 0.95rem;
        border-radius: 9999px;
        background: rgba(var(--menu-background));
        border: 1px solid rgba(var(--input-border), 0.45);
        box-shadow: 0 3px 10px rgb(0 0 0 / 0.14);
        color: rgba(var(--content));
        font-size: 0.85rem;
        font-weight: 500;
        cursor: pointer;
    }
    .filter-stadium-chip:hover {
        background: rgba(var(--secondary-hover));
    }
    .filter-badge {
        display: inline-flex;
        align-items: center;
        justify-content: center;
        min-width: 1.2rem;
        height: 1.2rem;
        padding-inline: 0.3rem;
        border-radius: 9999px;
        background: rgba(var(--primary));
        color: rgba(var(--content-inverse));
        font-size: 0.7rem;
        font-weight: 700;
    }
    .map-error {
        pointer-events: auto;
        background: rgba(var(--menu-background));
        border-radius: 0.75rem;
        margin-top: 0.5rem;
        padding: 0.5rem 0.75rem;
        box-shadow: 0 4px 12px rgb(0 0 0 / 0.15);
    }
    .load-more { display: grid; justify-content: center; padding: .5rem 0; }
    .load-more button { border: 1px solid rgba(var(--input-border)); border-radius: 9999px; cursor: pointer; padding: .55rem 1.3rem; font-size: .85rem; font-weight: 600; }
    .load-more button:disabled { cursor: wait; opacity: .6; }
</style>
