<script lang="ts">
    import { browser } from "$app/env";
    import { goto } from "$app/navigation";
    import { page } from "$app/state";
    import MetaTags from "#lib/components/base/meta_tags.svelte";
    import LiveElevationSheet from "#lib/components/navigation/live_elevation_sheet.svelte";
    import NavOverlaysHud from "#lib/components/navigation/nav_overlays_hud.svelte";
    import NavigationTopBanner from "#lib/components/navigation/navigation_top_banner.svelte";
    import OpenInAppBanner from "#lib/components/navigation/open_in_app_banner.svelte";
    import SosModalAndBanner from "#lib/components/navigation/sos_modal_and_banner.svelte";
    import WazeNearbyPrompt from "#lib/components/navigation/waze_nearby_prompt.svelte";
    import WazeReportSheet from "#lib/components/navigation/waze_report_sheet.svelte";
    import {
        createSosModalAttemptTracker,
        resolveOwnSos,
        runWithBusyFlag,
        sendSosWithAttempt,
        type BusyFlag,
    } from "#lib/emergency/sos_actions.ts";
    import {
        createReport,
        mergeReportIntoList,
        mergeSosIntoList,
        respondToSos,
        triggerSos,
        updateSos,
        type SosAlertDto,
        type SosReason,
        type TrailReportCategory,
    } from "#lib/live/live_client.ts";
    import type { Trail } from "#lib/models/trail.ts";
    import { BreadcrumbBuffer } from "#lib/navigation/breadcrumb_buffer.ts";
    import { DemTileGrid } from "#lib/navigation/dem_tile_grid.ts";
    import {
        computeTrailSolarForecast,
        haversineMeters,
        OfflinePeakFinder,
        type NavTrackPoint,
    } from "#lib/navigation/index.ts";
    import { createNavGpsController } from "#lib/navigation/nav_gps_controller.ts";
    import { createNavLiveController } from "#lib/navigation/nav_live_controller.ts";
    import { createNavMapController } from "#lib/navigation/nav_map_controller.ts";
    import { mountNavRuntime } from "#lib/navigation/nav_map_setup.ts";
    import {
        clearPersistedNavSession,
        computeManeuverState,
        createInitialNavState,
        createNavViewActions,
        selectNearbyPromptCandidate,
        selectNearbySos,
    } from "#lib/navigation/nav_session_util.ts";
    import type { AccuracyLayer } from "#lib/vendor/maplibre-user-location/accuracy-layer.ts";
    import type { CompassSensor } from "#lib/vendor/maplibre-user-location/compass-sensor.ts";
    import type { LocationPuckMarker } from "#lib/vendor/maplibre-user-location/location-puck-marker.ts";
    import "maplibre-gl/dist/maplibre-gl.css";
    import { onDestroy, onMount, untrack } from "svelte";
    import { _, locale } from "svelte-i18n";

    interface Props {
        data: {
            trail: Trail;
        };
    }

    let { data }: Props = $props();
    const trail = $derived(data.trail);

    const trailWaypoints = $derived(
        (trail.expand?.waypoints_via_trail ?? []).map((w) => ({
            lat: w.lat,
            lon: w.lon,
            name: w.name,
        })),
    );

    const isCycling = $derived.by(() => {
        const cat = (trail.expand?.category?.name ?? trail.category ?? "").toLowerCase();
        return cat.includes("bik") || cat.includes("cycl") || cat.includes("mtb");
    });

    const nav = $state(createInitialNavState());
    let appBannerDismissed = $state(false);
    let liveBusy = $state(false);
    let sosBusy = $state(false);
    const sosAttemptTracker = createSosModalAttemptTracker();
    const sosBusyFlag: BusyFlag = {
        get: () => sosBusy,
        set: (busy) => (sosBusy = busy),
    };

    let mapContainer = $state<HTMLDivElement | undefined>();
    let topBannerWrapEl = $state<HTMLDivElement | null>(null);
    let topBannerHeight = $state(0);
    let bottomSheetWrapEl = $state<HTMLDivElement | null>(null);
    let bottomBarHeight = $state(0);

    const demTileGrid = new DemTileGrid();
    const peakFinder = new OfflinePeakFinder();
    const breadcrumbBuffer = new BreadcrumbBuffer();
    const mapController = createNavMapController(breadcrumbBuffer);

    let cachedBasePoints: NavTrackPoint[] = [];
    let compassSensor: CompassSensor | null = null;
    let locationPuck: LocationPuckMarker | null = null;
    let accuracyLayer: AccuracyLayer | null = null;
    let heartbeatTimer: ReturnType<typeof setInterval> | null = null;
    let coastingTimer: ReturnType<typeof setInterval> | null = null;
    let groupPingTimer: ReturnType<typeof setInterval> | null = null;

    function activeLocaleCode(): string {
        return ($locale ?? "en").startsWith("ro") ? "ro" : "en";
    }

    function forwardAlongTrackMeters(): number {
        const totalDist =
            nav.activePoints.length > 0
                ? nav.activePoints[nav.activePoints.length - 1].distanceM
                : 0;
        return nav.reversed ? Math.max(0, totalDist - nav.alongTrackMeters) : nav.alongTrackMeters;
    }

    function syncNavGeoJson() {
        mapController.syncNavGeoJson({
            activePoints: nav.activePoints,
            alongTrackMeters: nav.alongTrackMeters,
            reroute: nav.reroute,
            accessRoutePoints: nav.accessRoutePoints,
            accessRouteActive: nav.accessRouteActive,
            activeRescueRoute: nav.activeRescueRoute,
            activeSignalTarget: nav.activeSignalTarget,
            liveUserPos: nav.liveUserPos,
        });
    }

    const gpsController = createNavGpsController({
        browser,
        nav,
        getTrail: () => trail,
        getTrailWaypoints: () => trailWaypoints,
        getIsCycling: () => isCycling,
        getLocaleCode: activeLocaleCode,
        getMyActiveSos: () => myActiveSos,
        getMapController: () => mapController,
        getLiveController: () => liveController,
        getBreadcrumbBuffer: () => breadcrumbBuffer,
        getDemTileGrid: () => demTileGrid,
        getPeakFinder: () => peakFinder,
        getLocationPuck: () => locationPuck,
        getAccuracyLayer: () => accuracyLayer,
        getCachedBasePoints: () => cachedBasePoints,
        syncNavGeoJson,
    });

    const liveController = createNavLiveController({
        nav,
        getMap: () => mapController.getMap(),
        getTrail: () => trail,
        getTerrainClient: () => gpsController.getTerrainClient(),
        getPowerGovernor: () => gpsController.getPowerGovernor(),
        getActiveSampler: () => gpsController.activeSampler,
        getLocaleCode: activeLocaleCode,
        getLatestFix: () => gpsController.getLatestFix(),
        getForwardAlongTrackMeters: forwardAlongTrackMeters,
        getResolveHeadingDeg: () => gpsController.resolveHeadingDeg(),
        getCurrentWatchHighAccuracy: () => gpsController.getCurrentWatchHighAccuracy(),
        rebindGeolocationWatch: (h) => gpsController.rebindGeolocationWatch(h),
        setCoLocatedPeerIds: (ids) => gpsController.setCoLocatedPeerIds(ids),
        syncNavGeoJson,
        onFocusGroupMember: (m) => viewActions.focusGroupMember(m),
        onRespondSosFromMarker: handleRespondSos,
    });

    const sharedDemSampler: Pick<DemTileGrid, "sampleElevation"> = {
        sampleElevation: (lat, lon) =>
            gpsController.activeSampler(lat, lon) ?? demTileGrid.sampleElevation(lat, lon),
    };

    const viewActions = createNavViewActions({
        browser,
        nav,
        getTrailId: () => trail.id,
        mapController,
        demTileGrid,
        peakFinder,
        sharedDemSampler,
        getCompassSensor: () => compassSensor,
        getLatestFix: () => gpsController.getLatestFix(),
        getResolveHeadingDeg: () => gpsController.resolveHeadingDeg(),
        handleCompassReading: (h, a) => gpsController.handleCompassReading(h, a),
        syncNavGeoJson,
    });

    const solarForecast = $derived.by(() => {
        void nav.demEpoch;
        void nav.etaSnapshot;
        const etaCalc = gpsController.getEtaCalculator();
        if (!etaCalc || nav.activePoints.length < 2) return null;
        return computeTrailSolarForecast({
            points: nav.activePoints,
            etaCalc,
            dem: sharedDemSampler,
            alongTrackM: nav.alongTrackMeters,
            nowMs: nav.simulatedTimeMs ?? Date.now(),
            offTrailExtra: nav.reroute
                ? {
                      distanceM: nav.reroute.distanceM,
                      durationSec: nav.reroute.estimatedSeconds,
                      ascentM: nav.reroute.ascentM,
                      rejoinAlongTrackM: nav.reroute.rejoinAlongTrackM,
                  }
                : null,
        });
    });

    const groupMembers = $derived(nav.groupSession?.members ?? []);
    const floatingBottomPx = $derived(
        (bottomBarHeight > 0 ? bottomBarHeight : nav.sheetExpanded ? 290 : 96) + 12,
    );
    const floatingTopPx = $derived(
        (topBannerHeight > 0 ? topBannerHeight : appBannerDismissed ? 120 : 178) + 20,
    );
    const maneuverState = $derived(
        computeManeuverState(nav.maneuvers, nav.activePoints, nav.alongTrackMeters),
    );
    const myActiveSos = $derived(
        nav.liveSosAlerts.find((s) => s.isMine && s.status === "active") ?? null,
    );
    const nearbySos = $derived(
        selectNearbySos({
            alerts: nav.liveSosAlerts,
            urlSosId: page.url.searchParams.get("sos"),
            activeRescueSosId: nav.activeRescueSosId,
            liveUserPos: nav.liveUserPos,
            trailId: trail.id,
        }),
    );
    const nearbyPromptCandidate = $derived(
        selectNearbyPromptCandidate({
            liveUserPos: nav.liveUserPos,
            reports: nav.liveReports,
            votedReportMap: nav.votedReportMap,
            snoozedReportIds: nav.snoozedReportIds,
        }),
    );

    $effect(() => {
        const el = topBannerWrapEl;
        if (!el) return;
        const measure = () => {
            const h = Math.round(el.getBoundingClientRect().height);
            if (h > 0 && h !== topBannerHeight) topBannerHeight = h;
        };
        measure();
        if (typeof ResizeObserver !== "undefined") {
            const obs = new ResizeObserver(measure);
            obs.observe(el);
            return () => obs.disconnect();
        }
    });

    $effect(() => {
        const el = bottomSheetWrapEl;
        if (!el) return;
        const measure = () => {
            const h = Math.round(el.getBoundingClientRect().height);
            if (h > 0 && h !== bottomBarHeight) bottomBarHeight = h;
        };
        measure();
        if (typeof ResizeObserver !== "undefined") {
            const obs = new ResizeObserver(measure);
            obs.observe(el);
            return () => obs.disconnect();
        }
    });

    $effect(() => {
        nav.liveReports;
        nav.liveSosAlerts;
        nav.groupSession;
        untrack(() => liveController.syncLiveMapOverlays());
    });

    async function handleSubmitReport(payload: {
        category: TrailReportCategory;
        note: string;
        photoBlob?: Blob | null;
        photoFilename?: string;
        photoVerified?: boolean;
    }) {
        const origin = liveController.getEffectiveResponderOrigin();
        if (!origin) return;
        liveBusy = true;
        try {
            const created = await createReport({
                trailId: trail.id,
                category: payload.category,
                note: payload.note,
                lat: origin.lat,
                lon: origin.lon,
                ele: origin.ele,
                alongTrackM: forwardAlongTrackMeters(),
                photoBlob: payload.photoBlob,
                photoFilename: payload.photoFilename,
                photoVerified: payload.photoVerified,
            });
            if (created) {
                nav.votedReportMap = { ...nav.votedReportMap, [created.id]: "confirm" };
                nav.liveReports = mergeReportIntoList(nav.liveReports, created);
            }
        } finally {
            liveBusy = false;
        }
    }

    async function handleTriggerSos(payload: {
        reason: SosReason;
        message: string;
        requesterName: string;
    }): Promise<boolean> {
        const origin = liveController.getEffectiveResponderOrigin();
        if (!origin) return false;
        gpsController.getPowerGovernor()?.resetToMoving(Date.now());
        if (!gpsController.getCurrentWatchHighAccuracy()) {
            gpsController.rebindGeolocationWatch(true);
        }
        return runWithBusyFlag(sosBusyFlag, async () => {
            try {
                const created = await sendSosWithAttempt(sosAttemptTracker, trail.id, (identity) =>
                    triggerSos({
                        trailId: trail.id,
                        reason: payload.reason,
                        message: payload.message,
                        requesterName: payload.requesterName,
                        lat: origin.lat,
                        lon: origin.lon,
                        ele: origin.ele,
                        clientSosId: identity.clientSosId,
                        sosClaimSecret: identity.sosClaimSecret,
                    }),
                );
                if (created) {
                    liveController.markMySosSent({ lat: origin.lat, lon: origin.lon });
                    nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, created);
                    return true;
                }
                return false;
            } catch {
                return false;
            }
        }, false);
    }

    async function handleResolveMySos(): Promise<boolean> {
        const mine = myActiveSos;
        if (!mine) return false;
        return runWithBusyFlag(
            sosBusyFlag,
            async () => {
                const res = await resolveOwnSos(mine.id, nav.liveSosAlerts, updateSos);
                nav.liveSosAlerts = res.alerts;
                if (res.ok) sosAttemptTracker.reset();
                return res.ok;
            },
            false,
        );
    }

    async function handleRespondSos(sos: SosAlertDto) {
        const origin = liveController.getEffectiveResponderOrigin();
        if (!origin) return;
        gpsController.getPowerGovernor()?.resetToMoving(Date.now());
        if (!gpsController.getCurrentWatchHighAccuracy()) {
            gpsController.rebindGeolocationWatch(true);
        }
        await runWithBusyFlag(sosBusyFlag, async () => {
            nav.activeRescueSosId = sos.id;
            const initialRoute = await liveController.computeRescueRouteToSos(sos);
            nav.activeRescueRoute = initialRoute;
            syncNavGeoJson();

            void gpsController
                .getTerrainClient()
                ?.prefetchCorridor(
                    [
                        { lat: origin.lat, lon: origin.lon },
                        { lat: sos.lat, lon: sos.lon },
                    ],
                    350,
                )
                .then(async () => {
                    if (nav.activeRescueSosId === sos.id) {
                        nav.activeRescueRoute = await liveController.computeRescueRouteToSos(sos);
                        syncNavGeoJson();
                    }
                });

            liveController.markResponderUpdated({ lat: origin.lat, lon: origin.lon });
            const updated = await respondToSos(sos.id, {
                status: "coming",
                lat: origin.lat,
                lon: origin.lon,
                ele: origin.ele,
                distanceM:
                    initialRoute?.distanceM ??
                    haversineMeters(origin.lat, origin.lon, sos.lat, sos.lon),
                etaSec: initialRoute?.estimatedSeconds ?? 0,
            });
            if (updated) {
                nav.liveSosAlerts = mergeSosIntoList(nav.liveSosAlerts, updated);
            } else {
                nav.liveSosAlerts = nav.liveSosAlerts.map((item) =>
                    item.id === sos.id ? { ...item, amResponding: true } : item,
                );
            }
        }, undefined);
    }

    function handleExitNavigation() {
        clearPersistedNavSession(browser);
        const share = page.url.searchParams.get("share");
        const base = `/map/trail/${page.params.handle}/${page.params.id}`;
        void goto(share ? `${base}?share=${encodeURIComponent(share)}` : base);
    }

    onMount(() => {
        const runtime = mountNavRuntime({
            browser,
            trail,
            urlGroupParam: page.url.searchParams.get("group"),
            tilesets: page.data.settings?.tilesets,
            mapContainer,
            nav,
            demTileGrid,
            mapController,
            gpsController,
            liveController,
            getLocaleCode: activeLocaleCode,
            setCachedBasePoints: (pts) => (cachedBasePoints = pts),
            onMapHandlesReady: (h) => {
                locationPuck = h.locationPuck;
                accuracyLayer = h.accuracyLayer;
                compassSensor = h.compassSensor;
            },
            syncNavGeoJson,
        });
        heartbeatTimer = runtime.timers.heartbeatTimer;
        coastingTimer = runtime.timers.coastingTimer;
        groupPingTimer = runtime.timers.groupPingTimer;
        return runtime.cleanup;
    });

    onDestroy(() => {
        gpsController.destroy();
        liveController.destroy();
        if (heartbeatTimer) clearInterval(heartbeatTimer);
        if (coastingTimer) clearInterval(coastingTimer);
        if (groupPingTimer) clearInterval(groupPingTimer);
        compassSensor?.stop();
        locationPuck?.remove();
        accuracyLayer?.detach();
        mapController.destroy();
        mapController.getMap()?.remove();
        mapController.setMap(null);
    });
</script>

<MetaTags title={`${trail.name} | ${$_("map")} | hiiko`} />

<main
    id="nav-map-wrap"
    style="--nav-top-offset: calc({floatingTopPx}px + env(safe-area-inset-top, 0px));"
    class="fixed inset-0 w-screen h-dvh overflow-hidden bg-background"
>
    <div bind:this={mapContainer} data-testid="nav-map" class="w-full h-full"></div>

    <!-- Top App Banner + Navigation Banner + SOS Rescue Banner + Nearby Waze Prompt -->
    <div
        bind:this={topBannerWrapEl}
        style="top: calc(0.75rem + env(safe-area-inset-top, 0px));"
        class={`fixed inset-x-3 ${nav.sosModalOpen ? "z-50" : "z-35"} max-w-xl mx-auto pointer-events-none space-y-2`}
    >
        {#if !appBannerDismissed}
            <OpenInAppBanner
                trailId={trail.id}
                onDismiss={() => (appBannerDismissed = true)}
            />
        {/if}

        {#if nav.activePoints.length === 0}
            <div
                class="bg-menu-background/94 backdrop-blur-md text-content rounded-2xl shadow-xl p-4 pointer-events-auto border border-input-border/60 flex items-center justify-between gap-3"
            >
                <span class="text-sm font-semibold">
                    {$_("nav-no-gpx", { default: "This trail has no GPX route for navigation." })}
                </span>
                <button
                    type="button"
                    onclick={handleExitNavigation}
                    class="px-3 py-1.5 rounded-full bg-ink text-white text-xs font-semibold cursor-pointer shrink-0"
                >
                    {$_("back", { default: "Back" })}
                </button>
            </div>
        {:else}
            <NavigationTopBanner
                reroute={nav.reroute}
                offTrailMode={nav.offTrailMode}
                onModeChange={gpsController.handleOffTrailModeChange}
                currentManeuver={maneuverState.current}
                nextManeuver={maneuverState.next}
                distanceToManeuverM={maneuverState.distanceM}
                deviceHeading={nav.deviceHeading}
                waitingForGps={!nav.hasFix}
                justRejoined={nav.justRejoined}
                trailName={trail.name}
            />
        {/if}

        <SosModalAndBanner
            bind:modalOpen={nav.sosModalOpen}
            {myActiveSos}
            {nearbySos}
            userLat={nav.liveUserPos?.lat ?? null}
            userLon={nav.liveUserPos?.lon ?? null}
            userEle={nav.userEle}
            userAccuracy={nav.effectiveAccuracyM}
            demGrid={sharedDemSampler}
            trailPoints={nav.activePoints}
            alongTrackM={nav.alongTrackMeters}
            onShowSignalTarget={viewActions.showSignalTarget}
            activeRescueRoute={nav.activeRescueRoute}
            activeRescueSosId={nav.activeRescueSosId}
            submitting={sosBusy}
            onTriggerSos={handleTriggerSos}
            onResolveMySos={handleResolveMySos}
            onRespondSos={handleRespondSos}
            onCancelRespondSos={liveController.handleCancelRespondSos}
            onRouteToSalvamont={liveController.handleRouteToSalvamont}
        />

        {#if nearbyPromptCandidate}
            <WazeNearbyPrompt
                report={nearbyPromptCandidate.report}
                distanceM={nearbyPromptCandidate.distanceM}
                voting={liveBusy}
                onVote={liveController.handleVoteReport}
                onSnooze={liveController.handleSnoozeReport}
            />
        {/if}
    </div>

    <NavOverlaysHud
        {floatingBottomPx}
        pushSupported={nav.pushSupported}
        pushSubscribed={nav.pushSubscribed}
        {myActiveSos}
        bind:sosModalOpen={nav.sosModalOpen}
        bind:groupSheetOpen={nav.groupSheetOpen}
        bind:reportSheetOpen={nav.reportSheetOpen}
        bind:peakFinderOpen={nav.peakFinderOpen}
        groupSession={nav.groupSession}
        {groupMembers}
        groupBusy={nav.groupBusy}
        savedGroupName={nav.savedGroupName}
        liveUserPos={nav.liveUserPos}
        activePoints={nav.activePoints}
        is3D={nav.is3D}
        isFollowing={nav.isFollowing}
        forwardAlongTrackM={forwardAlongTrackMeters()}
        activeOverlays={nav.activeOverlays}
        simulatedTimeMs={nav.simulatedTimeMs}
        currentPanorama={nav.currentPanorama}
        deviceHeading={nav.deviceHeading}
        {peakFinder}
        onEnableWebPush={liveController.handleEnableWebPush}
        onOpenSosModal={() => {
            void liveController.handleEnableWebPush();
            nav.sosModalOpen = true;
        }}
        onOpenPeakFinder={viewActions.openPeakFinder}
        onTogglePitch={viewActions.togglePitch}
        onRecenter={viewActions.recenter}
        onCreateGroup={liveController.handleCreateGroup}
        onJoinGroup={liveController.handleJoinGroup}
        onLeaveGroup={liveController.handleLeaveGroup}
        onFocusGroupMember={viewActions.focusGroupMember}
        onSolarTimeChange={(nextMs) => {
            nav.simulatedTimeMs = nextMs;
            mapController.refreshSolarShadowsRasterUrl(nextMs);
        }}
        onSelectPeakOnMap={(peak) => {
            nav.peakFinderOpen = false;
            nav.isFollowing = false;
            mapController.getMap()?.easeTo({ center: [peak.lon, peak.lat], zoom: 13.5, duration: 500 });
        }}
    />

    <WazeReportSheet
        bind:open={nav.reportSheetOpen}
        submitting={liveBusy}
        userLat={nav.liveUserPos?.lat ?? null}
        userLon={nav.liveUserPos?.lon ?? null}
        onSubmit={handleSubmitReport}
    />

    <!-- Bottom Trip Bar & Live Elevation Sheet -->
    <div
        bind:this={bottomSheetWrapEl}
        class="fixed bottom-0 inset-x-0 z-30 max-w-2xl mx-auto pointer-events-none"
    >
        <LiveElevationSheet
            points={nav.activePoints}
            alongTrackMeters={nav.alongTrackMeters}
            eta={nav.etaSnapshot}
            reroute={nav.reroute}
            rescueRoute={nav.activeRescueRoute}
            reports={nav.liveReports}
            activeHikersCount={nav.activeHikersCount}
            userEle={nav.userEle}
            paused={nav.paused}
            reversed={nav.reversed}
            bind:expanded={nav.sheetExpanded}
            onTogglePause={viewActions.togglePause}
            onReverse={gpsController.handleReverseDirection}
            onExit={handleExitNavigation}
            offTrailMode={nav.offTrailMode}
            onOffTrailModeChange={gpsController.handleOffTrailModeChange}
            signalState={nav.signalState}
            effectiveAccuracyM={nav.effectiveAccuracyM}
            isFarPreview={nav.isFarPreview}
            farFromTrailDistanceM={nav.farFromTrailDistanceM}
            accessRouteActive={nav.accessRouteActive}
            onRequestAccessRoute={gpsController.handleRequestAccessRoute}
            {groupMembers}
            {solarForecast}
        />
    </div>
</main>

<style>
    #nav-map-wrap :global(.maplibregl-ctrl-top-right) {
        top: var(--nav-top-offset, calc(12.25rem + env(safe-area-inset-top, 0px)));
        right: 12px;
        z-index: 38;
    }
    #nav-map-wrap :global(.maplibregl-ctrl-top-right .maplibregl-ctrl-group) {
        border-radius: 9999px;
        box-shadow: 0 3px 12px rgb(0 0 0 / 0.14);
        border: 1px solid var(--color-border);
        margin: 0;
        background: rgba(var(--menu-background));
    }
    #nav-map-wrap :global(.maplibregl-ctrl-top-right .maplibregl-ctrl-group.hiiko-style-switcher) {
        overflow: visible;
    }
</style>
