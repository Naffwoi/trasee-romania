<script lang="ts">
    import type { Trail } from "#lib/models/trail.ts";
    import { displaySubcategoryLabel } from "#lib/util/category_util.ts";
    import { formatDistance } from "#lib/util/format_util.ts";
    import { sanitizeHTML } from "#lib/util/sanitize_html.ts";
    import { parseTrailDescription } from "#lib/util/trail_description_util.ts";
    import { _, locale } from "svelte-i18n";
    import TrailDetailEditor from "./trail_detail_editor.svelte";

    interface Props {
        trail: Trail;
        canEditTrail?: boolean;
    }

    let { trail = $bindable(), canEditTrail = false }: Props = $props();

    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

    let descriptionEditor: TrailDetailEditor | undefined = $state();
    let editingDescription: boolean = $state(false);
    let fullDescription: boolean = $state(false);

    const parsedDescription = $derived(parseTrailDescription(trail.description));

    const marcajFact = $derived.by(() => {
        if (trail.expand?.subcategory) {
            return displaySubcategoryLabel(trail.expand.subcategory, $locale);
        }
        return parsedDescription.extracted.marcaj ?? "";
    });

    const hasWaterFact = $derived.by(() => {
        if (trail.is_water_gorge) return true;
        return (trail.expand?.tags ?? []).some((t) =>
            /^(ap[aă]|izvor|surs[aă]\s+de\s+ap[aă]|water)/i.test(t.name.trim()),
        );
    });

    const trainFact = $derived.by(() => {
        if (trail.train_accessible && trail.rail_station_name) {
            const dist =
                trail.rail_station_distance_m !== undefined
                    ? ` (${formatDistance(Math.round(trail.rail_station_distance_m))})`
                    : "";
            return `Gara ${trail.rail_station_name}${dist}`;
        }
        return parsedDescription.extracted.accesTren ?? "";
    });
</script>

{#if parsedDescription.cleanText || editingDescription}
    <section data-testid="trail-about-section" class="space-y-4">
        <div class="group flex items-center gap-2">
            <h2 class="text-2xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
                {isEn ? "About this trail" : "Despre traseu"}
            </h2>
            {#if canEditTrail && !editingDescription}
                <button
                    class="btn-icon tooltip opacity-0 hover:opacity-100 focus:opacity-100 group-hover:opacity-100 transition-opacity"
                    type="button"
                    aria-label={$_("description")}
                    data-title={$_("description")}
                    onclick={() => descriptionEditor?.start()}
                >
                    <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                        <path d="M17 3a2.85 2.83 0 1 1 4 4L7.5 20.5 2 22l1.5-5.5Z" />
                    </svg>
                </button>
            {/if}
        </div>

        <TrailDetailEditor
            bind:this={descriptionEditor}
            bind:trail
            field="description"
            bind:editing={editingDescription}
            onSaved={() => (fullDescription = true)}
        />

        {#if !editingDescription && parsedDescription.cleanText}
            {@const longText = parsedDescription.cleanText.length > 420}
            <div class="text-[15px] leading-relaxed text-text-secondary dark:text-content/85">
                {#if longText && !fullDescription}
                    <p class="whitespace-pre-line">
                        {parsedDescription.cleanText.slice(0, 420).trimEnd()}…
                    </p>
                    <button
                        type="button"
                        onclick={() => (fullDescription = true)}
                        class="mt-1.5 text-xs font-bold text-forest dark:text-primary underline cursor-pointer"
                    >
                        {$_("read-more")}
                    </button>
                {:else}
                    <div class="prose dark:prose-invert prose-p:my-2 max-w-none text-text-secondary dark:text-content/85">
                        {@html sanitizeHTML(parsedDescription.cleanHtml)}
                    </div>
                {/if}
            </div>

            {#if marcajFact || hasWaterFact || trainFact}
                <ul class="space-y-3 pt-1">
                    {#if marcajFact}
                        <li class="flex items-center gap-3 text-sm text-ink dark:text-content">
                            <span class="w-9 h-9 rounded-full bg-sage dark:bg-secondary-hover text-forest dark:text-primary flex items-center justify-center shrink-0">
                                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                                    <path d="M4 15s1-1 4-1 5 2 8 2 4-1 4-1V3s-1 1-4 1-5-2-8-2-4 1-4 1z" />
                                    <line x1="4" y1="22" x2="4" y2="15" />
                                </svg>
                            </span>
                            <span>
                                {isEn ? "Trail blaze" : "Marcaj"}: {marcajFact}
                            </span>
                        </li>
                    {/if}
                    {#if hasWaterFact}
                        <li class="flex items-center gap-3 text-sm text-ink dark:text-content">
                            <span class="w-9 h-9 rounded-full bg-sage dark:bg-secondary-hover text-forest dark:text-primary flex items-center justify-center shrink-0">
                                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                                    <path d="M12 2.69l5.66 5.66a8 8 0 1 1-11.31 0z" />
                                </svg>
                            </span>
                            <span>
                                {isEn ? "Water along the route" : "Apă pe traseu"}
                            </span>
                        </li>
                    {/if}
                    {#if trainFact}
                        <li class="flex items-center gap-3 text-sm text-ink dark:text-content">
                            <span class="w-9 h-9 rounded-full bg-sage dark:bg-secondary-hover text-forest dark:text-primary flex items-center justify-center shrink-0">
                                <svg class="w-4 h-4" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                                    <rect x="4" y="3" width="16" height="16" rx="2" />
                                    <path d="M4 11h16M12 3v8m-4 8-2 3m10-3 2 3M8 15h.01M16 15h.01" />
                                </svg>
                            </span>
                            <span class="tabular-nums">
                                {isEn ? "By train" : "Cu trenul"}: {trainFact}
                            </span>
                        </li>
                    {/if}
                </ul>
            {/if}
        {/if}
    </section>
{/if}
