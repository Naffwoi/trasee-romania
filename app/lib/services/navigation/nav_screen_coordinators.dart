import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/nav_session_hibernation_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show fitnessPaceProvider;
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_alerts_weather_coordinator.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/services/navigation/nav_climbs_and_motion_helper.dart';
import 'package:hiiko/services/navigation/nav_group_ble_coordinator.dart';
import 'package:hiiko/services/navigation/nav_junction_and_reverse_helper.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_map_interaction_coordinator.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_off_trail_and_voice_helper.dart';
import 'package:hiiko/services/navigation/nav_position_pipeline_coordinator.dart';
import 'package:hiiko/services/navigation/nav_rescue_route_helper.dart';
import 'package:hiiko/services/navigation/nav_route_switch_coordinator.dart';
import 'package:hiiko/services/navigation/nav_session_lifecycle_coordinator.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_sos_coordinator.dart';
import 'package:hiiko/services/navigation/nav_sos_responder_coordinator.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/sos/ble_heard_tracker.dart';
import 'package:hiiko/services/sos/sos_providers.dart';
import 'package:hiiko/services/sos/sos_relay_flush.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/crash_loop_guard.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:objectbox/objectbox.dart';

class NavScreenCoordinators {
  late final NavCameraFollowController cameraFollow;
  late final NavMapSourcesController mapSources;
  late final NavTrackProgressController trackProgress;
  late final NavLiveSyncController liveSync;
  late final NavPositionPipelineCoordinator pipeline;
  late final NavClimbsAndMotionHelper climbs;
  late final NavOffTrailAndVoiceHelper offTrailVoice;
  late final NavAlertsWeatherCoordinator alertsWeather;
  late final NavJunctionAndReverseHelper junctions;
  late final NavRouteSwitchCoordinator routeSwitch;
  late final NavRescueRouteHelper rescue;
  late final NavSosCoordinator sos;
  late final NavSosResponderCoordinator sosResponder;
  late final NavGroupBleCoordinator groupBle;
  late final NavMapInteractionCoordinator mapInteraction;
  late final NavSessionLifecycleCoordinator lifecycle;

  final SosOutboxAndRelayStore sosOutboxStore;
  final BleMeshEngine bleMeshEngine;
  final BleHeardTracker bleHeard = BleHeardTracker();
  final SosRelayFlusher relayFlusher = SosRelayFlusher();

  NavScreenCoordinators._({
    required this.sosOutboxStore,
    required this.bleMeshEngine,
  });

  factory NavScreenCoordinators.wire({
    required WidgetRef ref,
    required TickerProvider vsync,
    required BuildContext Function() contextGetter,
    required bool Function() isMounted,
    required void Function(void Function()) setStateFn,
    required String baseTrailId,
    required NavigateResponse baseResponse,
    required bool isRecording,
    required ml.Geographic? initialCenter,
    required geo.Position? initialPosition,
    required Store store,
    required DemTileGrid demGrid,
    required OfflinePeakFinder peakFinder,
    required NavResumeSeeds resumeSeeds,
    required NavSessionPersistence sessionPersistence,
    required NavigationProvider navProviderInstance,
    required NavigationStatsNotifierProvider statsProviderInstance,
    required Navigation navNotifier,
    required NavigationStatsNotifier statsNotifier,
    required NavAlertNotificationService alertNotificationService,
    required NavSheetElevationToggleController sheetElevationToggle,
    required DraggableScrollableController sheetController,
    required ActiveNavigationHostController? Function() hostController,
    required TileProxyServer? Function() tileProxyServer,
    required TrailLiveService? Function() liveService,
    required String Function() localeCode,
    required bool Function() ro,
    required AppLocalizations? Function() cachedL10n,
    required String Function() cachedUnit,
    required List<double> Function() baseManeuverStarts,
    required int Function() latestProviderManeuverIndex,
    required Future<void> Function() onPinHighlightPressed,
  }) {
    final c = NavScreenCoordinators._(
      sosOutboxStore: ref.read(sosOutboxProvider),
      bleMeshEngine: ref.read(bleMeshEngineProvider),
    );
    c.bleMeshEngine.retainFeature(BleRadioFeature.navigationMesh);

    c.mapSources = NavMapSourcesController(
      mapController: () => c.mapInteraction.controller,
      isUiVisible: () => c.lifecycle.mapShown,
      proxyBaseUrl: () => ref.read(tileProxyBaseUrlProvider),
      isDarkMode: () =>
          effectiveBrightness(
            ref.read(themeModeProvider),
            ref.read(platformBrightnessProvider),
          ) ==
          Brightness.dark,
      currentBaseStyleJson: () => ref.read(mapStyleJsonProvider).value,
      currentTrail: () =>
          ref.read(trailProvider(c.routeSwitch.activeTrailId)).value,
      fallbackRoutePoints: () => baseResponse.shapeAsGeographic,
    );
    c.cameraFollow = NavCameraFollowController(
      vsync: vsync,
      onMoveCamera: (lat, lon, bearing) {
        if (c.lifecycle.resumeSequencer.holdCamera) return;
        unawaited(
          c.mapInteraction.controller?.safeMoveCamera(
            center: ml.Geographic(lat: lat, lon: lon),
            bearing: bearing,
            tag: 'nav_follow',
          ),
        );
      },
      onAnimateCamera: (lat, lon, bearing, duration) {
        if (c.lifecycle.resumeSequencer.holdCamera) return;
        unawaited(
          c.mapInteraction.controller?.safeAnimateCamera(
            center: ml.Geographic(lat: lat, lon: lon),
            bearing: bearing,
            nativeDuration: duration,
            tag: 'nav_recenter',
          ),
        );
      },
      onFollowStateChanged: () {
        if (isMounted()) setStateFn(() {});
      },
    );
    if (CrashLoopGuard.instance.isSafeStart) c.cameraFollow.onPanStart();

    c.trackProgress = NavTrackProgressController(
      isRecording: isRecording,
      demGrid: demGrid,
      isActive: isMounted,
      isFrozen: () => c.pipeline.frozen,
      isOnline: () => ref.read(onlineStatusProvider),
      isLiveConfigured: () => liveService()?.isConfigured ?? false,
      localeCode: localeCode,
      userAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      lastInterpolatedPosition: () {
        final lat = c.cameraFollow.lastInterpolatedLat;
        final lon = c.cameraFollow.lastInterpolatedLon;
        return lat != null && lon != null
            ? ml.Geographic(lat: lat, lon: lon)
            : null;
      },
      onAnimateMarkerTo: (_, _, _) {},
      onPushOffTrailSource: c.mapSources.pushOffTrailSource,
      onPushOffTrailGeoJson: c.mapSources.pushOffTrailGeoJson,
      onPushOffTrailCandidates: c.mapSources.pushOffTrailCandidates,
      onOffTrailAlert: (_, _) {},
      onOffTrailAlertWithSide: (a, m, s) =>
          c.offTrailVoice.onOffTrailAlertWithSide(a, m, s),
      resolveBreadcrumb: () => ref.read(navProviderInstance).breadcrumb,
      resolveBatteryPercent: () => c.pipeline.latestBatteryPercent,
      latestRawSelfFix: () => c.pipeline.lastRawSelfFix,
      resolvePeerObservations: (nowMs) => c.pipeline.peerObservations(nowMs),
      resolveDeviceToken: () => c.groupBle.resolveDeviceToken(),
      resolveApiBaseUrl: () => ref.read(apiProvider).options.baseUrl,
      resolveDio: () => ref.read(apiProvider),
      recentSteps: (window) => c.pipeline.powerEngine.recentSteps(window),
      isUserStill: () => c.pipeline.powerEngine.isStatsFrozen,
      resolvePreferredPaths: c.mapSources.collectPathsAround,
      resolveInitialPaceFactor: () =>
          ref.read(fitnessPaceProvider).durationMultiplier,
    );

    c.liveSync = NavLiveSyncController(
      trailId: baseTrailId,
      isRecording: isRecording,
      liveService: liveService,
      isActive: isMounted,
      isUiVisible: () => c.lifecycle.uiVisible,
      isOnline: () => ref.read(onlineStatusProvider),
      isRo: ro,
      isStationarySleep: () => c.pipeline.powerEngine.isStationarySleep,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      userAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      alongTrackM: () => c.trackProgress.lastMatchedAlongTrackM,
      latestAccuracy: () {
        final rawAcc = c.pipeline.lastRawSelfFix?.accuracy;
        if (rawAcc != null) return rawAcc;
        final camAcc = c.cameraFollow.latestAccuracy;
        return camAcc > 0 ? camAcc : 15.0;
      },
      latestRawLat: () => c.pipeline.lastRawSelfFix?.lat,
      latestRawLon: () => c.pipeline.lastRawSelfFix?.lon,
      latestHeading: () =>
          c.pipeline.lastRawHeading ?? c.cameraFollow.smoothedHeading,
      latestSpeed: () => c.pipeline.lastRawSpeed,
      selfGroupDisplayName: () => c.groupBle.selfGroupDisplayName,
      isBleSupported: () => c.bleMeshEngine.isSupportedPlatform,
      publishBleGroupPosition: c.bleMeshEngine.publishLocalGroupPosition,
      trackMatcher: () => c.trackProgress.trackMatcher,
      triggerImmediateBurst: (
              {required String reason, bool forceHeartbeat = false}) =>
          c.pipeline.radioScheduler.triggerImmediateBurst(
            reason: reason,
            forceHeartbeat: forceHeartbeat,
          ),
      nextSseReconnectDelay: (attempt) =>
          c.pipeline.radioScheduler.nextSseReconnectDelay(attempt),
      flushSosOutboxAndRelay: () => c.groupBle.flushSosOutboxAndRelayQueue(),
      onSummarySos: (s, n) => c.sos.applyLiveSummarySos(s, n),
      onSosEvent: (s, n) => c.sos.onLiveSseSosEvent(s, n),
      onSosCommunityFix: (f, a, n) => c.sos.onSosCommunityFix(f, a, n),
      isOffTrailAlerting: () => c.trackProgress.isOffTrailAlerting,
      onGroupAlert: (a) => c.alertsWeather.handleGroupAlert(a),
      latestFixTime: () {
        final self = c.pipeline.lastRawSelfFix;
        return self == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(self.timestampMs);
      },
      isExpeditionMode: () => c.pipeline.powerEngine.effectiveExpeditionMode,
      keepSseInBackground: () => true,
    );

    c.climbs = NavClimbsAndMotionHelper(
      isMounted: isMounted,
      isRecording: isRecording,
      trackProgress: c.trackProgress,
      sheetElevationToggle: sheetElevationToggle,
      sheetController: sheetController,
      outdoorPrefs: () => c.offTrailVoice.outdoorPrefs,
      activeResponse: () => c.routeSwitch.activeResponse,
      isSwitchedResponse: () => c.routeSwitch.switchedResponse != null,
      switchedManeuverStartM: () => c.routeSwitch.switchedManeuverStartM,
      baseManeuverStarts: baseManeuverStarts,
      hasSynthesizedAlternateManeuvers: () =>
          c.routeSwitch.hasSynthesizedAlternateManeuvers,
      activeManeuverIndex: (i) => c.routeSwitch.activeManeuverIndex(i),
      latestProviderManeuverIndex: latestProviderManeuverIndex,
      activeWaypointsOverride: () => c.routeSwitch.activeWaypointsOverride,
      cachedL10n: cachedL10n,
      cachedUnit: cachedUnit,
    );
    c.alertsWeather = NavAlertsWeatherCoordinator(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      isRecording: isRecording,
      demGrid: demGrid,
      trackProgress: c.trackProgress,
      liveSync: c.liveSync,
      alertNotificationService: alertNotificationService,
      powerEngine: () => c.pipeline.powerEngine,
      navProviderInstance: navProviderInstance,
      statsProviderInstance: statsProviderInstance,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      activeResponse: () => c.routeSwitch.activeResponse,
      activeManeuverIndex: (i) => c.routeSwitch.activeManeuverIndex(i),
      hasSynthesizedAlternateManeuvers: () =>
          c.routeSwitch.hasSynthesizedAlternateManeuvers,
      activeWaypointsOverride: () => c.routeSwitch.activeWaypointsOverride,
      uiVisible: () => c.lifecycle.uiVisible,
      isAppForeground: () => c.lifecycle.isAppForeground,
      isFrozen: () => c.pipeline.frozen,
      latestWalkedDistanceM: () => c.pipeline.latestWalkedDistanceM,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      cachedL10n: cachedL10n,
      cachedUnit: cachedUnit,
      onPinHighlightPressed: onPinHighlightPressed,
      onOpenWazeReportSheet: (ctx) => c.mapInteraction.openWazeReportSheet(ctx),
    );
    c.junctions = NavJunctionAndReverseHelper(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      isRecording: isRecording,
      store: store,
      trackProgress: c.trackProgress,
      mapSources: c.mapSources,
      alertNotificationService: alertNotificationService,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      localeCode: localeCode,
      cachedL10n: cachedL10n,
      mapShown: () => c.lifecycle.mapShown,
      mapController: () => c.mapInteraction.controller,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      maneuverStartMetersForResponse:
          NavRouteSwitchCoordinator.maneuverStartMetersForResponse,
      setStateFn: setStateFn,
      onApplyReversedTrackState: ({
        required gpx,
        required waypoints,
        required reversedManeuvers,
        required startM,
        required switchedIndex,
      }) => c.routeSwitch.applyReversedTrackState(
        gpx: gpx,
        waypoints: waypoints,
        reversedManeuvers: reversedManeuvers,
        startM: startM,
        switchedIdx: switchedIndex,
      ),
      onAfterReverseCleanup: () {
        c.offTrailVoice.voicePlanner.reset();
        c.climbs.turnWakeController.resetManeuvers();
        c.climbs.refreshClimbsFromActiveTrack(
          waypoints: c.routeSwitch.activeWaypointsOverride,
        );
        c.alertsWeather.syncLockScreenSnapshot();
      },
    );
    c.routeSwitch = NavRouteSwitchCoordinator(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      baseTrailId: baseTrailId,
      baseResponse: baseResponse,
      isRecording: isRecording,
      store: store,
      demGrid: demGrid,
      positionSource: () => c.pipeline.positionSource,
      fixPipeline: () => c.pipeline.fixPipeline,
      trackProgress: c.trackProgress,
      mapSources: c.mapSources,
      liveSync: c.liveSync,
      junctionHelper: c.junctions,
      hostController: hostController,
      localeCode: localeCode,
      cachedL10n: cachedL10n,
      uiVisible: () => c.lifecycle.uiVisible,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      setStateFn: setStateFn,
      onSyncLockScreenSnapshot: () => c.alertsWeather.syncLockScreenSnapshot(),
      onResetVoiceAndTurnWake: () {
        c.offTrailVoice.voicePlanner.reset();
        c.climbs.turnWakeController.resetManeuvers();
      },
      onRefreshClimbsContext: c.climbs.refreshClimbsContext,
      onRefreshClimbsFromActiveTrack: c.climbs.refreshClimbsFromActiveTrack,
      onRefreshSummitTarget: c.alertsWeather.refreshSummitTarget,
      onEvaluateTurnWake: c.climbs.evaluateTurnWake,
      onEvaluateSunsetAlert: c.alertsWeather.evaluateSunsetAlert,
      onResetEnvironmentAndRescueForSwitch: () {
        c.offTrailVoice.pendingOpenOffTrailSheetOnResume = false;
        c.rescue.rescueRouteNotifier.value = null;
        c.alertsWeather.resetForSwitchedTrail();
      },
      onFetchTrailEnvironmentIfNeeded:
          c.alertsWeather.fetchTrailEnvironmentIfNeeded,
    );
    c.pipeline = NavPositionPipelineCoordinator(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      isRecording: isRecording,
      initialPosition: initialPosition,
      demGrid: demGrid,
      navNotifier: navNotifier,
      statsNotifier: statsNotifier,
      cameraFollow: c.cameraFollow,
      trackProgress: c.trackProgress,
      liveSync: c.liveSync,
      alertNotificationService: alertNotificationService,
      alertsWeather: c.alertsWeather,
      junctionHelper: c.junctions,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      uiVisible: () => c.lifecycle.uiVisible,
      mapShown: () => c.lifecycle.mapShown,
      cachedL10n: cachedL10n,
      onToast: (t, text) {
        if (c.alertsWeather.activeSunsetAlert.value != null) return;
        c.routeSwitch.switchToast(t, text);
      },
      onPersistNow: () => c.lifecycle.persistNow(),
      activeTrailSegmentHint: () => c.routeSwitch.activeTrailSegmentHint(),
    );
    c.offTrailVoice = NavOffTrailAndVoiceHelper(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      trackProgress: c.trackProgress,
      alertNotificationService: alertNotificationService,
      gpsWatchdog: () => c.pipeline.gpsWatchdog,
      climbsHelper: c.climbs,
      hostController: hostController,
      localeCode: localeCode,
      ro: ro,
      cachedL10n: cachedL10n,
      cachedUnit: cachedUnit,
      mapShown: () => c.lifecycle.mapShown,
      activeResponse: () => c.routeSwitch.activeResponse,
      isSwitchedResponse: () => c.routeSwitch.switchedResponse != null,
      switchedManeuverStartM: () => c.routeSwitch.switchedManeuverStartM,
      hasSynthesizedAlternateManeuvers: () =>
          c.routeSwitch.hasSynthesizedAlternateManeuvers,
      cachedTrailMarkingLabel: () => c.routeSwitch.cachedTrailMarkingLabel,
      readBreadcrumb: () => ref.read(navProviderInstance).breadcrumb,
      onSyncLockScreenSnapshot: () => c.alertsWeather.syncLockScreenSnapshot(),
      onRouteSwitchAccepted: () => c.junctions.onRouteSwitchAccepted(),
      onRouteSwitchKept: () => c.junctions.onRouteSwitchKept(),
      onSosButtonPressed: (ctx) => c.sos.onSosButtonPressed(ctx),
    );
    c.junctions.onClearPendingOffTrailOnResume = () {
      c.offTrailVoice.pendingOpenOffTrailSheetOnResume = false;
    };
    c.rescue = NavRescueRouteHelper(
      isMounted: isMounted,
      isOnline: () => ref.read(onlineStatusProvider),
      demGrid: demGrid,
      trackProgress: c.trackProgress,
      mapSources: c.mapSources,
      bleMeshEngine: c.bleMeshEngine,
      liveService: liveService,
      mapController: () => c.mapInteraction.controller,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      lastKnownAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      localeCode: localeCode,
      resolveDeviceToken: () => c.groupBle.resolveDeviceToken(),
      activeRespondingSos: () => c.sos.activeRespondingSos(),
    );
    c.sos = NavSosCoordinator(
      ref: ref,
      isMounted: isMounted,
      isRecording: isRecording,
      initialPosition: initialPosition,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      isFrozen: () => c.pipeline.frozen,
      lastKnownAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      lastRawSelfFix: () => c.pipeline.lastRawSelfFix,
      readBreadcrumb: () => ref.read(navProviderInstance).breadcrumb,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      mapController: () => c.mapInteraction.controller,
      cameraFollow: c.cameraFollow,
      trackProgress: c.trackProgress,
      powerEngine: () => c.pipeline.powerEngine,
      sosOutboxStore: c.sosOutboxStore,
      bleHeard: c.bleHeard,
      rescueHelper: c.rescue,
      onSyncBleRadioMode: () => c.groupBle.syncBleRadioMode(),
    );
    c.sosResponder = NavSosResponderCoordinator(
      ref: ref,
      isMounted: isMounted,
      isRecording: isRecording,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      lastKnownAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      liveService: liveService,
      bleMeshEngine: c.bleMeshEngine,
      sosOutboxStore: c.sosOutboxStore,
      bleHeard: c.bleHeard,
      liveActionBusy: c.liveSync.liveActionBusy,
      sosCoordinator: c.sos,
      rescueHelper: c.rescue,
      resolveDeviceToken: () => c.groupBle.resolveDeviceToken(),
      ensureBlePermissions: () => c.groupBle.ensureBlePermissions(),
      flushSosOutboxAndRelayQueue: () =>
          c.groupBle.flushSosOutboxAndRelayQueue(),
    );
    c.groupBle = NavGroupBleCoordinator(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      trailId: baseTrailId,
      isRecording: isRecording,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      uiVisible: () => c.lifecycle.uiVisible,
      ro: ro,
      cachedL10n: cachedL10n,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      lastKnownAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      lastRawSelfFix: () => c.pipeline.lastRawSelfFix,
      lastRawHeading: () => c.pipeline.lastRawHeading,
      lastRawSpeed: () => c.pipeline.lastRawSpeed,
      mapController: () => c.mapInteraction.controller,
      liveService: liveService,
      liveSync: c.liveSync,
      trackProgress: c.trackProgress,
      cameraFollow: c.cameraFollow,
      radioScheduler: () => c.pipeline.radioScheduler,
      bleMeshEngine: c.bleMeshEngine,
      sosOutboxStore: c.sosOutboxStore,
      relayFlusher: c.relayFlusher,
      sosCoordinator: c.sos,
    );
    c.mapInteraction = NavMapInteractionCoordinator(
      ref: ref,
      isMounted: isMounted,
      isRecording: isRecording,
      baseResponse: baseResponse,
      initialCenter: initialCenter,
      demGrid: demGrid,
      peakFinder: peakFinder,
      navProviderInstance: navProviderInstance,
      statsNotifier: statsNotifier,
      statsProviderInstance: statsProviderInstance,
      cameraFollow: c.cameraFollow,
      mapSources: c.mapSources,
      trackProgress: c.trackProgress,
      liveSync: c.liveSync,
      junctionHelper: c.junctions,
      hostController: hostController,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      localeCode: localeCode,
      ro: ro,
      cachedL10n: cachedL10n,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      reportGeoFix: () => c.pipeline.reportGeoFix(),
      lastKnownAltitudeM: () => c.pipeline.lastKnownAltitudeM,
      gpsWatchdog: () => c.pipeline.gpsWatchdog,
      verticalAccuracyNotifier: c.pipeline.verticalAccuracyNotifier,
      barometerActiveNotifier: c.pipeline.barometerActiveNotifier,
      rescueRoute: () => c.rescue.rescueRouteNotifier.value,
      onOpenLiveGroupSheet: c.groupBle.openLiveGroupSheet,
      onToggleVoiceCoach: () => c.offTrailVoice.toggleVoiceCoach(),
      onPinHighlightPressed: onPinHighlightPressed,
      onPersistNow: () => c.lifecycle.persistNow(),
      setStateFn: setStateFn,
    );
    c.lifecycle = NavSessionLifecycleCoordinator(
      ref: ref,
      contextGetter: contextGetter,
      isMounted: isMounted,
      isRecording: isRecording,
      store: store,
      demGrid: demGrid,
      resumeSeeds: resumeSeeds,
      sessionPersistence: sessionPersistence,
      navProviderInstance: navProviderInstance,
      statsProviderInstance: statsProviderInstance,
      statsNotifier: statsNotifier,
      positionSource: () => c.pipeline.positionSource,
      cameraFollow: c.cameraFollow,
      mapSources: c.mapSources,
      trackProgress: c.trackProgress,
      liveSync: c.liveSync,
      powerEngine: () => c.pipeline.powerEngine,
      radioScheduler: () => c.pipeline.radioScheduler,
      fixPipeline: () => c.pipeline.fixPipeline,
      hostController: hostController,
      tileProxyServer: tileProxyServer,
      activeTrailId: () => c.routeSwitch.activeTrailId,
      mapController: () => c.mapInteraction.controller,
      currentGeoFix: () => c.pipeline.currentGeoFix(),
      rescueRoute: () => c.rescue.rescueRouteNotifier.value,
      pendingOpenOffTrailSheetOnResume: () =>
          c.offTrailVoice.pendingOpenOffTrailSheetOnResume,
      onClearPendingOffTrailSheetOnResume: () {
        c.offTrailVoice.pendingOpenOffTrailSheetOnResume = false;
      },
      onOpenOffTrailSheet: c.offTrailVoice.openOffTrailSheet,
      onRefreshBatteryHealthStatus: c.pipeline.refreshBatteryHealthStatus,
      onSyncCompassSamplingRate: () => c.pipeline.syncCompassSamplingRate(),
      onSyncCoasterTimer: () => c.pipeline.syncCoasterTimer(),
      onDetachMapForHostHidden: c.mapInteraction.detachMapForHostHidden,
      onNotifyLockScreenFinished: c.alertsWeather.notifyLockScreenFinished,
      setStateFn: setStateFn,
    );
    c.lifecycle.hostVisible =
        ref.read(activeNavigationHostProvider) != NavHostState.minimised;
    ref.listenManual<bool>(
      navScreenVisibleProvider,
      (_, visible) => c.lifecycle.onHostVisibilityChanged(visible),
    );
    return c;
  }
}
