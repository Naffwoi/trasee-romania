import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show smartOutdoorPrefsProvider;
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_lock_screen_presenter.dart';
import 'package:hiiko/services/navigation/nav_route_switch_coordinator.dart';
import 'package:hiiko/services/navigation/nav_screen_coordinators.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/offline_voice_coach.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/power/step_permission_prompt.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/store/active_navigation_store.dart' as active_nav;
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';
import 'package:hiiko/util/navigation/return_to_start_detector.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/turn_screen_wake_controller.dart';
import 'package:hiiko/util/navigation/voice_cue_planner.dart';
import 'package:objectbox/objectbox.dart';

({
  StreamSubscription<OffTrailNotificationAction> offTrailActionSub,
  VoidCallback nearbyPromptBgListener,
  VoidCallback lockScreenSyncListener,
})
startNavInitFlows({
  required NavScreenCoordinators c,
  required WidgetRef ref,
  required BuildContext Function() contextGetter,
  required bool Function() isMounted,
  required String trailId,
  required NavigateResponse response,
  required ActiveNavigationEntity? resumeSession,
  required bool isRecording,
  required geo.Position? initialPosition,
  required NavResumeSeeds resumeSeeds,
  required NavSessionPersistence sessionPersistence,
  required NavigationProvider navProviderInstance,
  required NavigationStatsNotifierProvider statsProviderInstance,
  required NavigationStatsNotifier statsNotifier,
  required NavAlertNotificationService alertNotificationService,
  required DraggableScrollableController sheetController,
  required ValueNotifier<double?> miniBarDistanceM,
  required String Function() localeCode,
  required void Function(String code) setLocaleCode,
  required void Function(TrailLiveService? service) setLiveService,
  required void Function(List<double> starts) setBaseManeuverStarts,
  required void Function(int idx) setLatestProviderManeuverIndex,
}) {
  c.trackProgress.activeRouteOverride.addListener(
    c.routeSwitch.onActiveRouteOverrideChanged,
  );
  c.trackProgress.displayPosition.addListener(
    c.pipeline.onDisplayPositionChanged,
  );
  c.trackProgress.etaListenable.addListener(
    c.alertsWeather.evaluateSunsetAlert,
  );
  c.trackProgress.solarForecastListenable.addListener(
    c.alertsWeather.evaluateSunsetAlert,
  );
  c.trackProgress.progressListenable.addListener(
    c.alertsWeather.evaluateRidgeEnvironmentAlerts,
  );
  c.trackProgress.etaListenable.addListener(
    c.alertsWeather.evaluateRidgeEnvironmentAlerts,
  );
  c.trackProgress.progressListenable.addListener(
    c.junctions.evaluateJunctionAlternativesFromProgress,
  );
  if (!isRecording) {
    ref.listenManual<List<Trail>>(
      trailLibraryProvider,
      (_, _) => c.junctions.refreshLocalCatalogTrails(),
    );
  }

  void syncMiniBarDistance() {
    miniBarDistanceM.value = isRecording
        ? ref.read(statsProviderInstance).distanceMeters
        : c.trackProgress.etaListenable.value?.remainingDistanceM;
  }

  c.trackProgress.etaListenable.addListener(syncMiniBarDistance);
  ref.listenManual(statsProviderInstance, (_, _) => syncMiniBarDistance());
  syncMiniBarDistance();

  c.trackProgress.progressListenable.addListener(
    c.routeSwitch.syncSwitchedManeuverIndex,
  );
  if (resumeSession != null && !isRecording) {
    unawaited(c.routeSwitch.restoreSwitchedTrail());
  }

  c.pipeline.positionSource = TraceletPositionSource();
  c.pipeline.positionStream = c.pipeline.positionSource.stream;
  c.alertsWeather.lockScreenPresenter = NavLockScreenPresenter(
    positionSource: c.pipeline.positionSource,
    alertService: alertNotificationService,
    locale: c.alertsWeather.resolveLockScreenLocale(),
    finishPayload: isRecording || trailId.isEmpty ? null : '/trail/$trailId',
  );
  final offTrailActionSub = NavAlertNotificationService.offTrailActions.listen(
    c.offTrailVoice.onOffTrailNotificationAction,
  );
  c.pipeline.motionChannel = MountainMotionChannel();
  c.pipeline.powerEngine = MountainPowerEngine(
    onStateChanged: (nextState) {
      c.pipeline.powerStateNotifier.value = nextState;
      c.pipeline.gpsWatchdog.onPowerStateChanged(
        nextState,
        c.pipeline.powerEngine.gpsTier,
      );
      statsNotifier.setStationary(c.pipeline.powerEngine.isStatsFrozen);
      c.pipeline.syncCompassSamplingRate();
      c.pipeline.syncCoasterTimer();
      c.pipeline.radioScheduler.updateState(
        isStationary: c.pipeline.powerEngine.isStationarySleep,
        expeditionMode: c.pipeline.powerEngine.effectiveExpeditionMode,
        sosActive: nextState == MountainPowerState.sosEmergencyMax,
      );
      if (nextState == MountainPowerState.stationaryCabanaSleep) {
        unawaited(c.pipeline.motionChannel.armStationaryWakeTrigger());
      } else {
        unawaited(c.pipeline.motionChannel.startStepMonitoring());
      }
    },
    onGpsTierChanged: (tier) {
      NavTrace.instance.event('tier', {
        'from': c.pipeline.positionSource.currentTier.name,
        'to': tier.name,
      });
      unawaited(c.pipeline.positionSource.applyGpsTier(tier));
    },
    onStatsFrozenChanged: (frozen) {
      statsNotifier.setStationary(frozen);
      if (!frozen) c.pipeline.dotHeld = false;
    },
    onGpsCheckRequested: () {
      NavTrace.instance.event('gps_check');
      unawaited(c.pipeline.positionSource.requestSingleFix());
    },
  );
  c.pipeline.powerEngine.setExpeditionMode(
    ref.read(expeditionBatteryModeProvider),
  );
  ref.listenManual(statsProviderInstance, fireImmediately: true, (prev, next) {
    c.pipeline.frozen = next.isPaused || next.isStationary;
    c.pipeline.latestWalkedDistanceM = next.distanceMeters;
    final baroActive = statsNotifier.baroAltitudeM != null;
    if (c.pipeline.barometerActiveNotifier.value != baroActive) {
      c.pipeline.barometerActiveNotifier.value = baroActive;
    }
    c.lifecycle.syncPauseOverlayTimer(next.isPaused);
    c.pipeline.syncCoasterTimer();
  });
  ref.listenManual(trailLiveServiceProvider, fireImmediately: true, (_, next) {
    setLiveService(next);
  });

  c.pipeline.radioScheduler = RadioSyncScheduler(
    onCoalescedBurst: (ctx) => c.liveSync.executeCoalescedRadioBurst(ctx),
  );
  c.sos.initListeners();
  final nearbyPromptBgListener = c.alertsWeather.onNearbyPromptChanged;
  c.liveSync.nearbyPromptReport.addListener(nearbyPromptBgListener);
  final lockScreenSyncListener = c.alertsWeather.syncLockScreenSnapshot;
  c.trackProgress.progressListenable.addListener(lockScreenSyncListener);
  c.trackProgress.offTrailListenable.addListener(lockScreenSyncListener);
  c.trackProgress.solarForecastListenable.addListener(lockScreenSyncListener);
  c.groupBle.initListeners(c.sosResponder);
  c.pipeline.radioScheduler.updateState(
    isOnline: ref.read(onlineStatusProvider),
    uiForeground: c.lifecycle.uiVisible,
    hasActiveGroup: c.liveSync.groupSession.value != null,
    isStationary: false,
    expeditionMode: c.pipeline.powerEngine.effectiveExpeditionMode,
    sosActive: false,
  );
  c.pipeline.radioScheduler.start();
  ref.listenManual(expeditionBatteryModeProvider, (_, enabled) {
    c.pipeline.powerEngine.setExpeditionMode(enabled);
    c.pipeline.syncCompassSamplingRate();
    c.pipeline.radioScheduler.updateState(
      expeditionMode: c.pipeline.powerEngine.effectiveExpeditionMode,
    );
  });
  c.groupBle.initGroupSessionSync();
  c.pipeline.gpsWatchdog = GpsHealthWatchdog(
    onRestartLocationRequested: c.pipeline.handleWatchdogRestartRequested,
    onBatterySaverBlockingNotify: c.pipeline.handleBatterySaverBlockingNotify,
  );
  c.pipeline.gpsWatchdog.start();
  c.pipeline.gpsWatchdog.snapshotNotifier.addListener(
    c.offTrailVoice.onWatchdogSnapshotForVoice,
  );
  c.offTrailVoice.voicePlanner = VoiceCuePlanner(localeCode: localeCode());
  c.offTrailVoice.voiceCoach = OfflineVoiceCoach();

  initSmartOutdoorFeatures(
    c: c,
    ref: ref,
    response: response,
    resumeSeeds: resumeSeeds,
    navProviderInstance: navProviderInstance,
    alertNotificationService: alertNotificationService,
    sheetController: sheetController,
    setBaseManeuverStarts: setBaseManeuverStarts,
    setLatestProviderManeuverIndex: setLatestProviderManeuverIndex,
  );

  c.trackProgress.progressListenable.addListener(
    c.offTrailVoice.onProgressVoiceTick,
  );
  c.trackProgress.wrongDirectionPrompt.addListener(
    c.offTrailVoice.onWrongDirectionChanged,
  );
  c.pipeline.startMotionAndWatchdogTimers();
  ref.listenManual(onlineStatusProvider, (prev, next) {
    c.pipeline.radioScheduler.updateState(isOnline: next);
    if (next && prev == false) {
      unawaited(c.groupBle.flushSosOutboxAndRelayQueue());
      c.alertsWeather.fetchTrailEnvironmentIfNeeded();
      if (c.lifecycle.uiVisible) {
        final curFix = c.pipeline.currentGeoFix();
        if (curFix != null && c.liveSync.firstHeartbeatSent) {
          c.liveSync.connectLiveSse(curFix);
        }
      }
    }
  });
  if (resumeSession == null) {
    sessionPersistence.clear();
    c.lifecycle.persistNow(force: true);
  }
  sessionPersistence.startPeriodic(
    const Duration(seconds: 10),
    c.lifecycle.capturePersistSnapshot,
  );
  c.pipeline.syncCoasterTimer();
  WidgetsBinding.instance.addPostFrameCallback((_) async {
    if (!isMounted()) return;
    final ctx = contextGetter();
    final localizations = AppLocalizations.of(ctx)!;
    setLocaleCode(localizations.localeName);
    await c.pipeline.positionSource.start(
      notificationTitle: localizations.location_tracking_notification_title,
      notificationText: c.pipeline.notificationText(localizations),
      seed: initialPosition,
    );
    unawaited(c.groupBle.initBleAndRestoreSosOutbox());
    if (isRecording) return;
    c.liveSync.fetchInitialTrailLiveSummary();
    c.alertsWeather.fetchTrailEnvironmentIfNeeded();
    final trail = await ref
        .read(trailProvider(trailId).future)
        .then<Trail?>((trail) => trail, onError: (_) => null);
    if (!isMounted() || trail == null) return;
    c.routeSwitch.initTrailNavigation(trail);
    final name = c.trackProgress.activeTrailName ?? trail.name;
    if (name.isEmpty) return;
    await c.pipeline.positionSource.setNotificationText(
      localizations.location_tracking_notification_text_navigating(name),
    );
  });
  c.pipeline.initFixPipeline(recordingCosting: resumeSeeds.recordingCosting);
  unawaited(NavTrace.instance.start());
  WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!isMounted()) return;
    unawaited(askStepPermissionOnce(contextGetter(), c.pipeline.motionChannel));
  });
  c.pipeline.subscribeToPositionStream();
  c.pipeline.syncCompassSamplingRate();

  return (
    offTrailActionSub: offTrailActionSub,
    nearbyPromptBgListener: nearbyPromptBgListener,
    lockScreenSyncListener: lockScreenSyncListener,
  );
}

void initSmartOutdoorFeatures({
  required NavScreenCoordinators c,
  required WidgetRef ref,
  required NavigateResponse response,
  required NavResumeSeeds resumeSeeds,
  required NavigationProvider navProviderInstance,
  required NavAlertNotificationService alertNotificationService,
  required DraggableScrollableController sheetController,
  required void Function(List<double> starts) setBaseManeuverStarts,
  required void Function(int idx) setLatestProviderManeuverIndex,
}) {
  final initialPrefs = ref.read(smartOutdoorPrefsProvider);
  c.offTrailVoice.outdoorPrefs = initialPrefs;
  c.offTrailVoice.voiceCoachEnabledNotifier.value =
      initialPrefs.voiceCoachEnabled;
  if (initialPrefs.voiceCoachEnabled) {
    unawaited(c.offTrailVoice.ensureVoiceCoachReady());
  }
  c.offTrailVoice.screenTimeoutModeNotifier.value =
      initialPrefs.screenTimeoutMode;
  setBaseManeuverStarts(
    NavRouteSwitchCoordinator.maneuverStartMetersForResponse(response),
  );
  c.climbs.turnWakeController = TurnScreenWakeController(
    initialMode: initialPrefs.screenTimeoutMode,
    motionChannel: c.pipeline.motionChannel,
    notificationService: alertNotificationService,
  );
  unawaited(c.climbs.turnWakeController.start());
  final seedBreadcrumb = resumeSeeds.breadcrumb;
  final seedStart = (seedBreadcrumb != null && seedBreadcrumb.isNotEmpty)
      ? seedBreadcrumb.first
      : null;
  c.alertsWeather.returnToStartDetector = ReturnToStartDetector(
    startLat: seedStart?.lat,
    startLon: seedStart?.lon,
  );
  c.alertsWeather.driveAwayDetector.reset();
  c.alertsWeather.driveAwayReminderVisible.value = false;
  if (initialPrefs.preferredSportMode.isWinterSnow &&
      seedBreadcrumb != null &&
      seedBreadcrumb.length >= 2) {
    c.climbs.refreshWinterSummary(seedBreadcrumb, force: true);
  }
  c.trackProgress.offTrailListenable.addListener(c.climbs.evaluateTurnWake);
  sheetController.addListener(c.climbs.onSheetExtentChanged);
  ref.listenManual<int>(
    navProviderInstance.select((s) => s.currentManeuverIndex),
    fireImmediately: true,
    (_, next) => setLatestProviderManeuverIndex(next),
  );
  ref.listenManual<SmartOutdoorPrefs>(
    smartOutdoorPrefsProvider,
    (_, next) => c.offTrailVoice.applyOutdoorPrefs(next),
  );
}

void disposeNavCoordinators({
  required NavScreenCoordinators c,
  required Store store,
  required DemTileGrid demGrid,
  required TileProxyServer? tileProxyServer,
  required TrailLiveService? liveService,
  required NavSessionPersistence sessionPersistence,
  required NavAlertNotificationService alertNotificationService,
  required NavSheetElevationToggleController sheetElevationToggle,
  required DraggableScrollableController sheetController,
  required StreamSubscription<OffTrailNotificationAction>? offTrailActionSub,
  required VoidCallback? lockScreenSyncListener,
  required VoidCallback? nearbyPromptBgListener,
}) {
  c.trackProgress.progressListenable.removeListener(
    c.routeSwitch.syncSwitchedManeuverIndex,
  );
  c.pipeline.gpsWatchdog.snapshotNotifier.removeListener(
    c.offTrailVoice.onWatchdogSnapshotForVoice,
  );
  c.trackProgress.progressListenable.removeListener(
    c.offTrailVoice.onProgressVoiceTick,
  );
  c.trackProgress.offTrailListenable.removeListener(c.climbs.evaluateTurnWake);
  c.trackProgress.wrongDirectionPrompt.removeListener(
    c.offTrailVoice.onWrongDirectionChanged,
  );
  sheetController.removeListener(c.climbs.onSheetExtentChanged);
  if (lockScreenSyncListener != null) {
    c.trackProgress.progressListenable.removeListener(lockScreenSyncListener);
    c.trackProgress.offTrailListenable.removeListener(lockScreenSyncListener);
    c.trackProgress.solarForecastListenable.removeListener(
      lockScreenSyncListener,
    );
  }
  if (nearbyPromptBgListener != null) {
    c.liveSync.nearbyPromptReport.removeListener(nearbyPromptBgListener);
  }
  c.trackProgress.activeRouteOverride.removeListener(
    c.routeSwitch.onActiveRouteOverrideChanged,
  );
  c.trackProgress.displayPosition.removeListener(
    c.pipeline.onDisplayPositionChanged,
  );
  c.trackProgress.etaListenable.removeListener(
    c.alertsWeather.evaluateSunsetAlert,
  );
  c.trackProgress.solarForecastListenable.removeListener(
    c.alertsWeather.evaluateSunsetAlert,
  );
  c.trackProgress.progressListenable.removeListener(
    c.alertsWeather.evaluateRidgeEnvironmentAlerts,
  );
  c.trackProgress.etaListenable.removeListener(
    c.alertsWeather.evaluateRidgeEnvironmentAlerts,
  );
  c.trackProgress.progressListenable.removeListener(
    c.junctions.evaluateJunctionAlternativesFromProgress,
  );
  c.trackProgress.dispose();
  if (tileProxyServer != null &&
      identical(tileProxyServer.terrainDemGrid, demGrid)) {
    tileProxyServer.terrainDemGrid = null;
  }
  unawaited(demGrid.closeArchives());
  sessionPersistence.dispose();
  unawaited(offTrailActionSub?.cancel());
  c.groupBle.dispose();
  c.sos.dispose();
  c.rescue.dispose();
  c.liveSync.dispose();
  if (active_nav.read(store) == null) {
    if (liveService != null && liveService.isConfigured) {
      unawaited(liveService.clearHeartbeat());
    }
  }
  c.cameraFollow.dispose();
  sheetElevationToggle.dispose();
  unawaited(
    active_nav.read(store) != null
        ? c.pipeline.positionSource.detach()
        : c.pipeline.positionSource.dispose(),
  );
  unawaited(alertNotificationService.clearOffTrail());
  unawaited(alertNotificationService.clearSunset());
  c.junctions.dispose();
  c.alertsWeather.dispose();
  c.climbs.dispose();
  c.offTrailVoice.dispose();
  c.pipeline.dispose();
  c.lifecycle.dispose();
  c.mapInteraction.dispose();
}
