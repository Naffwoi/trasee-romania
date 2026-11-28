<script lang="ts">
    import ActiveHikersBadge from "#lib/components/trail/active_hikers_badge.svelte";
    import LiveElevationChart from "#lib/components/navigation/live_elevation_chart.svelte";
    import { formatDuration } from "#lib/components/navigation/live_elevation_math.ts";
    import type { GroupMemberDto, TrailReportDto } from "#lib/live/live_client.ts";
    import type {
        EtaSnapshot,
        NavTrackPoint,
        OffTrailRerouteResult,
        TrailSolarForecast,
    } from "#lib/navigation/index.ts";
    import type { DirectRescueRouteResult } from "#lib/navigation/off_trail_router.ts";
    import { formatClock24h, formatDistance, formatElevation } from "#lib/util/format_util.ts";
    import { _ } from "svelte-i18n";

    interface Props {
        points: NavTrackPoint[];
        alongTrackMeters: number;
        eta: EtaSnapshot | null;
        reroute: OffTrailRerouteResult | null;
        rescueRoute: DirectRescueRouteResult | null;
        reports: TrailReportDto[];
        groupMembers: GroupMemberDto[];
        solarForecast: TrailSolarForecast | null;
        reversed: boolean;
        expanded: boolean;
        isRescueMode: boolean;
        currentEleM: number;
        currentGradePct: number;
        gradeSign: string;
        remainingSeconds: number | null;
        remainingAscentM: number;
        activeHikersCount: number | null;
        onReverse?: () => void;
    }

    let {
        points,
        alongTrackMeters,
        eta,
        reroute,
        rescueRoute,
        reports,
        groupMembers,
        solarForecast,
        reversed,
        expanded,
        isRescueMode,
        currentEleM,
        currentGradePct,
        gradeSign,
        remainingSeconds,
        remainingAscentM,
        activeHikersCount,
        onReverse,
    }: Props = $props();

    let chartZoom = $state<"2km" | "full">("2km");
</script>

<div class="px-4 pb-3.5 pt-2.5 border-t border-border/70 dark:border-input-border/40 space-y-2.5">
    <!-- Extra trip metrics + reverse direction -->
    <div class="flex flex-wrap items-center justify-between gap-2">
        <div
            data-testid="nav-remaining-summary"
            class="flex flex-wrap items-center gap-1.5 text-xs font-semibold text-text-secondary dark:text-content/80 tabular-nums"
        >
            <span data-testid="nav-remaining-duration">
                {formatDuration(remainingSeconds)}
            </span>
            <span aria-hidden="true">·</span>
            <span data-testid="nav-remaining-climb">
                +{formatElevation(Math.max(0, Math.round(remainingAscentM)))}
            </span>
            {#if (activeHikersCount ?? 0) > 0}
                <span aria-hidden="true">·</span>
                <ActiveHikersBadge count={activeHikersCount} compact={true} />
            {/if}
        </div>

        <button
            type="button"
            data-testid="nav-reverse-btn"
            onclick={() => onReverse?.()}
            aria-pressed={reversed}
            class={`px-3 py-1 rounded-full text-xs font-semibold inline-flex items-center gap-1.5 cursor-pointer transition-colors ${
                reversed
                    ? "bg-ink text-white dark:bg-background-inverse dark:text-content-inverse"
                    : "bg-sage text-ink hover:bg-mint dark:bg-secondary-hover dark:text-content"
            }`}
        >
            <svg class="w-3.5 h-3.5" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <path d="m16 3 4 4-4 4" />
                <path d="M20 7H4" />
                <path d="m8 21-4-4 4-4" />
                <path d="M4 17h16" />
            </svg>
            <span>{$_("nav-reverse-direction", { default: "Inversează direcția" })}</span>
        </button>
    </div>

    <!-- Live Altitude, Grade, Next Peak & Chart Zoom Controls -->
    <div class="flex flex-wrap items-center justify-between gap-1.5">
        <div class="flex flex-wrap items-center gap-1.5 min-w-0">
            <span
                data-testid="nav-live-ele-grade"
                class="inline-flex items-center gap-1.5 rounded-full bg-sage dark:bg-content/[0.07] text-ink dark:text-content px-2.5 py-0.5 text-xs font-bold tabular-nums"
            >
                <span>
                    {formatElevation(Math.round(currentEleM))} · {gradeSign}{currentGradePct.toFixed(0)}%
                </span>
            </span>

            {#if isRescueMode && rescueRoute}
                <span
                    data-testid="nav-rescue-profile-badge"
                    class="inline-flex items-center gap-1 rounded-full bg-danger-bg text-danger-text px-2.5 py-0.5 text-[11px] font-bold tabular-nums"
                >
                    <span>Urcare până la victimă: +{Math.round(rescueRoute.ascentM)} m</span>
                </span>
            {:else if eta?.nextPeak}
                <span
                    data-testid="nav-next-peak-badge"
                    class="inline-flex items-center gap-1 rounded-full bg-sage dark:bg-content/[0.07] text-text-secondary dark:text-content/85 px-2.5 py-0.5 text-[11px] font-semibold tabular-nums"
                >
                    <span>
                        {$_("nav-next-peak", { default: "Următorul vârf" })}:
                        {formatElevation(Math.round(eta.nextPeak.ele))}
                        ({formatDistance(Math.round(eta.nextPeak.distanceAheadM), { compact: true })})
                    </span>
                </span>
            {/if}
            {#if solarForecast && solarForecast.status !== "daylight_safe"}
                <span
                    data-testid="nav-ridge-sunset-badge"
                    class="inline-flex items-center gap-1 rounded-full bg-danger-bg text-danger-text px-2.5 py-0.5 text-[11px] font-bold tabular-nums"
                >
                    <span>
                        {solarForecast.status === "ridge_shade"
                            ? `Umbră în vale de la ${formatClock24h(new Date(solarForecast.ridgeShadeTimeMs ?? Date.now()))}`
                            : `Frontală necesară · apus creastă ${formatClock24h(new Date(solarForecast.finishRidgeSunset.ridgeSunsetMs ?? Date.now()))}`}
                    </span>
                </span>
            {/if}
        </div>

        {#if !isRescueMode}
            <div class="inline-flex rounded-full bg-sage dark:bg-content/[0.07] p-0.5 shrink-0">
                <button
                    type="button"
                    data-testid="chart-zoom-2km"
                    aria-pressed={chartZoom === "2km"}
                    onclick={() => (chartZoom = "2km")}
                    class={`px-2.5 py-0.5 rounded-full text-[11px] font-semibold cursor-pointer transition-colors ${
                        chartZoom === "2km"
                            ? "bg-menu-background text-ink dark:text-content shadow-sm"
                            : "text-text-muted dark:text-content/65 hover:text-content"
                    }`}
                >
                    {$_("nav-next-2km", { default: "Următorii 2 km" })}
                </button>
                <button
                    type="button"
                    data-testid="chart-zoom-full"
                    aria-pressed={chartZoom === "full"}
                    onclick={() => (chartZoom = "full")}
                    class={`px-2.5 py-0.5 rounded-full text-[11px] font-semibold cursor-pointer transition-colors ${
                        chartZoom === "full"
                            ? "bg-menu-background text-ink dark:text-content shadow-sm"
                            : "text-text-muted dark:text-content/65 hover:text-content"
                    }`}
                >
                    {$_("nav-full-trail", { default: "Tot traseul" })}
                </button>
            </div>
        {/if}
    </div>

    <LiveElevationChart
        {points}
        {alongTrackMeters}
        {reroute}
        {rescueRoute}
        {reports}
        {groupMembers}
        {solarForecast}
        {reversed}
        {chartZoom}
        {expanded}
        {currentEleM}
    />
</div>
