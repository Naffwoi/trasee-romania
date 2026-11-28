<script lang="ts">
    import { page } from "$app/state";
    import type { Snippet } from "svelte";
    import type { Category } from "#lib/models/category.ts";
    import type { Subcategory } from "#lib/models/subcategory.ts";
    import type { Trail, TrailFilter } from "#lib/models/trail.ts";
    import type { TrailLike } from "#lib/models/trail_like.ts";
    import type { TrailSearchFilterSections } from "#lib/models/trail_search_settings.ts";
    import type { LocationSearchResult } from "#lib/stores/search_store.ts";
    import { theme } from "#lib/stores/theme_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { formatGroupedInt } from "#lib/util/format_util.ts";
    import { _ } from "svelte-i18n";
    import SkeletonCard from "../base/skeleton_card.svelte";
    import EmptyStateSearch from "../empty_states/empty_state_search.svelte";
    import TrailSearchBar from "./trail_search_bar.svelte";
    import {
        formatTrailMetricsRow,
        rankBestTrails,
        toggleTrailSave,
        trailDetailHref,
        trailDifficultyBadge,
        trailSubtitleLine,
        trailThumbnailInfo,
    } from "./map_card_util";

    interface Props {
        trails: Trail[];
        loading: boolean;
        selectedTrail: Trail | null;
        filter: TrailFilter;
        defaults: TrailFilter;
        categories: Category[];
        subcategories: Subcategory[];
        filterSections?: TrailSearchFilterSections;
        activeFilterCount?: number;
        totalCount?: number;
        onapply: (next: TrailFilter, resetBounds?: boolean) => void;
        onplaceselect?: (location: LocationSearchResult) => void | Promise<void>;
        onSelectTrail: (trail: Trail) => void;
        onHoverTrail: (trail?: Trail) => void;
        moreResults?: Snippet;
    }

    let {
        trails,
        loading,
        selectedTrail,
        filter = $bindable(),
        defaults,
        categories,
        subcategories,
        filterSections,
        activeFilterCount = $bindable(0),
        totalCount = 0,
        onapply,
        onplaceselect,
        onSelectTrail,
        onHoverTrail,
        moreResults,
    }: Props = $props();

    let searchBar = $state<TrailSearchBar>();
    let sortOpen = $state(false);
    let savedOverride = $state<Record<string, TrailLike | undefined>>({});
    let nearMeLoading = $state(false);

    const displayedTrails = $derived(
        filter.sort === "like_count" && filter.sortOrder === "-"
            ? rankBestTrails(trails)
            : trails,
    );

    const logoSrc = $derived(
        $theme === "dark" ? "/svgs/logo_mark_dark.svg" : "/svgs/logo_mark_light.svg",
    );

    const nearMeActive = $derived(
        Number.isFinite(filter.near.lat) && Number.isFinite(filter.near.lon),
    );
    const trainActive = $derived(Boolean(filter.trainAccessible));
    const easyActive = $derived(
        filter.difficulty.length === 1 && filter.difficulty[0] === 0,
    );
    const shortLimit = $derived(Math.min(defaults.distanceLimit || 12000, 12000));
    const under4hActive = $derived(
        filter.distanceMin === 0 &&
            filter.distanceMax > 0 &&
            filter.distanceMax <= shortLimit &&
            shortLimit < filter.distanceLimit,
    );

    const placeContext = $derived(filter.near.name?.trim() || filter.q.trim());
    const countLabel = $derived.by(() => {
        const count = formatGroupedInt(totalCount || trails.length);
        if (placeContext) {
            return $_("map-trails-count-in", { values: { count, place: placeContext } });
        }
        return $_("map-trails-count", { values: { count } });
    });

    const sortChoices: { id: string; sort: TrailFilter["sort"]; order: "+" | "-"; label: () => string }[] = [
        { id: "best", sort: "like_count", order: "-", label: () => $_("map-sort-best", { default: "Cele mai bune" }) },
        { id: "created", sort: "created", order: "-", label: () => $_("trail-results-created-desc") },
        { id: "distance", sort: "distance", order: "+", label: () => $_("trail-results-distance-asc") },
        { id: "difficulty", sort: "difficulty", order: "+", label: () => $_("trail-results-difficulty-asc") },
        { id: "gain", sort: "elevation_gain", order: "-", label: () => $_("trail-results-gain-desc") },
    ];

    const currentSortLabel = $derived.by(() => {
        if (filter.sort === "like_count" && filter.sortOrder === "-") {
            return $_("map-sort-best", { default: "Cele mai bune" });
        }
        const matched = sortChoices.find((c) => c.sort === filter.sort && c.order === filter.sortOrder);
        return matched ? matched.label() : $_("map-sort-best", { default: "Cele mai bune" });
    });

    function toggleNearMe() {
        if (nearMeActive) {
            onapply({ ...filter, near: { radius: defaults.near.radius } });
            return;
        }
        if (typeof navigator === "undefined" || !navigator.geolocation || nearMeLoading) return;
        nearMeLoading = true;
        navigator.geolocation.getCurrentPosition(
            (pos) => {
                nearMeLoading = false;
                onapply({
                    ...filter,
                    near: { lat: pos.coords.latitude, lon: pos.coords.longitude, radius: 25_000 },
                });
            },
            () => { nearMeLoading = false; },
            { enableHighAccuracy: false, timeout: 8000, maximumAge: 60_000 },
        );
    }

    function toggleTrain() {
        onapply({ ...filter, trainAccessible: !filter.trainAccessible });
    }

    function toggleEasy() {
        onapply({
            ...filter,
            difficulty: easyActive ? [...defaults.difficulty] : [0],
        });
    }

    function toggleUnder4h() {
        onapply({
            ...filter,
            distanceMin: 0,
            distanceMax: under4hActive ? filter.distanceLimit : shortLimit,
        });
    }

    async function handleSave(e: MouseEvent, trail: Trail) {
        e.preventDefault();
        e.stopPropagation();
        if (!trail.id) return;
        const currentLike =
            trail.id in savedOverride
                ? savedOverride[trail.id]
                : trail.expand?.trail_like_via_trail?.find((l) => l.actor === $currentUser?.actor);
        const res = await toggleTrailSave({
            trail,
            userActor: $currentUser?.actor,
            currentPathWithSearch: page.url.pathname + page.url.search,
            existingLike: currentLike,
            t: (k) => $_(k),
        });
        if (res !== null) savedOverride[trail.id] = res;
    }

    function isSaved(trail: Trail): boolean {
        const like =
            trail.id && trail.id in savedOverride
                ? savedOverride[trail.id]
                : trail.expand?.trail_like_via_trail?.find((l) => l.actor === $currentUser?.actor);
        return Boolean(like);
    }
</script>

<aside
    class="hidden lg:flex flex-col w-[420px] shrink-0 h-full bg-menu-background border-r border-input-border/70 z-20 overflow-hidden"
    aria-label={$_("trail", { values: { n: 2 } })}
    data-testid="map-desktop-panel"
>
    <div class="px-5 pt-4 pb-3.5 border-b border-input-border/70 space-y-3 shrink-0 bg-menu-background">
        <div class="desktop-search-shell relative">
            <TrailSearchBar
                bind:this={searchBar}
                mobilePill={true}
                bind:activeFilterCount
                {categories}
                {subcategories}
                bind:filter
                {defaults}
                {onapply}
                {onplaceselect}
                trailSuggestions
                layout="overlay"
                placeholder={$_("map-search-placeholder", { default: "Caută un munte, o cabană sau un traseu" })}
                {filterSections}
            />
            <button
                type="button"
                onclick={() => searchBar?.toggleFilterPanel()}
                aria-label={$_("filter")}
                title={$_("filter")}
                class="absolute right-2 top-1/2 -translate-y-1/2 w-8 h-8 rounded-full hover:bg-secondary-hover flex items-center justify-center text-content/65 cursor-pointer z-10"
            >
                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <line x1="4" x2="20" y1="6" y2="6" />
                    <line x1="8" x2="16" y1="12" y2="12" />
                    <line x1="11" x2="13" y1="18" y2="18" />
                </svg>
                {#if activeFilterCount > 0}
                    <span class="absolute -top-0.5 -right-0.5 min-w-[16px] h-4 px-1 rounded-full bg-forest text-white text-[10px] font-bold flex items-center justify-center">
                        {activeFilterCount}
                    </span>
                {/if}
            </button>
        </div>

        <div class="flex items-center gap-2 overflow-x-auto no-scrollbar pb-0.5" role="group" aria-label={$_("filter")}>
            <button
                type="button"
                onclick={toggleNearMe}
                aria-pressed={nearMeActive}
                class={`h-8 px-3.5 rounded-full text-[13px] font-semibold whitespace-nowrap border transition-colors cursor-pointer ${
                    nearMeActive
                        ? "bg-forest text-white border-forest"
                        : "bg-menu-background text-content border-input-border hover:bg-secondary-hover"
                }`}
            >
                {$_("map-filter-near-me", { default: "Lângă mine" })}
            </button>
            <button
                type="button"
                data-testid="map-chip-train"
                onclick={toggleTrain}
                aria-pressed={trainActive}
                class={`h-8 px-3.5 rounded-full text-[13px] font-semibold whitespace-nowrap border transition-colors cursor-pointer ${
                    trainActive
                        ? "bg-forest text-white border-forest"
                        : "bg-menu-background text-content border-input-border hover:bg-secondary-hover"
                }`}
            >
                {$_("map-filter-by-train", { default: "Cu trenul" })}
            </button>
            <button
                type="button"
                data-testid="map-chip-easy"
                onclick={toggleEasy}
                aria-pressed={easyActive}
                class={`h-8 px-3.5 rounded-full text-[13px] font-semibold whitespace-nowrap border transition-colors cursor-pointer ${
                    easyActive
                        ? "bg-forest text-white border-forest"
                        : "bg-menu-background text-content border-input-border hover:bg-secondary-hover"
                }`}
            >
                {$_("map-filter-easy", { default: "Ușor" })}
            </button>
            <button
                type="button"
                data-testid="map-chip-under4h"
                onclick={toggleUnder4h}
                aria-pressed={under4hActive}
                class={`h-8 px-3.5 rounded-full text-[13px] font-semibold whitespace-nowrap border transition-colors cursor-pointer ${
                    under4hActive
                        ? "bg-forest text-white border-forest"
                        : "bg-menu-background text-content border-input-border hover:bg-secondary-hover"
                }`}
            >
                {$_("map-filter-under-4h", { default: "Sub 4 ore" })}
            </button>
        </div>
    </div>

    <div class="px-5 py-3 flex items-center justify-between gap-2 shrink-0">
        <h1 class="text-[17px] font-extrabold text-content tabular-nums truncate">
            {loading && !trails.length ? $_("trail", { values: { n: 2 } }) : countLabel}
        </h1>
        <div class="relative shrink-0">
            <button
                type="button"
                onclick={() => (sortOpen = !sortOpen)}
                aria-expanded={sortOpen}
                class="inline-flex items-center gap-1.5 text-[13px] font-semibold text-content/75 hover:text-content cursor-pointer py-1"
            >
                <span>{currentSortLabel}</span>
                <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <path d="m6 9 6 6 6-6" />
                </svg>
            </button>
            {#if sortOpen}
                <div class="absolute right-0 top-full mt-1 w-48 rounded-2xl bg-menu-background border border-input-border shadow-lg p-1.5 z-30">
                    {#each sortChoices as choice (choice.id)}
                        {@const active = filter.sort === choice.sort && filter.sortOrder === choice.order}
                        <button
                            type="button"
                            onclick={() => {
                                sortOpen = false;
                                onapply({ ...filter, sort: choice.sort, sortOrder: choice.order });
                            }}
                            class={`w-full text-left px-3 py-2 rounded-xl text-[13px] flex items-center justify-between cursor-pointer ${
                                active ? "bg-secondary-hover text-primary font-bold" : "text-content hover:bg-background"
                            }`}
                        >
                            <span>{choice.label()}</span>
                        </button>
                    {/each}
                </div>
            {/if}
        </div>
    </div>

    <div class="flex-1 min-h-0 overflow-y-auto px-3 pb-5 space-y-1.5">
        {#if loading}
            <div class="px-2 space-y-3">
                {#each { length: 5 } as _}
                    <SkeletonCard />
                {/each}
            </div>
        {:else if !displayedTrails.length}
            <div class="px-2 pt-6">
                <EmptyStateSearch />
            </div>
        {:else}
            {#each displayedTrails as trail (trail.id)}
                {@const thumb = trailThumbnailInfo(trail)}
                {@const badge = trailDifficultyBadge(trail.difficulty, (k) => $_(k))}
                {@const subtitle = trailSubtitleLine(trail, (k, opts) => $_(k, opts))}
                {@const metrics = formatTrailMetricsRow(trail)}
                {@const selected = selectedTrail?.id === trail.id}
                {@const saved = isSaved(trail)}
                <div
                    role="button"
                    tabindex="0"
                    data-testid="map-desktop-trail-card"
                    onclick={() => onSelectTrail(trail)}
                    onkeydown={(e) => {
                        if (e.key === "Enter" || e.key === " ") {
                            e.preventDefault();
                            onSelectTrail(trail);
                        }
                    }}
                    onmouseenter={() => onHoverTrail(trail)}
                    onmouseleave={() => onHoverTrail(undefined)}
                    class={`group flex items-start gap-3.5 p-2.5 rounded-2xl transition-colors cursor-pointer text-left ${
                        selected ? "bg-secondary-hover" : "hover:bg-background"
                    }`}
                >
                    <a
                        href={trailDetailHref(trail)}
                        onclick={(e) => e.stopPropagation()}
                        aria-label={trail.name}
                        class="relative w-[112px] h-[88px] rounded-xl overflow-hidden shrink-0 bg-background"
                    >
                        {#if !thumb.url}
                            <div class="w-full h-full flex items-center justify-center bg-secondary-hover">
                                <img class="w-10 h-10" src={logoSrc} alt="" />
                            </div>
                        {:else if thumb.isVideo}
                            <!-- svelte-ignore a11y_media_has_caption -->
                            <video class="w-full h-full object-cover" autoplay muted loop src={thumb.url}></video>
                        {:else}
                            <img loading="lazy" class="w-full h-full object-cover" src={thumb.url} alt="" />
                        {/if}
                        {#if badge}
                            <span class={`absolute top-1.5 left-1.5 px-2 py-0.5 rounded-full text-[11px] font-bold ${badge.classes}`}>
                                {badge.label}
                            </span>
                        {/if}
                    </a>

                    <div class="flex-1 min-w-0 py-0.5">
                        <div class="flex items-start gap-1.5">
                            <a
                                href={trailDetailHref(trail)}
                                onclick={(e) => e.stopPropagation()}
                                class="flex-1 min-w-0 font-bold text-[15px] leading-snug text-content line-clamp-2 hover:underline"
                            >
                                {trail.name}
                            </a>
                            <button
                                type="button"
                                onclick={(e) => handleSave(e, trail)}
                                aria-label={$_("map-save-trail", { default: "Salvează traseul" })}
                                aria-pressed={saved}
                                class={`w-8 h-8 -mr-1 -mt-0.5 rounded-full flex items-center justify-center shrink-0 transition-colors cursor-pointer ${
                                    saved ? "text-primary bg-secondary-hover" : "text-content/65 hover:bg-secondary-hover"
                                }`}
                            >
                                <svg class="w-4 h-4" viewBox="0 0 24 24" fill={saved ? "currentColor" : "none"} stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                                    <path d="m19 21-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z" />
                                </svg>
                            </button>
                        </div>
                        {#if subtitle}
                            <p class="mt-0.5 text-[12.5px] text-content/65 truncate">{subtitle}</p>
                        {/if}
                        <p class="mt-1.5 text-[12.5px] font-semibold text-content tabular-nums">{metrics}</p>
                    </div>
                </div>
            {/each}
            {#if moreResults}
                <div class="pt-2">{@render moreResults()}</div>
            {/if}
        {/if}
    </div>
</aside>

<style>
    .desktop-search-shell :global(.search-form) {
        background: rgba(var(--background));
        color: rgba(var(--content));
        box-shadow: none;
    }
    .desktop-search-shell :global(.search-heading) {
        border-color: rgba(var(--input-border));
        min-height: 2.75rem;
        padding-right: 2.85rem;
    }
    .no-scrollbar::-webkit-scrollbar { display: none; }
    .no-scrollbar { -ms-overflow-style: none; scrollbar-width: none; }
</style>
