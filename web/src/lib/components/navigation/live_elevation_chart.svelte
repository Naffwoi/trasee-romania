<script lang="ts">
    import { createElevationCanvasRenderer } from "#lib/components/navigation/live_elevation_canvas.ts";
    import type {
        ChartGroupPin,
        ChartReportPin,
    } from "#lib/components/navigation/live_elevation_math.ts";
    import type { GroupMemberDto, TrailReportDto } from "#lib/live/live_client.ts";
    import type {
        NavTrackPoint,
        OffTrailRerouteResult,
        TrailSolarForecast,
    } from "#lib/navigation/index.ts";
    import type { DirectRescueRouteResult } from "#lib/navigation/off_trail_router.ts";
    import { theme } from "#lib/stores/theme_store.ts";
    import { _ } from "svelte-i18n";

    interface Props {
        points: NavTrackPoint[];
        alongTrackMeters: number;
        reroute: OffTrailRerouteResult | null;
        rescueRoute: DirectRescueRouteResult | null;
        reports: TrailReportDto[];
        groupMembers: GroupMemberDto[];
        solarForecast: TrailSolarForecast | null;
        reversed: boolean;
        chartZoom: "2km" | "full";
        expanded: boolean;
        currentEleM: number;
    }

    let {
        points,
        alongTrackMeters,
        reroute,
        rescueRoute,
        reports,
        groupMembers,
        solarForecast,
        reversed,
        chartZoom,
        expanded,
        currentEleM,
    }: Props = $props();

    let canvasEl = $state<HTMLCanvasElement | null>(null);
    let chartWrapEl = $state<HTMLDivElement | null>(null);
    let canvasSize = $state({ width: 340, height: 120 });
    let markerOverlay = $state<{ x: number; y: number; visible: boolean }>({
        x: 0,
        y: 0,
        visible: false,
    });
    let reportPinsOverlay = $state<ChartReportPin[]>([]);
    let rescueTargetOverlay = $state<{ x: number; y: number; visible: boolean }>({
        x: 0,
        y: 0,
        visible: false,
    });
    let groupPinsOverlay = $state<ChartGroupPin[]>([]);

    const renderCanvas = createElevationCanvasRenderer();

    $effect(() => {
        if (!chartWrapEl) return;
        const el = chartWrapEl;
        const update = () => {
            const rect = el.getBoundingClientRect();
            const width = Math.max(200, Math.round(rect.width));
            const height = Math.max(96, Math.round(rect.height));
            if (width !== canvasSize.width || height !== canvasSize.height) {
                canvasSize = { width, height };
            }
        };
        update();
        if (typeof ResizeObserver !== "undefined") {
            const observer = new ResizeObserver(update);
            observer.observe(el);
            return () => observer.disconnect();
        }
    });

    $effect(() => {
        const activeRescue = rescueRoute;
        const rescueActive = Boolean(activeRescue && activeRescue.points.length >= 2);
        const pts: NavTrackPoint[] =
            rescueActive && activeRescue ? activeRescue.points : points;
        const nextOverlays = renderCanvas({
            canvas: canvasEl,
            pts,
            alongM: rescueActive ? 0 : alongTrackMeters,
            rescueActive,
            activeReroute: rescueActive ? null : reroute,
            activeReports: reports,
            activeGroupMembers: groupMembers,
            solarForecast,
            isRev: reversed,
            zoom: chartZoom,
            width: canvasSize.width,
            height: canvasSize.height,
            isDark: $theme === "dark",
            expanded,
            curEle: currentEleM,
        });
        if (nextOverlays) {
            markerOverlay = nextOverlays.markerOverlay;
            reportPinsOverlay = nextOverlays.reportPinsOverlay;
            groupPinsOverlay = nextOverlays.groupPinsOverlay;
            rescueTargetOverlay = nextOverlays.rescueTargetOverlay;
        }
    });
</script>

<!-- High-DPI Split Elevation Canvas + Pulsing Marker + Report Icons -->
<div
    bind:this={chartWrapEl}
    class="relative w-full h-[120px] select-none overflow-hidden rounded-xl bg-content/[0.03]"
>
    <canvas
        bind:this={canvasEl}
        data-testid="live-elevation-canvas"
        class="block w-full h-full"
    ></canvas>

    {#each reportPinsOverlay as pin (pin.id)}
        <div
            data-testid="elevation-report-icon"
            title={pin.label}
            class="pointer-events-none absolute -translate-x-1/2 -translate-y-1/2 w-5 h-5 rounded-full flex items-center justify-center text-[11px] shadow-sm border border-white"
            style={`left: ${pin.x}px; top: ${pin.y}px; background: ${pin.color};`}
        >
            {pin.emoji}
        </div>
    {/each}

    {#each groupPinsOverlay as pin (pin.memberId)}
        <div
            data-testid="elevation-group-member"
            data-member-id={pin.memberId}
            title={pin.label}
            class="pointer-events-none absolute -translate-x-1/2 -translate-y-1/2 w-5 h-5 rounded-full flex items-center justify-center text-[9.5px] font-extrabold text-white leading-none shadow-sm"
            style={`left: ${pin.x}px; top: ${pin.y}px; background: ${pin.color}; border: 1.5px solid #ffffff;`}
        >
            {pin.initials}
        </div>
    {/each}

    {#if rescueTargetOverlay.visible}
        <div
            data-testid="elevation-sos-target"
            title="Persoană în dificultate (SOS)"
            class="pointer-events-none absolute -translate-x-1/2 -translate-y-1/2 px-1.5 py-0.5 rounded-full bg-sos text-white text-[10px] font-extrabold shadow border border-white"
            style={`left: ${rescueTargetOverlay.x}px; top: ${rescueTargetOverlay.y}px;`}
        >
            SOS
        </div>
    {/if}

    {#if markerOverlay.visible}
        <div
            data-testid="elevation-you-are-here"
            aria-label={$_("nav-you-are-here", { default: "You are here" })}
            title={$_("nav-you-are-here", { default: "You are here" })}
            class="pointer-events-none absolute -translate-x-1/2 -translate-y-1/2"
            style="left: {markerOverlay.x}px; top: {markerOverlay.y}px;"
        >
            <span
                class="block w-4 h-4 rounded-full bg-forest/35 animate-ping"
            ></span>
        </div>
    {/if}
</div>
