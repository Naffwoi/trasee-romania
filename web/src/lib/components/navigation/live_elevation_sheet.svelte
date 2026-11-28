<script lang="ts">
    import LiveElevationDetails from "#lib/components/navigation/live_elevation_details.svelte";
    import {
        formatDuration,
        interpolateElevationAt,
    } from "#lib/components/navigation/live_elevation_math.ts";
    import type { GroupMemberDto, TrailReportDto } from "#lib/live/live_client.ts";
    import {
        getSunTimes,
        type EtaSnapshot,
        type NavTrackPoint,
        type OffTrailRerouteResult,
        type TrailSolarForecast,
    } from "#lib/navigation/index.ts";
    import type { DirectRescueRouteResult } from "#lib/navigation/off_trail_router.ts";
    import { formatClock24h, formatDistance } from "#lib/util/format_util.ts";
    import { _ } from "svelte-i18n";

    interface Props {
        points: NavTrackPoint[];
        alongTrackMeters: number;
        eta: EtaSnapshot | null;
        reroute: OffTrailRerouteResult | null;
        rescueRoute?: DirectRescueRouteResult | null;
        reports?: TrailReportDto[];
        activeHikersCount?: number | null;
        userEle?: number | null;
        paused: boolean;
        reversed: boolean;
        expanded?: boolean;
        onTogglePause?: () => void;
        onReverse?: () => void;
        onExit?: () => void;
        offTrailMode?: "min-climb" | "shortest-safe";
        onOffTrailModeChange?: (mode: "min-climb" | "shortest-safe") => void;
        signalState?: "good" | "cooperative" | "degraded" | "coasting";
        effectiveAccuracyM?: number | null;
        isFarPreview?: boolean;
        farFromTrailDistanceM?: number | null;
        accessRouteActive?: boolean;
        onRequestAccessRoute?: () => void;
        groupMembers?: GroupMemberDto[];
        solarForecast?: TrailSolarForecast | null;
    }

    let {
        points,
        alongTrackMeters,
        eta,
        reroute,
        rescueRoute = null,
        reports = [],
        activeHikersCount = null,
        userEle = null,
        paused,
        reversed,
        expanded = $bindable(false),
        onTogglePause,
        onReverse,
        onExit,
        offTrailMode = "min-climb",
        onOffTrailModeChange,
        signalState = "good",
        effectiveAccuracyM = null,
        isFarPreview = false,
        farFromTrailDistanceM = null,
        accessRouteActive = false,
        onRequestAccessRoute,
        groupMembers = [],
        solarForecast = null,
    }: Props = $props();

    let confirmingExit = $state(false);

    export { formatDuration };

    const isRescueMode = $derived(
        Boolean(rescueRoute && rescueRoute.points.length >= 2),
    );

    const totalDistanceM = $derived(
        points.length > 0 ? points[points.length - 1].distanceM : 0,
    );

    const remainingDistanceM = $derived(
        isRescueMode && rescueRoute
            ? rescueRoute.distanceM
            : (eta?.remainingDistanceM ?? Math.max(0, totalDistanceM - alongTrackMeters)),
    );
    const remainingSeconds = $derived(
        isRescueMode && rescueRoute
            ? rescueRoute.estimatedSeconds
            : (eta?.remainingSeconds ?? null),
    );
    const arrivalTime = $derived.by(() => {
        if (isRescueMode && rescueRoute) {
            return formatClock24h(new Date(Date.now() + rescueRoute.estimatedSeconds * 1000));
        }
        return eta?.arrivalTimeFormatted ?? "--:--";
    });
    const sunsetTime = $derived.by(() => {
        const ridgeMs = solarForecast?.finishRidgeSunset?.ridgeSunsetMs;
        if (ridgeMs && Number.isFinite(ridgeMs)) {
            return formatClock24h(new Date(ridgeMs));
        }
        const refPt = points.length > 0 ? points[points.length - 1] : null;
        if (refPt) {
            const times = getSunTimes(new Date(), refPt.lat, refPt.lon);
            if (times.sunset && Number.isFinite(times.sunset.getTime())) {
                return formatClock24h(times.sunset);
            }
        }
        return "--:--";
    });
    const remainingAscentM = $derived(
        isRescueMode && rescueRoute
            ? rescueRoute.ascentM
            : (eta?.remainingAscentM ?? 0),
    );
    const currentEleM = $derived(
        userEle !== null && Number.isFinite(userEle)
            ? userEle
            : (eta?.currentEleM ?? interpolateElevationAt(points, alongTrackMeters)),
    );
    const currentGradePct = $derived(
        isRescueMode && rescueRoute && rescueRoute.points.length > 0
            ? rescueRoute.points[0].gradePct
            : (eta?.currentGradePct ?? 0),
    );
    const gradeSign = $derived(currentGradePct >= 0.5 ? "+" : "");

    const showOffTrailStrip = $derived(reroute !== null && !isRescueMode);
    const showFarPreviewStrip = $derived(
        !showOffTrailStrip && isFarPreview && !isRescueMode,
    );
    const gpsStatusLabel = $derived.by(() => {
        if (signalState === "coasting" || signalState === "degraded") {
            return "GPS slab · estimat după ritm";
        }
        if (signalState === "cooperative") {
            return effectiveAccuracyM !== null &&
                Number.isFinite(effectiveAccuracyM) &&
                effectiveAccuracyM > 0
                ? `GPS grup · ±${Math.max(1, Math.round(effectiveAccuracyM))} m`
                : "GPS grup";
        }
        return null;
    });
    const hasContextStrip = $derived(
        showOffTrailStrip || showFarPreviewStrip || gpsStatusLabel !== null,
    );
</script>

<section
    data-testid="live-elevation-sheet"
    aria-label={$_("elevation-profile", { default: "Elevation profile" })}
    style="padding-bottom: calc(0.75rem + env(safe-area-inset-bottom, 0px));"
    class="bg-menu-background text-content rounded-t-[28px] shadow-[0_-8px_32px_rgba(20,36,32,0.16)] border-t border-border dark:border-input-border pointer-events-auto"
>
    <div class="pt-2.5 pb-1 flex justify-center">
        <span class="w-10 h-1 rounded-full bg-border-strong dark:bg-content/20" aria-hidden="true"></span>
    </div>

    {#if confirmingExit}
        <div
            data-testid="nav-exit-confirm-bar"
            class="px-4 py-3 bg-danger-bg border-b border-sos/20 flex items-center justify-between gap-3"
        >
            <span class="text-sm font-semibold text-danger-text">
                {$_("nav-exit-confirm", { default: "Închei navigarea pe traseu?" })}
            </span>
            <div class="flex items-center gap-2 shrink-0">
                <button
                    type="button"
                    onclick={() => (confirmingExit = false)}
                    class="px-3.5 py-1.5 rounded-full text-xs font-semibold bg-menu-background text-ink cursor-pointer"
                >
                    {$_("cancel", { default: "Anulează" })}
                </button>
                <button
                    type="button"
                    data-testid="nav-confirm-exit-btn"
                    onclick={() => {
                        confirmingExit = false;
                        onExit?.();
                    }}
                    class="px-3.5 py-1.5 rounded-full text-xs font-semibold bg-sos hover:bg-sos/90 text-white cursor-pointer"
                >
                    {$_("nav-finish", { default: "Termină" })}
                </button>
            </div>
        </div>
    {/if}

    <!-- Subtle Context Strip (Off-Trail Mode Toggle / Far Preview / GPS Fusion Status) -->
    {#if hasContextStrip}
        <div
            class="px-4 py-1.5 border-b border-border/60 dark:border-input-border/40 bg-sage/60 dark:bg-content/[0.03] flex flex-wrap items-center justify-between gap-2"
        >
            {#if showOffTrailStrip && reroute !== null}
                <div class="flex items-center gap-2 min-w-0">
                    <span class="w-2 h-2 rounded-full bg-sos shrink-0" aria-hidden="true"></span>
                    <span class="text-xs font-semibold text-ink dark:text-content/85 tabular-nums truncate">
                        Abatere · +{Math.round(reroute.ascentM)} m
                    </span>
                </div>

                <div class="flex items-center gap-1.5 flex-wrap">
                    {#if gpsStatusLabel !== null}
                        <span
                            data-testid="nav-gps-status-pill"
                            class="inline-flex items-center rounded-full bg-menu-background text-text-secondary dark:text-content/75 px-2 py-0.5 text-[11px] font-semibold tabular-nums"
                        >
                            {gpsStatusLabel}
                        </span>
                    {/if}
                    <div class="inline-flex rounded-full bg-menu-background p-0.5 shrink-0">
                        <button
                            type="button"
                            data-testid="offtrail-mode-min-climb"
                            aria-pressed={offTrailMode === "min-climb"}
                            onclick={() => onOffTrailModeChange?.("min-climb")}
                            class={`px-2.5 py-0.5 rounded-full text-[11px] font-semibold cursor-pointer transition-colors ${
                                offTrailMode === "min-climb"
                                    ? "bg-ink text-white shadow-sm"
                                    : "text-text-muted hover:text-content"
                            }`}
                        >
                            {$_("nav-min-climb", { default: "Urcare minimă" })}
                        </button>
                        <button
                            type="button"
                            data-testid="offtrail-mode-shortest-safe"
                            aria-pressed={offTrailMode === "shortest-safe"}
                            onclick={() => onOffTrailModeChange?.("shortest-safe")}
                            class={`px-2.5 py-0.5 rounded-full text-[11px] font-semibold cursor-pointer transition-colors ${
                                offTrailMode === "shortest-safe"
                                    ? "bg-ink text-white shadow-sm"
                                    : "text-text-muted hover:text-content"
                            }`}
                        >
                            {$_("nav-shortest-path", { default: "Drum scurt" })}
                        </button>
                    </div>
                </div>
            {:else if showFarPreviewStrip}
                <div
                    data-testid="nav-far-preview-strip"
                    class="flex flex-1 flex-wrap items-center justify-between gap-2 min-w-0"
                >
                    <span class="text-xs font-medium text-text-secondary dark:text-content/80 tabular-nums">
                        La {farFromTrailDistanceM !== null && Number.isFinite(farFromTrailDistanceM)
                            ? formatDistance(Math.max(0, Math.round(farFromTrailDistanceM)), {
                                  compact: true,
                              })
                            : "distanță"} de start · Mod previzualizare
                    </span>

                    <div class="flex items-center gap-1.5 shrink-0">
                        {#if gpsStatusLabel !== null}
                            <span
                                data-testid="nav-gps-status-pill"
                                class="inline-flex items-center rounded-full bg-menu-background text-text-secondary dark:text-content/75 px-2 py-0.5 text-[11px] font-semibold tabular-nums"
                            >
                                {gpsStatusLabel}
                            </span>
                        {/if}
                        <button
                            type="button"
                            data-testid="nav-access-route-btn"
                            onclick={() => onRequestAccessRoute?.()}
                            class={`px-2.5 py-1 rounded-full text-[11px] font-bold cursor-pointer transition-colors ${
                                accessRouteActive
                                    ? "bg-mint text-forest"
                                    : "bg-ink text-white hover:bg-ink/90"
                            }`}
                        >
                            {accessRouteActive ? "Ascunde ruta de acces" : "Rută de acces"}
                        </button>
                    </div>
                </div>
            {:else if gpsStatusLabel !== null}
                <span
                    data-testid="nav-gps-status-pill"
                    class="inline-flex items-center rounded-full bg-menu-background text-text-secondary dark:text-content/75 px-2.5 py-0.5 text-[11px] font-semibold tabular-nums"
                >
                    {gpsStatusLabel}
                </span>
            {/if}
        </div>
    {/if}

    <!-- Simplified 3-Stat Bottom Sheet (W09NavigareWeb canvas) -->
    <div class="px-4 pt-2 pb-1 space-y-3">
        <div class="flex items-start justify-between gap-2">
            <div class="grid grid-cols-3 gap-3 flex-1 min-w-0">
                <div>
                    <div
                        data-testid="nav-remaining-distance"
                        class={`text-[24px] sm:text-[28px] font-extrabold tracking-[-0.02em] leading-none tabular-nums ${
                            isRescueMode ? "text-sos dark:text-record" : "text-ink dark:text-content"
                        }`}
                    >
                        {formatDistance(Math.max(0, Math.round(remainingDistanceM)), { compact: true })}
                    </div>
                    <div class="text-xs text-text-muted dark:text-content/70 mt-1">
                        {isRescueMode ? "salvare" : $_("nav-stat-remaining", { default: "rămași" })}
                    </div>
                </div>

                <div>
                    <div
                        data-testid="nav-arrival-time"
                        class="text-[24px] sm:text-[28px] font-extrabold tracking-[-0.02em] leading-none text-ink dark:text-content tabular-nums"
                    >
                        {arrivalTime}
                    </div>
                    <div class="text-xs text-text-muted dark:text-content/70 mt-1">
                        {$_("nav-stat-arrival", { default: "sosire" })}
                    </div>
                </div>

                <div>
                    <div
                        data-testid="nav-sunset-time"
                        class="text-[24px] sm:text-[28px] font-extrabold tracking-[-0.02em] leading-none text-ink dark:text-content tabular-nums"
                    >
                        {sunsetTime}
                    </div>
                    <div class="text-xs text-text-muted dark:text-content/70 mt-1">
                        {$_("nav-stat-sunset", { default: "apus" })}
                    </div>
                </div>
            </div>

            <button
                type="button"
                data-testid="nav-expand-chart-btn"
                aria-expanded={expanded}
                aria-label={expanded
                    ? $_("nav-collapse-chart", { default: "Ascunde profilul altitudinal" })
                    : $_("nav-expand-chart", { default: "Afișează profilul altitudinal" })}
                onclick={() => (expanded = !expanded)}
                class="px-2.5 py-1.5 rounded-full bg-sage hover:bg-mint dark:bg-secondary-hover text-xs font-semibold text-text-secondary dark:text-content inline-flex items-center gap-1 shrink-0 cursor-pointer transition-colors"
            >
                <span>{$_("nav-details", { default: "Detalii" })}</span>
                <svg
                    class={`w-3.5 h-3.5 transition-transform ${expanded ? "rotate-180" : ""}`}
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    stroke-width="2.2"
                    stroke-linecap="round"
                    stroke-linejoin="round"
                    aria-hidden="true"
                >
                    <path d="m6 9 6 6 6-6" />
                </svg>
            </button>
        </div>

        <!-- Wake-lock note -->
        <div class="rounded-2xl bg-sage dark:bg-secondary-hover px-3.5 py-2.5 flex items-center gap-2.5 text-xs text-text-secondary dark:text-content/85 leading-snug">
            <svg class="w-4 h-4 text-forest dark:text-primary shrink-0" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">
                <rect width="14" height="20" x="5" y="2" rx="2" ry="2" />
                <path d="M12 18h.01" />
            </svg>
            <p>
                {$_("nav-wake-lock-note", {
                    default: "Ține ecranul pornit. În browser, navigarea se oprește când închizi pagina.",
                })}
            </p>
        </div>

        <!-- Primary Action Pills: Pauză + Termină -->
        <div class="grid grid-cols-2 gap-3 pt-0.5">
            <button
                type="button"
                data-testid="nav-pause-btn"
                onclick={() => onTogglePause?.()}
                class={`h-12 rounded-full font-bold text-sm flex items-center justify-center gap-2 cursor-pointer transition-colors ${
                    paused
                        ? "bg-forest hover:bg-forest-hover text-white"
                        : "bg-sage hover:bg-mint text-ink dark:bg-secondary-hover dark:text-content"
                }`}
            >
                {paused
                    ? $_("nav-resume", { default: "Continuă" })
                    : $_("nav-pause", { default: "Pauză" })}
            </button>

            <button
                type="button"
                data-testid="nav-exit-btn"
                onclick={() => (confirmingExit = true)}
                class="h-12 rounded-full bg-ink hover:bg-ink/90 text-white dark:bg-background-inverse dark:text-content-inverse font-bold text-sm flex items-center justify-center cursor-pointer transition-colors"
            >
                {$_("nav-finish", { default: "Termină" })}
            </button>
        </div>
    </div>

    {#if expanded}
        <LiveElevationDetails
            {points}
            {alongTrackMeters}
            {eta}
            {reroute}
            {rescueRoute}
            {reports}
            {groupMembers}
            {solarForecast}
            {reversed}
            {expanded}
            {isRescueMode}
            {currentEleM}
            {currentGradePct}
            {gradeSign}
            {remainingSeconds}
            {remainingAscentM}
            {activeHikersCount}
            {onReverse}
        />
    {/if}
</section>
