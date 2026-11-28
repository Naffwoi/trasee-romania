<script lang="ts">
    import { page } from "$app/state";
    import type { Trail } from "#lib/models/trail.ts";
    import type { TrailLike } from "#lib/models/trail_like.ts";
    import { theme } from "#lib/stores/theme_store.ts";
    import { currentUser } from "#lib/stores/user_store.ts";
    import { _ } from "svelte-i18n";
    import {
        formatTrailMetricsRow,
        toggleTrailSave,
        trailDetailHref,
        trailDifficultyBadge,
        trailSubtitleLine,
        trailThumbnailInfo,
    } from "./map_card_util";

    interface Props {
        trail: Trail;
        index?: number;
        total?: number;
        ondismiss: () => void;
    }

    let { trail, index = 0, total = 0, ondismiss }: Props = $props();

    const thumb = $derived(trailThumbnailInfo(trail));
    const badge = $derived(trailDifficultyBadge(trail.difficulty, (k) => $_(k)));
    const href = $derived(trailDetailHref(trail));
    const subtitle = $derived(
        trailSubtitleLine(trail, (k, opts) => $_(k, opts), true),
    );
    const metrics = $derived(formatTrailMetricsRow(trail));
    const logoSrc = $derived(
        $theme === "dark" ? "/svgs/logo_mark_dark.svg" : "/svgs/logo_mark_light.svg",
    );

    let savedOverride = $state<Record<string, TrailLike | undefined>>({});
    const currentLike = $derived.by(() => {
        if (trail.id && trail.id in savedOverride) return savedOverride[trail.id];
        return trail.expand?.trail_like_via_trail?.find((l) => l.actor === $currentUser?.actor);
    });
    const isSaved = $derived(Boolean(currentLike));
    let saving = $state(false);

    async function onSaveClick(e: MouseEvent) {
        e.preventDefault();
        e.stopPropagation();
        if (saving || !trail.id) return;
        saving = true;
        try {
            const res = await toggleTrailSave({
                trail,
                userActor: $currentUser?.actor,
                currentPathWithSearch: page.url.pathname + page.url.search,
                existingLike: currentLike,
                t: (k) => $_(k),
            });
            if (res !== null) savedOverride[trail.id] = res;
        } finally {
            saving = false;
        }
    }
</script>

<div class="relative w-[310px] pointer-events-auto" data-testid="map-desktop-trail-popup">
    <article class="rounded-[20px] bg-menu-background text-content border border-input-border/80 shadow-[0_14px_36px_rgba(20,36,32,0.20)] overflow-hidden">
        <div class="relative h-[130px] w-full bg-background overflow-hidden">
            {#if !thumb.url}
                <div class="w-full h-full flex items-center justify-center bg-secondary-hover">
                    <img class="w-12 h-12" src={logoSrc} alt="" />
                </div>
            {:else if thumb.isVideo}
                <!-- svelte-ignore a11y_media_has_caption -->
                <video class="w-full h-full object-cover" autoplay muted loop src={thumb.url}></video>
            {:else}
                <img class="w-full h-full object-cover" src={thumb.url} alt="" />
            {/if}

            {#if badge}
                <span class={`absolute top-2.5 left-2.5 px-2.5 py-0.5 rounded-full text-[11px] font-bold shadow-xs ${badge.classes}`}>
                    {badge.label}
                </span>
            {/if}

            <div class="absolute top-2.5 right-2.5 flex items-center gap-1.5">
                {#if total > 1}
                    <span class="px-2.5 py-0.5 rounded-full bg-ink/85 text-white text-[11px] font-semibold tabular-nums">
                        {$_("map-popup-index", { values: { index: index + 1, total } })}
                    </span>
                {/if}
                <button
                    type="button"
                    onclick={ondismiss}
                    aria-label={$_("close")}
                    class="w-7 h-7 rounded-full bg-menu-background/90 hover:bg-menu-background text-content flex items-center justify-center shadow-xs cursor-pointer"
                >
                    <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M18 6 6 18" />
                        <path d="m6 6 12 12" />
                    </svg>
                </button>
            </div>
        </div>

        <div class="p-4">
            <h3 class="font-extrabold text-[16px] leading-snug text-content line-clamp-2">
                {trail.name}
            </h3>
            {#if subtitle}
                <p class="mt-1 text-[12.5px] text-content/65 truncate">{subtitle}</p>
            {/if}
            <p class="mt-2 text-[13px] font-bold text-content tabular-nums">{metrics}</p>

            <div class="mt-3.5 flex items-center gap-2">
                <a
                    {href}
                    class="flex-1 h-10 rounded-full bg-forest hover:bg-forest-hover text-white text-[13px] font-bold flex items-center justify-center transition-colors"
                >
                    {$_("map-view-trail", { default: "Vezi traseul" })}
                </a>
                <button
                    type="button"
                    onclick={onSaveClick}
                    aria-label={$_("map-save-trail", { default: "Salvează traseul" })}
                    aria-pressed={isSaved}
                    disabled={saving}
                    class={`w-10 h-10 rounded-full border flex items-center justify-center shrink-0 transition-colors cursor-pointer ${
                        isSaved
                            ? "border-forest bg-secondary-hover text-primary"
                            : "border-input-border hover:bg-secondary-hover text-content/80"
                    }`}
                >
                    <svg class="w-4 h-4" viewBox="0 0 24 24" fill={isSaved ? "currentColor" : "none"} stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="m19 21-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z" />
                    </svg>
                </button>
            </div>
        </div>
    </article>
    <div class="w-3.5 h-3.5 bg-menu-background border-r border-b border-input-border/80 rotate-45 mx-auto -mt-2 shadow-sm" aria-hidden="true"></div>
</div>
