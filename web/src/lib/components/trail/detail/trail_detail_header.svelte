<script lang="ts">
    import { goto } from "$app/navigation";
    import { page } from "$app/state";
    import type { Trail } from "#lib/models/trail.ts";
    import { TrailLike } from "#lib/models/trail_like.ts";
    import { activeGroupSession } from "#lib/stores/group_store.ts";
    import { show_toast } from "#lib/stores/toast_store.svelte.ts";
    import { trail_like_create, trail_like_delete } from "#lib/stores/trail_like_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { handleFromRecordWithIRI } from "#lib/util/activitypub_util.ts";
    import { displayCategoryName } from "#lib/util/category_util.ts";
    import { formatDecimal } from "#lib/util/format_util.ts";
    import { untrack } from "svelte";
    import { _, locale } from "svelte-i18n";
    import TrailDropdown, { type MergeResult } from "../trail_dropdown.svelte";
    import TrailDetailEditor from "./trail_detail_editor.svelte";

    interface Props {
        trail: Trail;
        handle: string;
        mode?: "overview" | "map" | "list";
        massifLabel?: string;
        canEditTrail?: boolean;
        navigateHref: string;
        reviewSummary: { averageRating: number; ratedCount: number; totalCount: number };
        onOpenGroup?: () => void;
        onStartNavigate?: () => void;
    }

    let {
        trail = $bindable(),
        handle,
        mode = "map",
        massifLabel = "",
        canEditTrail = false,
        navigateHref,
        reviewSummary,
        onOpenGroup,
        onStartNavigate,
    }: Props = $props();

    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

    let tagsEditor: TrailDetailEditor | undefined = $state();
    let nameEditor: TrailDetailEditor | undefined = $state();
    let editingName: boolean = $state(false);
    let editingTags: boolean = $state(false);

    let trailLike = $state(
        untrack(() =>
            trail.expand?.trail_like_via_trail?.find(
                (l) => l.actor === $currentUser?.actor,
            ),
        ),
    );
    let likeBusy = $state(false);

    const difficultyMeta = $derived.by(() => {
        const diff = trail.difficulty;
        if (diff === "difficult") {
            return {
                label: $_("difficult"),
                cls: "bg-danger-bg text-danger-text dark:bg-input-background-error",
            };
        }
        if (diff === "moderate") {
            return {
                label: $_("moderate"),
                cls: "bg-mint text-forest dark:bg-secondary-hover dark:text-primary",
            };
        }
        return {
            label: $_("easy"),
            cls: "bg-sage text-text-secondary dark:bg-secondary-hover dark:text-content",
        };
    });

    const headerTagChips = $derived.by(() => {
        const names = new Set<string>();
        for (const tag of trail.expand?.tags ?? []) {
            const trimmed = tag.name.trim();
            if (trimmed && !/^rom[âa]nia$/i.test(trimmed)) {
                names.add(trimmed);
            }
        }
        if (trail.train_accessible && !names.has("Cu trenul")) {
            names.add("Cu trenul");
        }
        return [...names];
    });

    async function toggleSaveTrail() {
        if (!$currentUser) {
            void goto(`/login?redirect=${encodeURIComponent(page.url.pathname)}`);
            return;
        }
        if (!trail.id || likeBusy) return;
        likeBusy = true;
        try {
            if (trailLike) {
                await trail_like_delete(trailLike);
                trailLike = undefined;
                show_toast({
                    icon: "check",
                    type: "success",
                    text: isEn ? "Removed from saved" : "Scos din salvate",
                });
            } else {
                trailLike = await trail_like_create(
                    new TrailLike($currentUser.actor, trail.id),
                );
                show_toast({
                    icon: "check",
                    type: "success",
                    text: isEn ? "Trail saved" : "Traseu salvat",
                });
            }
        } catch {
            show_toast({
                icon: "close",
                type: "error",
                text: $_("error-liking-trail"),
            });
        } finally {
            likeBusy = false;
        }
    }

    async function shareTrail() {
        const shareUrl = page.url.href;
        try {
            if (typeof navigator !== "undefined" && typeof navigator.share === "function") {
                await navigator.share({ title: trail.name, url: shareUrl });
                return;
            }
            if (typeof navigator !== "undefined" && navigator.clipboard) {
                await navigator.clipboard.writeText(shareUrl);
                show_toast({
                    icon: "check",
                    type: "success",
                    text: isEn ? "Link copied" : "Link copiat",
                });
            }
        } catch {
            // User cancelled share dialog
        }
    }

    function handleTrailMerge(result: MergeResult) {
        if (!trail.id || !result.deletedTrailIds.includes(trail.id)) return;
        const targetHandle = handleFromRecordWithIRI(result.targetTrail);
        const targetPath = `/map/trail/${targetHandle}/${result.targetTrail.id}`;
        const search = page.url.searchParams.toString();
        goto(search ? `${targetPath}?${search}` : targetPath);
    }
</script>

<section
    class="pt-6 pb-6 border-b border-border dark:border-input-border {mode === 'list' ? 'px-5' : ''}"
>
    <div class="flex flex-col lg:flex-row lg:items-start lg:justify-between gap-5">
        <div class="min-w-0 flex-1 space-y-2.5">
            <div class="flex flex-wrap items-center gap-2.5 text-[13px]">
                <span
                    class="inline-flex items-center rounded-full px-3 py-1 text-xs font-bold {difficultyMeta.cls}"
                >
                    {difficultyMeta.label}
                </span>
                {#if massifLabel}
                    <span class="font-semibold text-text-secondary dark:text-content/75">
                        {massifLabel}
                    </span>
                {/if}
                {#if trail.expand?.category && mode === "list"}
                    <span class="text-text-muted dark:text-content/65">
                        · {displayCategoryName(trail.expand.category, $locale)}
                    </span>
                {/if}
            </div>

            <TrailDetailEditor
                bind:this={nameEditor}
                bind:trail
                field="name"
                {mode}
                bind:editing={editingName}
            />
            {#if !editingName}
                <div class="group flex items-center gap-2">
                    <h1
                        class="{mode === 'list'
                            ? 'text-2xl sm:text-3xl'
                            : 'text-[30px] sm:text-[40px]'} font-extrabold tracking-[-0.02em] leading-[1.15] text-ink dark:text-content wrap-anywhere"
                    >
                        {trail.name}
                    </h1>
                    {#if canEditTrail}
                        <button
                            class="btn-icon tooltip shrink-0 opacity-0 hover:opacity-100 focus:opacity-100 group-hover:opacity-100 transition-opacity"
                            type="button"
                            aria-label={$_("name")}
                            data-title={$_("name")}
                            onclick={() => nameEditor?.start()}
                        >
                            <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                                <path d="M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z" />
                            </svg>
                        </button>
                    {/if}
                </div>
            {/if}

            {#if reviewSummary.ratedCount >= 3}
                <a
                    href="#reviews"
                    class="inline-flex items-center gap-2 text-sm text-ink dark:text-content hover:underline"
                >
                    <span class="inline-flex items-center gap-0.5 text-ink dark:text-content" aria-hidden="true">
                        {#each [1, 2, 3, 4, 5] as star}
                            <svg class="w-3.5 h-3.5 {star <= Math.round(reviewSummary.averageRating) ? 'fill-current' : 'fill-border'}" viewBox="0 0 24 24">
                                <path d="M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2z" />
                            </svg>
                        {/each}
                    </span>
                    <span class="font-bold tabular-nums">
                        {formatDecimal(reviewSummary.averageRating, { maxDecimals: 1, locale: isEn ? "en" : "ro" })}
                    </span>
                    <span class="text-text-muted dark:text-content/65 underline tabular-nums">
                        {reviewSummary.ratedCount} {isEn ? "reviews" : "recenzii"}
                    </span>
                </a>
            {/if}

            <TrailDetailEditor
                bind:this={tagsEditor}
                bind:trail
                field="tags"
                bind:editing={editingTags}
            />
            {#if !editingTags && (headerTagChips.length > 0 || canEditTrail)}
                <div class="group flex flex-wrap items-center gap-2 pt-1">
                    {#each headerTagChips as tagName}
                        <span class="inline-flex items-center rounded-full bg-mint text-forest dark:bg-secondary-hover dark:text-primary px-3.5 py-1 text-xs font-semibold">
                            {tagName}
                        </span>
                    {/each}
                    {#if canEditTrail}
                        <button
                            class="btn-icon tooltip opacity-0 hover:opacity-100 focus:opacity-100 group-hover:opacity-100 transition-opacity"
                            type="button"
                            aria-label={$_("tags")}
                            data-title={$_("tags")}
                            onclick={() => tagsEditor?.start()}
                        >
                            <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                                <path d="M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z" />
                            </svg>
                        </button>
                    {/if}
                </div>
            {/if}
        </div>

        <div class="flex flex-wrap items-center gap-2 shrink-0">
            <button
                type="button"
                disabled={likeBusy}
                onclick={toggleSaveTrail}
                class="inline-flex items-center gap-2 rounded-full h-11 px-5 text-sm font-semibold transition-colors cursor-pointer {trailLike
                    ? 'bg-mint text-forest dark:bg-secondary-hover dark:text-primary'
                    : 'bg-sage hover:bg-border text-ink dark:bg-secondary-hover dark:text-content'}"
            >
                <svg class="w-4 h-4" viewBox="0 0 24 24" fill={trailLike ? "currentColor" : "none"} stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <path d="m19 21-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z" />
                </svg>
                <span>{trailLike ? (isEn ? "Saved" : "Salvat") : (isEn ? "Save" : "Salvează")}</span>
            </button>

            <button
                type="button"
                onclick={shareTrail}
                class="inline-flex items-center gap-2 rounded-full bg-sage hover:bg-border text-ink dark:bg-secondary-hover dark:text-content h-11 px-5 text-sm font-semibold transition-colors cursor-pointer"
            >
                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <path d="M4 12v8a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2v-8" />
                    <polyline points="16 6 12 2 8 6" />
                    <line x1="12" y1="2" x2="12" y2="15" />
                </svg>
                <span>{isEn ? "Share" : "Trimite"}</span>
            </button>

            {#if onOpenGroup}
                <button
                    type="button"
                    data-testid="trail-detail-group-btn"
                    onclick={onOpenGroup}
                    class="inline-flex items-center gap-2 rounded-full bg-sage hover:bg-border border border-border dark:bg-secondary-hover dark:border-input-border dark:text-content text-ink h-11 px-4 text-sm font-semibold transition-colors cursor-pointer"
                >
                    {#if $activeGroupSession}
                        <span class="w-2 h-2 rounded-full bg-forest shrink-0" aria-hidden="true"></span>
                    {/if}
                    <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2" />
                        <circle cx="9" cy="7" r="4" />
                        <path d="M22 21v-2a4 4 0 0 0-3-3.87" />
                        <path d="M16 3.13a4 4 0 0 1 0 7.75" />
                    </svg>
                    <span>{$activeGroupSession ? $activeGroupSession.code : (isEn ? "Group" : "Grup")}</span>
                </button>
            {/if}

            <a
                href={navigateHref}
                onclick={onStartNavigate}
                class="inline-flex items-center gap-2 rounded-full bg-forest hover:bg-forest-hover text-white h-11 px-5 text-sm font-bold shadow-sm transition-colors"
            >
                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                    <polygon points="3 11 22 2 13 21 11 13 3 11" />
                </svg>
                <span>{isEn ? "Navigate" : "Navighează"}</span>
            </a>

            {#if $currentUser || trail.gpx}
                <TrailDropdown
                    trails={new Set<Trail>([trail])}
                    onDelete={() => (history.length ? history.back() : goto("/trails"))}
                    onMerge={handleTrailMerge}
                    {mode}
                />
            {/if}
        </div>
    </div>
</section>
