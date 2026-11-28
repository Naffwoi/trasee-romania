<script lang="ts">
    import type { Snippet } from "svelte";
    import type { ActorSearchResult } from "#lib/models/activitypub/actor.ts";
    import type { Category } from "#lib/models/category.ts";
    import type { Subcategory } from "#lib/models/subcategory.ts";
    import type { TrailFilter } from "#lib/models/trail.ts";
    import type { TrailSearchFilterId, trailSearchFilters } from "#lib/models/trail_search_settings.ts";

    type TrailSearchFilterItem = (typeof trailSearchFilters)[number];
    import { subcategoryPreferences } from "#lib/stores/subcategory_preference_store.ts";
    import {
        displayCategoryIcon,
        displayCategoryName,
        displaySubcategoryBadgeIcon,
        displaySubcategoryIcon,
        displaySubcategoryLabel,
        sortedSubcategoriesByPreference,
        subcategoryVisible,
    } from "#lib/util/category_util.ts";
    import { formatDistance } from "#lib/util/format_util.ts";
    import { noSubcategoryFilterCategory, noSubcategoryFilterValue } from "#lib/util/trail_filter_util.ts";
    import type { TrailSearchDraft } from "#lib/util/trail_search_draft.ts";
    import { _, locale } from "svelte-i18n";
    import TrailSearchField from "./trail_search_field.svelte";
    import TrailSearchLocation from "./trail_search_location.svelte";
    import TrailSearchRange from "./trail_search_range.svelte";
    import { formatSearchLocationName, isSearchEditorActive, sidebarHeadingIcon } from "./trail_search_summary_util";

    interface Props {
        id: string;
        pinned: boolean;
        filterPanelTarget?: HTMLDivElement;
        panelMaxHeight: number;
        draft: TrailSearchDraft;
        defaults: TrailFilter;
        categories: Category[];
        categoryItems: Category[];
        subcategories: Subcategory[];
        generalEditors: TrailSearchFilterItem[];
        advancedEditors: TrailSearchFilterItem[];
        activeEditor: TrailSearchFilterId | null;
        activeAdvancedEditor: TrailSearchFilterId | null;
        activeCategoryId: string | null;
        moreExpanded: boolean;
        advancedCount: number;
        authorLabels: Record<string, string>;
        onrememberauthor: (author: ActorSearchResult) => void;
        onfocusout: (event: FocusEvent) => void;
        onpanelheightchange: () => void;
        panelEl?: HTMLDivElement;
        suggestions: Snippet;
    }

    let {
        id,
        pinned,
        filterPanelTarget,
        panelMaxHeight,
        draft = $bindable(),
        defaults,
        categories,
        categoryItems,
        subcategories,
        generalEditors,
        advancedEditors,
        activeEditor = $bindable(),
        activeAdvancedEditor = $bindable(),
        activeCategoryId = $bindable(),
        moreExpanded = $bindable(),
        advancedCount,
        authorLabels,
        onrememberauthor,
        onfocusout,
        onpanelheightchange,
        panelEl = $bindable(),
        suggestions,
    }: Props = $props();

    let refinableCategoryIds = $derived(draft.category.filter(canRefineCategory));
    let selectedCategory = $derived(categories.find((item) => item.id === activeCategoryId));
    let activeSubcategories = $derived(
        sortedSubcategoriesByPreference(
            subcategories.filter(
                (item) =>
                    item.category === activeCategoryId &&
                    (subcategoryVisible(item.id, $subcategoryPreferences) ||
                        draft.subcategory.includes(item.id)),
            ),
            $subcategoryPreferences,
            $locale,
        ),
    );

    function canRefineCategory(categoryId: string) {
        return subcategories.some(
            (item) =>
                item.category === categoryId &&
                (subcategoryVisible(item.id, $subcategoryPreferences) ||
                    draft.subcategory.includes(item.id)),
        );
    }

    function toggleCategory(categoryId: string) {
        if (draft.category.includes(categoryId)) {
            draft.category = draft.category.filter((item) => item !== categoryId);
            const ids = subcategories.filter((item) => item.category === categoryId).map((item) => item.id);
            draft.subcategory = draft.subcategory.filter(
                (item) => !ids.includes(item) && noSubcategoryFilterCategory(item) !== categoryId,
            );
        } else {
            draft.category = [...draft.category, categoryId];
            if (canRefineCategory(categoryId)) activeCategoryId = categoryId;
        }
    }

    function selectedSubcategories() {
        const ids = activeSubcategories.map((item) => item.id);
        return draft.subcategory.filter(
            (item) => ids.includes(item) || noSubcategoryFilterCategory(item) === activeCategoryId,
        );
    }

    function clearSubcategories() {
        const ids = subcategories.filter((item) => item.category === activeCategoryId).map((item) => item.id);
        draft.subcategory = draft.subcategory.filter(
            (item) => !ids.includes(item) && noSubcategoryFilterCategory(item) !== activeCategoryId,
        );
    }

    function toggleSubcategory(subcategoryId: string) {
        draft.subcategory = draft.subcategory.includes(subcategoryId)
            ? draft.subcategory.filter((item) => item !== subcategoryId)
            : [...draft.subcategory, subcategoryId];
    }

    function difficultyName(value: number) {
        return $_(["easy", "moderate", "difficult"][value]);
    }

    function chipLabel(editor: TrailSearchFilterId, key: string) {
        if (!isSearchEditorActive(editor, draft, defaults)) return $_(key);
        switch (editor) {
            case "activity": {
                const category = categories.find((item) => item.id === draft.category[0]);
                return draft.category.length === 1 && category
                    ? displayCategoryName(category, $locale)
                    : `${$_(key)} · ${draft.category.length}`;
            }
            case "location":
                return `${formatSearchLocationName(draft)} · ${formatDistance(draft.near.radius)}`;
            case "distance":
                return `${formatDistance(draft.distanceMin)} – ${formatDistance(draft.distanceMax)}${draft.distanceMax >= draft.distanceLimit ? "+" : ""}`;
            case "difficulty":
                return draft.difficulty.map(difficultyName).join(", ");
            default:
                return $_(key);
        }
    }

    function placeFilterPanel(node: HTMLDivElement, target: HTMLDivElement | undefined) {
        const anchor = document.createComment("search-filter-panel");
        node.before(anchor);
        function move(next: HTMLDivElement | undefined) {
            if (next) next.append(node);
            else anchor.after(node);
            onpanelheightchange();
        }
        move(target);
        return {
            update: move,
            destroy() {
                node.remove();
                anchor.remove();
            },
        };
    }
</script>

{#snippet filterEditor(editor: TrailSearchFilterId)}
    {#if editor === "activity"}
        <p class="editor-help">{$_("trail-search-activity-help")}</p>
        <div class="activity-grid">
            {#each categoryItems as category}
                {@const selected = draft.category.includes(category.id)}
                <button type="button" class="activity-option" class:chosen={selected} aria-pressed={selected} onclick={() => toggleCategory(category.id)}>
                    <i class={`fa ${displayCategoryIcon(category)} activity-icon`} aria-hidden="true"></i>
                    <span>{displayCategoryName(category, $locale)}</span>
                    {#if selected}<i class="fa fa-check selection-check" aria-hidden="true"></i>{/if}
                </button>
            {/each}
        </div>
        {#if refinableCategoryIds.length}
            <div class="refinement">
                <div class="refinement-heading"><span>{$_("trail-search-refine")}</span>
                    <div class="category-switch" role="group" aria-label={$_("trail-search-refine")}>
                        {#each refinableCategoryIds as categoryId}
                            {@const category = categories.find((item) => item.id === categoryId)}
                            {#if category}<button type="button" class:current={activeCategoryId === category.id} aria-pressed={activeCategoryId === category.id} onclick={() => activeCategoryId = category.id}>{displayCategoryName(category, $locale)}</button>{/if}
                        {/each}
                    </div>
                </div>
                {#if selectedCategory && activeSubcategories.length}
                    {@const allSelected = selectedSubcategories().length === 0}
                    {@const noneSelected = draft.subcategory.includes(noSubcategoryFilterValue(selectedCategory.id))}
                    <div class="choice-row">
                        <button type="button" class="choice subcategory-choice" class:chosen={allSelected} aria-pressed={allSelected} onclick={clearSubcategories}>
                            <span class="subcategory-icon" aria-hidden="true"><i class="fa fa-layer-group"></i></span>
                            <span>{$_("trail-search-all-subcategories")}</span>
                            {#if allSelected}<i class="fa fa-check selection-check" aria-hidden="true"></i>{/if}
                        </button>
                        <button type="button" class="choice subcategory-choice" class:chosen={noneSelected} aria-pressed={noneSelected} onclick={() => toggleSubcategory(noSubcategoryFilterValue(selectedCategory!.id))}>
                            <span class="subcategory-icon" aria-hidden="true"><i class={`fa ${displayCategoryIcon(selectedCategory)}`}></i><i class="fa-regular fa-circle subcategory-badge"></i></span>
                            <span>{$_("no-subcategory")}</span>
                            {#if noneSelected}<i class="fa fa-check selection-check" aria-hidden="true"></i>{/if}
                        </button>
                        {#each activeSubcategories as subcategory}
                            {@const selected = draft.subcategory.includes(subcategory.id)}
                            {@const badgeIcon = displaySubcategoryBadgeIcon(subcategory)}
                            <button type="button" class="choice subcategory-choice" class:chosen={selected} aria-pressed={selected} onclick={() => toggleSubcategory(subcategory.id)}>
                                <span class="subcategory-icon" aria-hidden="true">
                                    <i class={`fa ${displaySubcategoryIcon(subcategory, selectedCategory)}`}></i>
                                    {#if badgeIcon}<i class={`fa ${badgeIcon} subcategory-badge`}></i>{/if}
                                </span>
                                <span>{displaySubcategoryLabel(subcategory, $locale)}</span>
                                {#if selected}<i class="fa fa-check selection-check" aria-hidden="true"></i>{/if}
                            </button>
                        {/each}
                    </div>
                {/if}
            </div>
        {/if}
    {:else if editor === "location"}
        <TrailSearchLocation bind:near={draft.near} dismissOnEscape={pinned} />
    {:else if editor === "distance"}
        <TrailSearchRange label={$_("distance")} bind:min={draft.distanceMin} bind:max={draft.distanceMax} limit={draft.distanceLimit} formatValue={formatDistance} />
    {:else}
        <TrailSearchField field={editor} bind:filter={draft} authorLabel={authorLabels[draft.author ?? ""]} onauthorselect={onrememberauthor} dismissOnEscape={pinned} />
    {/if}
{/snippet}

{#snippet filterGroup(editors: TrailSearchFilterItem[], active: TrailSearchFilterId | null, select: (editor: TrailSearchFilterId) => void, editorId: string, label: string, includeMore = false)}
    <p class="filter-caption">{label}</p>
    <div class="filter-chips" role="group" aria-label={label}>
        {#each editors as editor}
            <button type="button" class="filter-chip" class:editing={active === editor.id} class:selected={isSearchEditorActive(editor.id, draft, defaults)} aria-pressed={active === editor.id} aria-controls={editorId} onclick={() => select(editor.id)}>
                <i class={`fa ${editor.icon}`} aria-hidden="true"></i><span>{chipLabel(editor.id, editor.label)}</span>
                {#if isSearchEditorActive(editor.id, draft, defaults)}<i class="fa fa-check chip-check" aria-hidden="true"></i>{/if}
            </button>
        {/each}
        {#if includeMore && advancedEditors.length}
            <button type="button" class="filter-chip advanced-toggle" aria-expanded={moreExpanded} aria-controls={`${id}-advanced`}
                onclick={() => moreExpanded = !moreExpanded}>
                <i class="fa fa-ellipsis" aria-hidden="true"></i>
                <span>{$_(moreExpanded ? "trail-search-less" : "trail-search-more")}{advancedCount ? ` · ${advancedCount}` : ""}</span>
                <i class={`fa fa-chevron-${moreExpanded ? "up" : "down"}`} aria-hidden="true"></i>
            </button>
        {/if}
    </div>
    {@const currentEditor = editors.find(editor => editor.id === active)}
    {#if currentEditor}
        <section id={editorId} class="editor" aria-label={$_(currentEditor.label)}>
            {@render filterEditor(currentEditor.id)}
        </section>
    {/if}
{/snippet}

{#snippet sidebarGroup(editors: TrailSearchFilterItem[])}
    {#each editors as editor}
        {@const icon = sidebarHeadingIcon(editor.id, editor.icon, draft.completed)}
        <section class="sidebar-section" aria-labelledby={`${id}-sidebar-${editor.id}`}>
            <h3 id={`${id}-sidebar-${editor.id}`}>
                {#if icon}<i class={`fa ${icon}`} aria-hidden="true"></i>{/if}
                {$_(editor.label)}
            </h3>
            {@render filterEditor(editor.id)}
        </section>
    {/each}
{/snippet}

<div bind:this={panelEl} use:placeFilterPanel={pinned ? filterPanelTarget : undefined}
    id={`${id}-panel`} class="search-panel" class:sidebar-panel={pinned} role="region"
    aria-label={$_("trail-search-filter-by")} style:max-height={pinned ? undefined : `${panelMaxHeight}px`} onfocusout={onfocusout}>
    <div class="filter-body">
        {#if pinned}
            <div class="general-filters sidebar-fields">{@render sidebarGroup(generalEditors)}</div>
            {#if advancedEditors.length}
                <div class="sidebar-more">
                    <button type="button" class="sidebar-more-toggle" aria-expanded={moreExpanded} aria-controls={`${id}-advanced`}
                        onclick={() => moreExpanded = !moreExpanded}>
                        <span>
                            {$_("trail-search-more")}
                            {#if advancedCount}<span class="advanced-count">{advancedCount}</span>{/if}
                        </span>
                        <i class={`fa fa-chevron-${moreExpanded ? "up" : "down"}`} aria-hidden="true"></i>
                    </button>
                    {#if moreExpanded}
                        <div id={`${id}-advanced`} class="advanced-filters sidebar-fields">{@render sidebarGroup(advancedEditors)}</div>
                    {/if}
                </div>
            {/if}
        {:else}
            {@render suggestions()}
            {#if generalEditors.length || advancedEditors.length}
                <div class="general-filters">
                    {@render filterGroup(generalEditors, activeEditor, editor => activeEditor = editor, `${id}-editor`, $_("trail-search-filter-by"), true)}
                </div>
            {/if}
            {#if moreExpanded && advancedEditors.length}
                <div id={`${id}-advanced`} class="advanced-filters">
                    {@render filterGroup(advancedEditors, activeAdvancedEditor, editor => activeAdvancedEditor = editor, `${id}-advanced-editor`, $_("trail-search-more"))}
                </div>
            {/if}
        {/if}
    </div>
</div>

<style>
    button { cursor: pointer; font: inherit; }
    button:focus-visible { outline: 2px solid rgba(var(--input-border-focus)); outline-offset: 3px; }
    .search-panel { background: rgba(var(--menu-background)); border: 1px solid rgba(var(--input-border-focus)); border-top: 0; border-radius: 0 0 .5rem .5rem; box-shadow: 0 14px 24px rgb(0 0 0 / .12); color: rgba(var(--content)); container-type: inline-size; display: flex; flex-direction: column; left: 0; overflow: hidden; position: absolute; right: 0; top: calc(100% - 1px); }
    :global(.in-flow) .search-panel { box-shadow: none; margin-bottom: -1px; position: relative; top: -1px; }
    .sidebar-panel { border: 1px solid rgba(var(--input-border)); border-radius: .5rem; box-shadow: none; margin: 0; overflow: visible; position: relative; top: 0; }
    .sidebar-panel .filter-body { overflow: visible; padding: 1rem; }
    .sidebar-panel .editor-help { display: none; }
    .sidebar-panel .activity-grid, .sidebar-panel .refinement .choice-row { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); }
    .sidebar-panel .activity-option { padding: .5rem .65rem; }
    .sidebar-panel .filter-chip { font-size: .8rem; gap: .45rem; padding-inline: .7rem; }
    .sidebar-panel .subcategory-choice { padding: .5rem .65rem; }
    .sidebar-fields { display: grid; gap: 1rem; }
    .sidebar-section { min-width: 0; }
    .sidebar-section + .sidebar-section { border-top: 1px solid rgba(var(--separator)); padding-top: 1rem; }
    .sidebar-section h3 { align-items: center; display: flex; font-size: .85rem; font-weight: 600; gap: .55rem; margin: 0 0 .75rem; }
    .sidebar-section h3 i { opacity: .65; }
    .sidebar-more { border-top: 1px solid rgba(var(--separator)); margin-top: 1rem; }
    .sidebar-more-toggle { align-items: center; display: flex; font-size: .85rem; font-weight: 600; gap: .75rem; justify-content: space-between; padding-block: .75rem; text-align: left; width: 100%; }
    .sidebar-more-toggle > span { align-items: center; display: flex; gap: .5rem; min-width: 0; }
    .sidebar-more-toggle > i { flex-shrink: 0; font-size: .65rem; }
    .advanced-count { align-items: center; background: rgba(var(--toggle-active)); border-radius: 50%; color: white; display: inline-flex; font-size: .65rem; height: 1.25rem; justify-content: center; min-width: 1.25rem; padding-inline: .25rem; }
    .sidebar-more .advanced-filters { border: 0; margin: 0; padding: .25rem 0 1rem; }
    .filter-body { container-type: inline-size; min-height: 0; min-width: 0; overflow-y: auto; padding: 1.3rem 1.5rem 1.6rem; }
    .filter-caption { color: rgba(var(--content), .65); font-size: .8rem; font-weight: 600; margin: 0 0 .8rem; }
    .filter-chips { display: flex; flex-wrap: wrap; gap: .55rem; }
    .filter-chip { align-items: center; border: 1px solid rgba(var(--input-border)); border-radius: .5rem; display: inline-flex; font-size: .85rem; font-weight: 500; gap: .55rem; max-width: 100%; min-height: 2.55rem; min-width: 0; overflow-wrap: anywhere; padding: .55rem .95rem; transition: background .15s, border-color .15s; }
    .filter-chip > i { flex-shrink: 0; }
    .filter-chip > span { min-width: 0; }
    .filter-chip > i:first-child { font-size: .8rem; opacity: .7; }
    .filter-chip:hover, .choice:hover { background: rgba(var(--secondary-hover)); }
    .filter-chip.editing { border-color: rgba(var(--input-border-focus)); box-shadow: inset 0 0 0 1px rgba(var(--input-border-focus)); }
    .filter-chip.selected { background: rgba(var(--input-border-focus), .1); }
    .chip-check { font-size: .65rem; }
    .editor { padding-top: 1.1rem; }
    .editor-help { color: rgba(var(--content), .65); font-size: .85rem; line-height: 1.6; margin: 0 0 1.15rem; }
    .activity-grid { display: flex; flex-wrap: wrap; gap: .65rem; }
    .activity-option { align-items: center; border: 1px solid rgba(var(--input-border)); border-radius: .5rem; display: inline-flex; gap: .6rem; max-width: 100%; min-height: 2.75rem; min-width: 0; padding: .6rem .9rem; position: relative; text-align: left; }
    .activity-option:hover { background: rgba(var(--secondary-hover)); }
    .activity-option > span:first-of-type { flex: 1; font-size: .85rem; }
    .activity-option > span:first-of-type, .subcategory-choice > span:not(.subcategory-icon) { min-width: 0; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
    .activity-icon { flex-shrink: 0; font-size: 1.1rem; opacity: .75; text-align: center; width: 1.35rem; }
    .chosen { background: rgba(var(--input-border-focus), .08); border-color: rgba(var(--input-border-focus)) !important; }
    .selection-check { background: rgba(var(--menu-background)); border: 1px solid rgba(var(--input-border-focus)); border-radius: 50%; font-size: .5rem; padding: .2rem; position: absolute; right: -.25rem; top: -.25rem; }
    .refinement { border-top: 1px solid rgba(var(--separator), .65); margin-top: 1.3rem; padding-top: 1rem; }
    .refinement-heading { align-items: center; display: flex; flex-wrap: wrap; font-size: .75rem; gap: .75rem; margin-bottom: .8rem; }
    .refinement-heading > span { color: rgba(var(--content), .55); }
    .category-switch { display: flex; flex-wrap: wrap; gap: .5rem; }
    .category-switch button { border-bottom: 2px solid transparent; font-size: .8rem; max-width: 100%; overflow: hidden; padding: .25rem .1rem; text-overflow: ellipsis; white-space: nowrap; }
    .category-switch button.current { border-color: rgba(var(--input-border-focus)); font-weight: 600; }
    .choice-row { display: flex; flex-wrap: wrap; gap: .65rem; }
    .choice { align-items: center; border: 1px solid rgba(var(--input-border)); border-radius: .5rem; display: inline-flex; font-size: .85rem; gap: .6rem; max-width: 100%; min-height: 2.6rem; min-width: 0; overflow-wrap: anywhere; padding: .6rem 1rem; }
    .subcategory-choice { position: relative; }
    .subcategory-icon { flex-shrink: 0; font-size: 1.1rem; line-height: 1.35rem; opacity: .75; position: relative; text-align: center; width: 1.5rem; }
    .subcategory-badge { background: rgba(var(--menu-background)); border-radius: .25rem; font-size: .5rem; padding: .1rem; position: absolute; right: -.15rem; top: -.1rem; }
    .advanced-filters { border-top: 1px solid rgba(var(--separator)); margin-top: 1.4rem; min-width: 0; padding-top: 1.25rem; }
    .advanced-toggle { align-items: center; display: inline-flex; font-size: .8rem; font-weight: 500; gap: .6rem; min-height: 2.5rem; min-width: 0; }
    .advanced-toggle > i { flex-shrink: 0; }
    .advanced-toggle > span { min-width: 0; overflow-wrap: anywhere; }
    .advanced-toggle > i:last-child { font-size: .6rem; margin-left: .15rem; }
    @media (width < 768px) {
        .search-panel { border-radius: 0 0 .5rem .5rem; }
        .filter-body { padding: 1rem; }
        .filter-chips { gap: .45rem; }
        .filter-chip { font-size: .75rem; gap: .4rem; min-height: 2.5rem; padding: .5rem .75rem; }
    }
    @media (prefers-reduced-motion: reduce) { .filter-chip { transition: none; } }
    :global(.mobile-pill) .search-panel {
        border: 1px solid rgba(var(--input-border));
        border-radius: 1rem;
        box-shadow: 0 14px 32px rgb(0 0 0 / 0.2);
        top: calc(100% + 0.5rem);
        z-index: 45;
    }
</style>
