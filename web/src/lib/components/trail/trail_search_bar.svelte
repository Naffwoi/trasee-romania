<script lang="ts">
    import SearchFilterSummary, { type SearchFilterChip } from "../base/search_filter_summary.svelte";
    import type { ActorSearchResult } from "#lib/models/activitypub/actor.ts";
    import type { Category } from "#lib/models/category.ts";
    import type { Subcategory } from "#lib/models/subcategory.ts";
    import { searchActorById, type LocationSearchResult } from "#lib/stores/search_store.ts";
    import type { TrailFilter } from "#lib/models/trail.ts";
    import { normalizeTrailSearchFilterSections, trailSearchFilters, type TrailSearchFilterId, type TrailSearchFilterSections } from "#lib/models/trail_search_settings.ts";
    import { categoryPreferences } from "#lib/stores/category_preference_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { displaySubcategoryLabel, preferenceForCategory, sortedCategoriesByPreference } from "#lib/util/category_util.ts";
    import { deepEqual } from "#lib/util/deep_util.ts";
    import { fromDraft, toDraft, type TrailSearchDraft } from "#lib/util/trail_search_draft.ts";
    import { findViaFerrataSubcategory, isViaFerrataSelected, toggleViaFerrataSubcategory } from "#lib/util/via_ferrata_filter.ts";
    import {
        consumeTrailSearchShortcut,
        trailSearchAuthorHandle,
        type TrailSearchShortcut,
        type TrailSearchShortcutChoice,
    } from "#lib/util/trail_search_shortcuts.ts";
    import { onMount, tick, untrack } from "svelte";
    import { _, locale } from "svelte-i18n";
    import TrailSearchFiltersPanel from "./trail_search_filters_panel.svelte";
    import TrailSearchShortcuts from "./trail_search_shortcuts.svelte";
    import TrailSearchSuggestions from "./trail_search_suggestions.svelte";
    import {
        appliedSummaryIcon,
        buildSearchSummary,
        removeSummaryKeyFromDraft,
    } from "./trail_search_summary_util";

    interface Props {
        categories: Category[];
        subcategories: Subcategory[];
        filter: TrailFilter;
        defaults: TrailFilter;
        inlineControls?: boolean;
        layout?: "overlay" | "push" | "sidebar";
        filterPanelTarget?: HTMLDivElement;
        filterSections?: TrailSearchFilterSections;
        onplaceselect?: (location: LocationSearchResult) => void | Promise<void>;
        trailSuggestions?: boolean;
        onapply: (filter: TrailFilter, resetBounds?: boolean) => void;
        mobilePill?: boolean;
        placeholder?: string;
        activeFilterCount?: number;
    }

    let {
        categories,
        subcategories,
        filter = $bindable(),
        defaults,
        onapply,
        inlineControls = false,
        layout = "overlay",
        filterPanelTarget,
        filterSections,
        onplaceselect,
        trailSuggestions = false,
        mobilePill = false,
        placeholder = undefined,
        activeFilterCount = $bindable(0),
    }: Props = $props();

    const id = $props.id();
    let sections = $derived(normalizeTrailSearchFilterSections(filterSections));
    let availableEditors = $derived(trailSearchFilters.filter((editor) => !("requiresUser" in editor) || Boolean($currentUser)));
    let generalEditors = $derived(availableEditors.filter((editor) => sections[editor.id] === "general"));
    let advancedEditors = $derived(availableEditors.filter((editor) => sections[editor.id] === "advanced"));
    let draft = $state<TrailSearchDraft>(toDraft(filter));
    let expanded = $state(false);
    let moreExpanded = $state(false);
    let activeEditor = $state<TrailSearchFilterId | null>("activity");
    let activeAdvancedEditor = $state<TrailSearchFilterId | null>(null);
    let activeCategoryId = $state<string | null>(null);
    let panelMaxHeight = $state(0);
    let searchRoot: HTMLDivElement;
    let searchHeading: HTMLDivElement;
    let searchPanel = $state<HTMLDivElement>();
    let searchInput: HTMLInputElement;
    let filterButton = $state<HTMLButtonElement>();
    let shortcuts = $state<TrailSearchShortcuts>();
    let suggestions = $state<TrailSearchSuggestions>();
    let queryCaret = $state(0);
    let querySelectionEnd = $state(0);
    let authorLabels = $state<Record<string, string>>({});
    const authorLookups = new Map<string, AbortController>();
    let restoringFocus = false;
    let updateTimer: ReturnType<typeof setTimeout> | undefined;
    let composing = $state(false);
    let suggestionsDismissed = $state(false);
    let resetBounds = $state(false);
    let pinned = $derived(layout === "sidebar");

    const computeSummary = (value: TrailSearchDraft) =>
        buildSearchSummary({
            value,
            defaults,
            categories,
            subcategories,
            authorLabels,
            localeValue: $locale,
            t: (key) => $_(key),
        });

    let resetEnabled = $derived(Boolean((expanded ? draft : filter).q || computeSummary(expanded ? draft : filter).length));
    let categoryItems = $derived(
        sortedCategoriesByPreference(categories, $categoryPreferences, $locale).filter(
            (item) => preferenceForCategory($categoryPreferences, item.id)?.visible !== false || draft.category.includes(item.id),
        ),
    );
    let viaFerrataSub = $derived(findViaFerrataSubcategory(subcategories));
    let appliedChips = $derived<SearchFilterChip[]>(
        computeSummary(filter).map((chip) => ({
            ...chip,
            icon: appliedSummaryIcon(chip.key, categories, subcategories),
        })),
    );
    let advancedCount = $derived(
        computeSummary(draft).filter((chip) =>
            advancedEditors.some(
                (editor) =>
                    editor.id ===
                    (chip.key.startsWith("category:") || chip.key.startsWith("subcategory:") ? "activity" : chip.key),
            ),
        ).length,
    );

    $effect(() => {
        if (!$currentUser) return;
        const authors = [...new Set([filter.author, draft.author].filter((authorId): authorId is string => Boolean(authorId)))];
        const missing = untrack(() => authors.filter((authorId) => !(authorId in authorLabels)));
        for (const authorId of missing) {
            if (authorLookups.has(authorId)) continue;
            const controller = new AbortController();
            authorLookups.set(authorId, controller);
            void searchActorById(authorId, fetch, controller.signal)
                .then((author) => {
                    if (!controller.signal.aborted) authorLabels[authorId] = author ? trailSearchAuthorHandle(author) : "";
                })
                .catch(() => {})
                .finally(() => authorLookups.delete(authorId));
        }
    });

    function rememberAuthor(author: ActorSearchResult) {
        authorLabels[author.id] = trailSearchAuthorHandle(author);
    }

    $effect(() => {
        if (!generalEditors.some((editor) => editor.id === activeEditor)) activeEditor = generalEditors[0]?.id ?? null;
        if (!advancedEditors.some((editor) => editor.id === activeAdvancedEditor)) activeAdvancedEditor = advancedEditors[0]?.id ?? null;
    });

    $effect(() => {
        suggestionsDismissed = false;
        if (pinned) untrack(openSearch);
    });

    $effect(() => {
        if (!expanded || composing) return;
        const current = toDraft(draft);
        const clearBounds = resetBounds;
        if (untrack(() => deepEqual(current, toDraft(filter))) && !clearBounds) return;
        const timer = setTimeout(() => publishFilter(current, clearBounds), 350);
        updateTimer = timer;
        return () => clearTimeout(timer);
    });

    onMount(() => {
        const viewport = window.visualViewport;
        const headingSize = new ResizeObserver(updatePanelHeight);
        headingSize.observe(searchHeading);
        headingSize.observe(searchRoot);
        viewport?.addEventListener("resize", updatePanelHeight);
        viewport?.addEventListener("scroll", updatePanelHeight);
        return () => {
            for (const controller of authorLookups.values()) controller.abort();
            headingSize.disconnect();
            viewport?.removeEventListener("resize", updatePanelHeight);
            viewport?.removeEventListener("scroll", updatePanelHeight);
        };
    });

    function openSearch() {
        if (expanded) return;
        draft = toDraft(filter);
        queryCaret = querySelectionEnd = draft.q.length;
        resetBounds = false;
        activeCategoryId = filter.category[0] ?? null;
        expanded = true;
        updatePanelHeight();
    }

    export function restoreFilter(next: TrailFilter) {
        clearTimeout(updateTimer);
        draft = toDraft(next);
        resetBounds = false;
        queryCaret = querySelectionEnd = draft.q.length;
        activeCategoryId = next.category[0] ?? null;
    }

    $effect(() => {
        activeFilterCount = appliedChips.length;
    });

    export function toggleFilterPanel() {
        if (expanded) dismiss();
        else openSearch();
    }

    function focusInput() {
        restoringFocus = true;
        searchInput.focus();
        restoringFocus = false;
    }

    function publishFilter(next = toDraft(draft), clearBounds = resetBounds) {
        clearTimeout(updateTimer);
        const applied = fromDraft(next, filter);
        if (deepEqual(applied, filter) && !clearBounds) return;
        filter = applied;
        resetBounds = false;
        onapply(fromDraft(next, applied), clearBounds);
    }

    function dismiss(restoreFocus = false) {
        if (!expanded) return;
        publishFilter();
        if (!pinned) expanded = false;
        if (restoreFocus) focusInput();
    }

    async function selectSuggestedLocation(location: LocationSearchResult, keyboard: boolean) {
        draft.q = "";
        if (onplaceselect) {
            draft.near = { radius: defaults.near.radius };
            await onplaceselect(location);
            dismiss(keyboard);
            return;
        }
        draft.near = { ...draft.near, lat: location.lat, lon: location.lon, name: location.name };
        resetBounds = true;
        dismiss(keyboard);
    }

    function containsSearch(node: Node) {
        return searchRoot.contains(node) || Boolean(searchPanel?.contains(node));
    }

    function updatePanelHeight() {
        if (pinned || !expanded || !searchHeading) return;
        const viewport = window.visualViewport;
        const top = viewport?.offsetTop ?? 0;
        const bottom = top + (viewport?.height ?? window.innerHeight);
        const summary = layout === "push" ? (searchRoot.querySelector<HTMLElement>(".applied-filters:not(.inline)")?.offsetHeight ?? 0) : 0;
        const panelTop = searchHeading.getBoundingClientRect().bottom;
        let available = bottom - panelTop - 16 - summary;
        const room = searchHeading.getBoundingClientRect().top - top - 12;
        if (available < 240 && room > 0) {
            window.scrollBy({ top: Math.min(240 - available, room), behavior: "instant" });
            available = bottom - searchHeading.getBoundingClientRect().bottom - 16 - summary;
        }
        panelMaxHeight = Math.max(0, available);
    }

    let outsidePress: { id: number; x: number; y: number } | undefined;
    function handleOutsidePointer(event: PointerEvent) {
        if (!expanded || !(event.target instanceof Node) || containsSearch(event.target)) return;
        if (layout === "push" && event.button === 0) outsidePress = { id: event.pointerId, x: event.clientX, y: event.clientY };
        else dismiss();
    }
    function clearOutsidePress() { outsidePress = undefined; }
    function clearLostOutsidePress(event: MouseEvent) { if (event.buttons === 0) clearOutsidePress(); }
    function handleOutsideRelease(event: PointerEvent) {
        const press = outsidePress;
        outsidePress = undefined;
        if (!press || press.id !== event.pointerId || event.type === "pointercancel") return;
        if (Math.hypot(event.clientX - press.x, event.clientY - press.y) < 4) dismiss();
    }
    function handleFocusOut(event: FocusEvent) {
        if (layout === "push" && outsidePress) return;
        if (!expanded || !(event.relatedTarget instanceof Node)) return;
        if (!containsSearch(event.relatedTarget)) dismiss();
    }

    function handleKeydown(event: KeyboardEvent) {
        if (event.isComposing || composing) return;
        if (pinned && event.key === "Escape") {
            if (!(event.target instanceof Node) || !containsSearch(event.target)) return;
            const inSuggestions = shortcuts?.containsTarget(event.target) || suggestions?.containsTarget(event.target);
            const reset = event.target instanceof Element && event.target.closest(".reset-button");
            if (event.target !== searchInput && !inSuggestions && !reset) return;
            event.preventDefault();
            event.stopPropagation();
            const popup = searchRoot.querySelector<HTMLElement>(".sidebar-suggestions");
            if (!suggestionsDismissed && popup?.getClientRects().length) {
                suggestionsDismissed = true;
                if (inSuggestions) focusInput();
            } else if (draft.q && !reset) {
                draft.q = "";
                queryCaret = querySelectionEnd = 0;
                publishFilter(draft);
            }
            return;
        }
        if (event.key === "Escape" && expanded) {
            event.preventDefault();
            event.stopPropagation();
            dismiss(true);
            return;
        }
        if (!(event.target instanceof Node) || !containsSearch(event.target)) return;
        if (event.key === "Escape" && event.target === searchInput) {
            event.preventDefault();
            draft = toDraft(filter);
            draft.q = "";
            queryCaret = querySelectionEnd = 0;
            publishFilter(draft, false);
            return;
        }
        if (event.key === "ArrowDown" && event.target === searchInput && suggestionsDismissed) {
            event.preventDefault();
            suggestionsDismissed = false;
            void tick().then(() => {
                if (!shortcuts?.handleKeydown(event, true)) suggestions?.handleKeydown(event, true);
            });
            return;
        }
        if (!suggestionsDismissed && shortcuts?.handleKeydown(event, event.target === searchInput)) return;
        if (!suggestionsDismissed && suggestions?.handleKeydown(event, event.target === searchInput)) return;
        if (event.key === "ArrowDown" && event.target === searchInput && !expanded) {
            event.preventDefault();
            openSearch();
        }
    }

    function updateQuery(event: Event) {
        const value = (event.currentTarget as HTMLInputElement).value;
        openSearch();
        draft.q = value;
        suggestionsDismissed = false;
        updateQuerySelection(event);
    }

    function updateQuerySelection(event: Event) {
        const input = event.currentTarget as HTMLInputElement;
        queryCaret = input.selectionStart ?? input.value.length;
        querySelectionEnd = input.selectionEnd ?? queryCaret;
    }

    function captureShortcut(choice: TrailSearchShortcutChoice, shortcut: TrailSearchShortcut) {
        if (choice.kind === "author") {
            draft.author = choice.author.id;
            rememberAuthor(choice.author);
        } else if (choice.kind === "tag") {
            if (!draft.tags.includes(choice.tag.name)) draft.tags = [...draft.tags, choice.tag.name];
        }
        const updated = consumeTrailSearchShortcut(draft.q, shortcut);
        draft.q = updated.value;
        queryCaret = querySelectionEnd = updated.caret;
        void tick().then(() => {
            focusInput();
            searchInput.setSelectionRange(updated.caret, updated.caret);
        });
    }

    function removeShortcut(choice: TrailSearchShortcutChoice) {
        if (choice.kind === "author") draft.author = "";
        else if (choice.kind === "tag") draft.tags = draft.tags.filter((tag) => tag !== choice.tag.name);
    }

    function applySearch(event: SubmitEvent) {
        event.preventDefault();
        if (composing) return;
        dismiss(true);
    }

    function resetSearch(event: MouseEvent) {
        const restoreFocus = event.currentTarget === document.activeElement;
        if (!expanded) draft = toDraft(filter);
        resetBounds = true;
        draft = { ...toDraft(defaults), q: "", category: [], subcategory: [], author: "", trainAccessible: false, isLoop: false, near: { radius: defaults.near.radius } };
        activeCategoryId = null;
        publishFilter();
        if (restoreFocus) {
            if (pinned) {
                if (event.detail === 0) focusInput();
            } else filterButton?.focus();
        }
    }

    function removeApplied(key: string) {
        const next = removeSummaryKeyFromDraft(key, expanded ? draft : filter, defaults, subcategories);
        publishFilter(next);
        if (expanded) {
            draft = toDraft(filter);
            if (!draft.category.includes(activeCategoryId ?? "")) activeCategoryId = draft.category[0] ?? null;
        }
    }
</script>

{#snippet directSuggestions()}
    <div hidden={suggestionsDismissed}>
        <TrailSearchShortcuts bind:this={shortcuts} id={`${id}-shortcuts`} filter={draft}
            caret={queryCaret} selectionEnd={querySelectionEnd} preserveInputFocus={pinned}
            onselect={captureShortcut} onremove={removeShortcut} onfocusinput={focusInput} />
        <TrailSearchSuggestions bind:this={suggestions} id={`${id}-suggestions`} query={draft.q}
            caret={queryCaret} selectionEnd={querySelectionEnd} preserveInputFocus={pinned}
            showTrails={trailSuggestions} filter={fromDraft(draft, filter)}
            onlocationselect={selectSuggestedLocation} />
    </div>
{/snippet}

<svelte:window onblur={clearOutsidePress} oncontextmenu={clearOutsidePress} onmousemove={clearLostOutsidePress} onpointerup={handleOutsideRelease} onpointercancel={handleOutsideRelease} onpointerdown={handleOutsidePointer} onkeydown={handleKeydown} onresize={updatePanelHeight} onscroll={updatePanelHeight} />

<div bind:this={searchRoot} class="trail-search-bar" data-search-root class:with-inline-controls={inlineControls} class:in-flow={layout !== "overlay"} class:sidebar={pinned} class:mobile-pill={mobilePill} onfocusout={handleFocusOut}>
    <form onsubmit={applySearch} class="search-form" class:expanded={expanded && !pinned} class:suggestions-dismissed={suggestionsDismissed} role="search" aria-label={$_("search-trails")}>
        <div bind:this={searchHeading} class="search-heading">
            <i class="fa fa-magnifying-glass" aria-hidden="true"></i>
            <input bind:this={searchInput} value={expanded ? draft.q : filter.q} type="search" autocomplete="off" aria-label={$_("search-trails")} placeholder={placeholder ?? (mobilePill ? $_("search") : $_("trail-search-placeholder"))}
                onfocus={() => { if (!restoringFocus) { suggestionsDismissed = false; openSearch(); } }}
                onclick={(event) => { suggestionsDismissed = false; openSearch(); updateQuerySelection(event); }}
                onselect={updateQuerySelection} onkeyup={updateQuerySelection} oninput={updateQuery}
                oncompositionstart={() => composing = true}
                oncompositionend={(event) => { composing = false; updateQuery(event); }}
                aria-controls={expanded ? `${id}-panel ${id}-shortcuts ${id}-suggestions` : `${id}-panel`} />
            {#if !mobilePill}
                <button type="button" data-testid="filter-train-accessible" aria-pressed={Boolean((expanded ? draft : filter).trainAccessible)}
                    onclick={(e) => { e.stopPropagation(); const next = toDraft(expanded ? draft : filter); next.trainAccessible = !next.trainAccessible; draft = next; publishFilter(next); }}
                    class={`px-2.5 py-1 rounded-full text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 border transition-colors ${(expanded ? draft : filter).trainAccessible ? "bg-forest text-white border-forest" : "bg-content/[0.05] hover:bg-content/[0.1] text-content/85 border-input-border/70"}`}>
                    <i class="fa fa-train text-[11px]" aria-hidden="true"></i><span>Cu trenul</span>
                </button>
                <button type="button" data-testid="filter-loop-trail" aria-pressed={Boolean((expanded ? draft : filter).isLoop)}
                    onclick={(e) => { e.stopPropagation(); const next = toDraft(expanded ? draft : filter); next.isLoop = !next.isLoop; draft = next; publishFilter(next); }}
                    class={`px-2.5 py-1 rounded-full text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 border transition-colors ${(expanded ? draft : filter).isLoop ? "bg-forest text-white border-forest" : "bg-content/[0.05] hover:bg-content/[0.1] text-content/85 border-input-border/70"}`}>
                    <i class="fa fa-rotate text-[11px]" aria-hidden="true"></i><span>{$_("loop-trail")}</span>
                </button>
                {#if viaFerrataSub}
                    <button type="button" data-testid="filter-via-ferrata" aria-pressed={isViaFerrataSelected((expanded ? draft : filter).subcategory, viaFerrataSub)}
                        onclick={(e) => { e.stopPropagation(); const next = toDraft(expanded ? draft : filter); next.subcategory = toggleViaFerrataSubcategory(next.subcategory, viaFerrataSub); draft = next; publishFilter(next); }}
                        class={`px-2.5 py-1 rounded-full text-xs font-semibold inline-flex items-center gap-1.5 shrink-0 border transition-colors ${isViaFerrataSelected((expanded ? draft : filter).subcategory, viaFerrataSub) ? "bg-forest text-white border-forest" : "bg-content/[0.05] hover:bg-content/[0.1] text-content/85 border-input-border/70"}`}>
                        <i class="fa fa-mountain text-[11px]" aria-hidden="true"></i><span>{displaySubcategoryLabel(viaFerrataSub, $locale)}</span>
                    </button>
                {/if}
            {/if}
            {#if resetEnabled}
                <button type="button" class="btn-icon icon-button reset-button" aria-label={$_("trail-search-reset")} title={$_("trail-search-reset")} onclick={resetSearch}>
                    {#if mobilePill}
                        <svg class="w-4 h-4 text-content/70" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                            <path d="M18 6 6 18" />
                            <path d="m6 6 12 12" />
                        </svg>
                    {:else}
                        <i class="fa fa-filter-circle-xmark" aria-hidden="true"></i>
                    {/if}
                </button>
            {/if}
            {#if !pinned && !mobilePill}
                <button type="button" class="btn-icon icon-button" bind:this={filterButton} aria-label={$_(expanded ? "trail-search-close" : "trail-search-filter-by")} aria-expanded={expanded} aria-controls={`${id}-panel`}
                    onclick={(event) => { if (expanded) dismiss(event.detail === 0); else { openSearch(); if (event.detail === 0) focusInput(); } }}>
                    <i class={`fa ${expanded ? "fa-xmark" : "fa-sliders"}`} aria-hidden="true"></i>
                </button>
            {/if}
        </div>
        {#if pinned}
            <div class="sidebar-suggestions">{@render directSuggestions()}</div>
        {/if}
        {#if expanded}
            <TrailSearchFiltersPanel
                {id} {pinned} {filterPanelTarget} {panelMaxHeight}
                bind:draft {defaults} {categories} {categoryItems} {subcategories}
                {generalEditors} {advancedEditors}
                bind:activeEditor bind:activeAdvancedEditor bind:activeCategoryId bind:moreExpanded
                {advancedCount} {authorLabels} onrememberauthor={rememberAuthor}
                onfocusout={handleFocusOut} onpanelheightchange={updatePanelHeight}
                bind:panelEl={searchPanel} suggestions={directSuggestions}
            />
        {/if}
    </form>
    {#if appliedChips.length && !mobilePill}<SearchFilterSummary chips={appliedChips} onremove={removeApplied} />{/if}
</div>

<style>
    .trail-search-bar { position: relative; width: 100%; }
    button { cursor: pointer; }
    button, input { font: inherit; }
    button:focus-visible, input:focus-visible { outline: 2px solid rgba(var(--input-border-focus)); outline-offset: 3px; }
    .search-form { background: rgba(var(--input-background)); border-radius: .5rem; position: relative; }
    .with-inline-controls .search-heading { padding-right: calc(var(--trail-controls-width, 5.5rem) + var(--trail-controls-inset, .6rem) + .5rem); }
    .search-form:hover .search-heading, .search-form:focus-within .search-heading, .search-form.expanded .search-heading { border-color: rgba(var(--input-border-focus)); }
    .search-form.expanded { background: rgba(var(--menu-background)); border-radius: .5rem .5rem 0 0; z-index: 30; }
    .search-form.expanded .search-heading { border-bottom-color: transparent; }
    .search-heading { align-items: center; border: 1px solid rgba(var(--input-border)); border-radius: inherit; display: flex; gap: 1rem; min-height: 3.125rem; padding: .25rem 1.2rem; }
    .search-heading > i { color: rgba(var(--content), .65); font-size: 1.15rem; }
    .search-heading input { background: transparent; border: 0; color: rgba(var(--content)); flex: 1; font-size: 1rem; min-width: 0; outline: 0; padding: .35rem 0; text-overflow: ellipsis; }
    .search-heading input::placeholder { color: rgba(var(--content), .48); }
    .search-heading input:focus-visible { outline: none; }
    .icon-button { align-items: center; border-radius: 50%; display: flex; flex-shrink: 0; height: 2rem; justify-content: center; width: 2rem; }
    .sidebar .search-form:not(.suggestions-dismissed):focus-within:has(:global(.direct-suggestions), :global(.shortcut-suggestions), :global(.captured-filters)) .search-heading { border-bottom-color: transparent; border-radius: .5rem .5rem 0 0; }
    .sidebar-suggestions { background: rgba(var(--menu-background)); border: 1px solid rgba(var(--input-border-focus)); border-top: 0; border-radius: 0 0 .5rem .5rem; box-shadow: 0 8px 24px rgb(0 0 0 / .12); display: none; left: 0; max-height: min(24rem, 50vh); overflow-y: auto; padding: 1rem 1.2rem; position: absolute; right: 0; top: calc(100% - 1px); z-index: 30; }
    .search-form:not(.suggestions-dismissed):focus-within .sidebar-suggestions:has(:global(.direct-suggestions), :global(.shortcut-suggestions), :global(.captured-filters)) { display: block; }
    .sidebar-suggestions :global(.direct-suggestions), .sidebar-suggestions :global(.shortcut-suggestions) { border-bottom: 0; margin-bottom: 0; padding-bottom: 0; }
    @media (width < 768px) {
        .search-form { border-radius: .5rem; }
        .search-form.expanded { border-radius: .5rem .5rem 0 0; }
        .search-heading { gap: .75rem; padding-inline: 1rem; }
        .search-heading input { font-size: 1rem; }
    }
    @media (prefers-reduced-motion: reduce) { .search-form { transition: none; } }
    @media (max-width: 639px) {
        .with-inline-controls .search-heading { gap: .5rem; padding-left: .65rem; }
        .with-inline-controls .search-heading > i { display: none; }
    }
    .mobile-pill .search-form { background: rgba(var(--menu-background)); border-radius: 9999px; box-shadow: 0 4px 16px rgb(0 0 0 / 0.16); }
    .mobile-pill .search-form.expanded { border-radius: 9999px; }
    .mobile-pill .search-heading { border-color: rgba(var(--input-border), 0.45); border-radius: 9999px; gap: 0.75rem; min-height: 3rem; padding: 0.25rem 1.15rem; }
    .mobile-pill .search-form.expanded .search-heading { border-bottom-color: rgba(var(--input-border-focus)); }
    .mobile-pill .search-heading > i { color: rgba(var(--content), 0.75); display: inline-block !important; font-size: 1.05rem; }
</style>
