<script lang="ts">
    import { onMount } from "svelte";
    import { locale } from "svelte-i18n";

    interface CrowdBucket {
        hour: number;
        avgHikers: number;
    }

    interface CrowdResponse {
        trailId: string;
        windowDays: number;
        minDevicesFloor: number;
        hours: CrowdBucket[];
    }

    interface Props {
        trailId: string;
    }

    let { trailId }: Props = $props();

    let crowdData = $state<CrowdResponse | null>(null);
    const isEn = $derived(($locale ?? "ro").toLowerCase().startsWith("en"));

    const visibleBars = $derived.by(() => {
        const raw = crowdData?.hours;
        if (!Array.isArray(raw) || raw.length === 0) return [];

        const tzOffsetHours = Math.round(-new Date().getTimezoneOffset() / 60);
        const byLocalHour = new Map<number, number>();
        for (const bucket of raw) {
            if (typeof bucket.hour !== "number" || typeof bucket.avgHikers !== "number") continue;
            const localHour = ((bucket.hour + tzOffsetHours) % 24 + 24) % 24;
            byLocalHour.set(localHour, Math.max(0, bucket.avgHikers));
        }

        const bars: Array<{ hour: number; avgHikers: number }> = [];
        for (let h = 6; h <= 19; h++) {
            bars.push({ hour: h, avgHikers: byLocalHour.get(h) ?? 0 });
        }
        return bars;
    });

    const maxHikers = $derived(
        visibleBars.reduce((mx, b) => (b.avgHikers > mx ? b.avgHikers : mx), 0),
    );

    const hasRealCrowdSignal = $derived(maxHikers > 0);

    const summaryHint = $derived.by(() => {
        if (!hasRealCrowdSignal) return "";
        const peakHours = visibleBars
            .filter((b) => b.avgHikers >= maxHikers * 0.7)
            .map((b) => b.hour);
        const quietHours = visibleBars
            .filter((b) => b.avgHikers <= maxHikers * 0.25)
            .map((b) => b.hour);
        const peakRange =
            peakHours.length > 0
                ? `${peakHours[0]}–${peakHours[peakHours.length - 1] + 1}`
                : "";
        const quietCutoff = quietHours.includes(6) ? (quietHours.find((h) => h >= 7) ?? 7) : 7;

        if (isEn) {
            return peakRange
                ? `Quietest before ${quietCutoff}:00 · Busiest between ${peakRange}.`
                : `Quietest early in the morning.`;
        }
        return peakRange
            ? `Cel mai liniștit: pleci înainte de ${quietCutoff}:00 · Cel mai plin: între ${peakRange}.`
            : `Cel mai liniștit dimineața devreme.`;
    });

    onMount(() => {
        if (!trailId) return;
        void fetch(`/api/v1/live/trail/${encodeURIComponent(trailId)}/crowd`)
            .then((r) => (r.ok ? r.json() : null))
            .then((d) => {
                if (d && Array.isArray((d as CrowdResponse).hours)) {
                    crowdData = d as CrowdResponse;
                }
            })
            .catch(() => {});
    });
</script>

{#if hasRealCrowdSignal}
    <section data-testid="trail-crowd-section" class="space-y-3">
        <div class="flex flex-wrap items-baseline justify-between gap-2">
            <h2 class="text-2xl font-extrabold tracking-[-0.02em] text-ink dark:text-content">
                {isEn ? "When it's busy" : "Când e aglomerat"}
            </h2>
            <span class="text-xs font-medium text-text-muted dark:text-content/65">
                {isEn
                    ? `last ${crowdData?.windowDays ?? 14} days`
                    : `după ture din ultimele ${crowdData?.windowDays ?? 14} zile`}
            </span>
        </div>

        <div class="rounded-2xl bg-sage dark:bg-menu-background border border-border/70 dark:border-input-border p-4 sm:p-5 space-y-3">
            <div class="grid grid-cols-14 gap-1.5 sm:gap-2 items-end h-28 pt-2">
                {#each visibleBars as bar (bar.hour)}
                    {@const ratio = maxHikers > 0 ? bar.avgHikers / maxHikers : 0}
                    {@const heightPct = bar.avgHikers > 0 ? Math.max(18, Math.round(ratio * 100)) : 8}
                    {@const isPeak = ratio >= 0.7}
                    <div class="flex flex-col items-center justify-end h-full gap-1.5">
                        <div
                            class="w-full rounded-t-md transition-all {bar.avgHikers === 0
                                ? 'bg-border dark:bg-input-border'
                                : isPeak
                                  ? 'bg-forest dark:bg-primary'
                                  : 'bg-cabinet/45 dark:bg-primary/45'}"
                            style={`height: ${heightPct}%`}
                            title={`${bar.hour}:00 · ${bar.avgHikers}`}
                        ></div>
                    </div>
                {/each}
            </div>
            <div class="grid grid-cols-14 gap-1.5 sm:gap-2 text-center text-[11px] font-medium text-text-muted dark:text-content/65 tabular-nums">
                {#each visibleBars as bar (bar.hour)}
                    <span>{bar.hour}</span>
                {/each}
            </div>
            {#if summaryHint}
                <p class="text-xs text-text-secondary dark:text-content/75">
                    {summaryHint}
                </p>
            {/if}
        </div>
    </section>
{/if}
