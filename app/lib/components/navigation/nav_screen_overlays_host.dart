import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/base/hiiko_attribution.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/components/map/salvamont_map_layer.dart';
import 'package:hiiko/components/map/trail_layer.dart';
import 'package:hiiko/components/navigation/nav_bottom_sheet_host.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/components/navigation/nav_live_overlays.dart';
import 'package:hiiko/components/navigation/nav_map_marker_layers.dart';
import 'package:hiiko/components/navigation/nav_map_overlays_layer.dart';
import 'package:hiiko/components/navigation/nav_pause_overlay.dart';
import 'package:hiiko/components/navigation/nav_ready_card.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_solar_overlays.dart';
import 'package:hiiko/components/navigation/nav_sunset_alert_card.dart';
import 'package:hiiko/components/navigation/nav_top_banners_overlay.dart';
import 'package:hiiko/components/trail/waypoint_sheet.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_screen_coordinators.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show ActivitySportMode;
import 'package:hiiko/util/map/romania_bounds.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show estimateReturnDescentDuration;
import 'package:hiiko/util/navigation/sunset_alert_gate.dart';
import 'package:maplibre/maplibre.dart' as ml;

List<Widget> buildNavScreenStackChildren({
  required BuildContext context,
  required WidgetRef ref,
  required NavScreenCoordinators c,
  required bool Function() isMounted,
  required void Function(void Function()) setStateFn,
  required bool isRecording,
  required String styleJson,
  required AsyncValue<Trail> trailAsync,
  required UserEntity? user,
  required AppLocalizations localizations,
  required String unit,
  required bool ro,
  required ActivitySportMode sportMode,
  required bool isPaused,
  required int currentIndex,
  required List<NavigateManeuver> maneuvers,
  required double screenHeight,
  required double bottomInset,
  required double topInset,
  required double sheetMinSize,
  required NavSheetSnaps Function() currentSnaps,
  required NavSheetElevationToggleController sheetElevationToggle,
  required DraggableScrollableController sheetController,
  required ValueNotifier<double> bannerHeightNotifier,
  required Listenable rightControlsListenable,
  required NavigationProvider navProviderInstance,
  required NavigationStatsNotifierProvider statsProviderInstance,
  required NavigationStatsNotifier statsNotifier,
  required NavSessionPersistence sessionPersistence,
  required NavAlertNotificationService navAlertNotificationService,
  required bool batteryWarningBannerDismissed,
  required VoidCallback onDismissBatteryWarning,
  required bool showReadyCard,
  required VoidCallback onDismissReadyCard,
  required Future<void> Function() onPinHighlightPressed,
  required ValueChanged<double> onStatusStripHeightChanged,
  bool showPermissionsPrompt = false,
  VoidCallback? onRequestPermissions,
  VoidCallback? onOpenTrailFromReady,
  ValueListenable<bool>? isModalSheetOpenListenable,
}) {
  final navStats = ref.watch(statsProviderInstance);
  final trailName = trailAsync.value?.name;

  return [
    SizedBox.expand(
      key: const ValueKey('nav-map-slot'),
      child: !c.lifecycle.hostVisible
          ? null
          : Listener(
              onPointerDown: (_) => c.mapInteraction.activePointers++,
              onPointerUp: (_) => c.mapInteraction.activePointers =
                  (c.mapInteraction.activePointers - 1).clamp(0, 10),
              onPointerCancel: (_) => c.mapInteraction.activePointers =
                  (c.mapInteraction.activePointers - 1).clamp(0, 10),
              child: ml.MapLibreMap(
                options: c.mapInteraction.mapOptions ??= ml.MapOptions(
                  initStyle: styleJson,
                  initCenter: c.mapInteraction.mapInitCenter(),
                  initZoom: 15,
                  minZoom: kRomaniaMinZoom,
                  maxBounds: romaniaCameraBounds(),
                  androidForegroundLoadColor: Theme.of(
                    context,
                  ).colorScheme.surface,
                  androidTextureMode: false,
                  androidMode: ml.AndroidPlatformViewMode.hc,
                ),
                onMapCreated: c.mapInteraction.onMapCreated,
                onStyleLoaded: c.mapInteraction.handleStyleLoadedCallback,
                onEvent: c.mapInteraction.onMapEvent,
                children: [
                  if (trailAsync.value?.expand?.gpx != null)
                    TrailMarkerLayer(
                      trail: trailAsync.value!,
                      selectedWaypoint: c.mapInteraction.selectedWaypoint,
                      onWaypointTap: c.mapInteraction.onWaypointSelected,
                    ),
                  NavLiveCommunityMarkerLayer(
                    reports: c.liveSync.liveReports,
                    sosAlerts: c.sos.nearbySosAlerts,
                    groupSession: c.liveSync.groupSession,
                    selectedGroupMember: c.liveSync.selectedGroupMember,
                    userAlongTrackM: c.trackProgress.liveTrackMeters,
                    userPosition: c.cameraFollow.currentPosition,
                    isRo: ro,
                    serverClockOffset: () => c.sos.serverClockOffset,
                    onReportTap: c.liveSync.onReportMarkerTapped,
                    onSosTap: c.sos.onSosMarkerTapped,
                    onGroupMemberTap: c.groupBle.onGroupMemberTapped,
                  ),
                  SalvamontMapLayer(
                    isRo: ro,
                    onRouteToPoint: c.rescue.handleRouteToSalvamontBase,
                  ),
                  NavLocationMarkerLayer(
                    position: c.cameraFollow.currentPosition,
                    headingListenable: c.cameraFollow.headingNotifier,
                    headingUp: c.cameraFollow.headingUp,
                    mapBearing: c.cameraFollow.mapBearing,
                  ),
                  HiikoAttribution(
                    alignment: Alignment.bottomLeft,
                    padding: EdgeInsets.only(
                      left: 10,
                      bottom: screenHeight * sheetMinSize,
                    ),
                  ),
                ],
              ),
            ),
    ),
    NavTopBannersOverlay(
      isRecording: isRecording,
      showReadyCard: showReadyCard,
      isPaused: isPaused,
      statsProviderInstance: statsProviderInstance,
      destinationLabel: trailName,
      unit: unit,
      ro: ro,
      localizations: localizations,
      isOnline: ref.watch(onlineStatusProvider),
      maneuvers: maneuvers,
      currentIndex: currentIndex,
      hasSynthesizedAlternateManeuvers:
          c.routeSwitch.hasSynthesizedAlternateManeuvers,
      hasSavableTrack: c.lifecycle.hasSavableTrack(),
      savingTrack: c.lifecycle.savingTrack,
      sheetElevationToggle: sheetElevationToggle,
      trackProgress: c.trackProgress,
      headingNotifier: c.cameraFollow.headingNotifier,
      fallbackHeading: () => c.cameraFollow.smoothedHeading,
      activeHikersListenable: c.liveSync.activeHikers30m,
      junctionAlternativesListenable: c.junctions.junctionAlternatives,
      selectedJunctionAltListenable: c.junctions.selectedJunctionAlt,
      activeSunsetAlertListenable: c.alertsWeather.activeSunsetAlert,
      activeRidgeWindCardListenable: c.alertsWeather.activeRidgeWindCard,
      activeFreezingChipListenable: c.alertsWeather.activeFreezingChip,
      activeSummitCardListenable: c.alertsWeather.activeSummitCard,
      liveActionBusyListenable: c.liveSync.liveActionBusy,
      myActiveSosListenable: c.sos.myActiveSos,
      nearbySosAlertsListenable: c.sos.nearbySosAlerts,
      rescueRouteListenable: c.rescue.rescueRouteNotifier,
      currentPositionListenable: c.cameraFollow.currentPosition,
      resendPendingListenable: c.sos.sosResendPending,
      sosSendFailedListenable: c.sos.sosSendFailed,
      envHazardsListenable: c.liveSync.liveEnvHazards,
      warmupStateListenable: c.pipeline.warmupStateNotifier,
      gpsSnapshotListenable: c.pipeline.gpsWatchdog.snapshotNotifier,
      batteryWarningDismissed: batteryWarningBannerDismissed,
      returnToStartVisibleListenable:
          c.alertsWeather.returnToStartReminderVisible,
      driveAwayVisibleListenable: c.alertsWeather.driveAwayReminderVisible,
      onBannerHeightChanged: (height) {
        if (!isMounted()) return;
        if ((height - bannerHeightNotifier.value).abs() > 0.5) {
          bannerHeightNotifier.value = height;
        }
      },
      onRouteSwitchAccepted: c.junctions.onRouteSwitchAccepted,
      onRouteSwitchKept: c.junctions.onRouteSwitchKept,
      onOfflineAlternateYes: c.junctions.onOfflineAlternateYes,
      onOfflineAlternateNo: c.junctions.onOfflineAlternateNo,
      onSwitchToCatalogTrail: c.junctions.onSwitchToCatalogTrail,
      onWrongDirectionReversed: () => c.junctions.onWrongDirectionReversed(
        trail: trailAsync.value,
        activeGpxOverride: c.routeSwitch.activeGpxOverride,
        activeWaypointsOverride: c.routeSwitch.activeWaypointsOverride,
      ),
      onWrongDirectionKept: c.junctions.onWrongDirectionKept,
      onSaveRecordedTrack: () => c.lifecycle.saveRecordedTrack(context),
      onLeaveNavigation: () {
        sessionPersistence.clear();
        c.lifecycle.endHostedSession();
      },
      onDismissFreezingChip: () =>
          c.alertsWeather.activeFreezingChip.value = false,
      onSelectJunctionAlternative: c.junctions.selectJunctionAlternative,
      onBypassRidge: (alt) {
        c.alertsWeather.activeRidgeWindCard.value = null;
        unawaited(c.junctions.onSwitchToCatalogTrail(alt.trail));
      },
      onAcknowledgeRidgeWind: () =>
          c.alertsWeather.activeRidgeWindCard.value = null,
      onDismissSunset: () {
        c.alertsWeather.activeSunsetAlert.value = null;
        unawaited(navAlertNotificationService.clearSunset());
      },
      onSnoozeSunset30m: () {
        c.alertsWeather.sunsetAlertGate.snooze(const Duration(minutes: 30));
        c.alertsWeather.activeSunsetAlert.value = null;
        unawaited(navAlertNotificationService.clearSunset());
      },
      onSummitTakePhoto: () => c.alertsWeather.onSummitTakePhoto(context),
      onDismissSummitCard: () => c.alertsWeather.activeSummitCard.value = null,
      onResolveMySos: c.sos.handleResolveMySos,
      onRespondComing: c.sosResponder.handleRespondComing,
      onCancelRespond: c.sosResponder.handleCancelRespond,
      onResendMySos: () => unawaited(c.sos.sosController.resend()),
      onDismissSosFailed: c.sos.sosController.dismissFailure,
      onDismissEnvHazard: c.liveSync.dismissEnvHazard,
      onDismissBatteryWarning: onDismissBatteryWarning,
      onRequestIgnoreBatteryOptimizations: () => unawaited(
        c.pipeline.motionChannel.requestIgnoreBatteryOptimizations(),
      ),
      onReturnToStartKeepGoing: () {
        c.alertsWeather.returnToStartDetector.suppressForSession();
        c.alertsWeather.returnToStartReminderVisible.value = false;
      },
      onReturnToStartStopNow: () {
        c.alertsWeather.returnToStartDetector.suppressForSession();
        c.alertsWeather.returnToStartReminderVisible.value = false;
        c.lifecycle.confirmExit(context, localizations);
      },
      onDriveAwayDismiss: () {
        c.alertsWeather.driveAwayDetector.dismiss();
        c.alertsWeather.driveAwayReminderVisible.value = false;
      },
      onDriveAwayStopNow: () {
        c.alertsWeather.driveAwayDetector.dismiss();
        c.alertsWeather.driveAwayReminderVisible.value = false;
        c.lifecycle.confirmExit(context, localizations);
      },
    ),
    if (showReadyCard && !isPaused)
      Positioned(
        top: 0,
        left: 0,
        right: 0,
        child: ValueListenableBuilder<double>(
          valueListenable: c.trackProgress.effectiveGpsAccuracy,
          builder: (context, acc, _) {
            final hasGoodGps = acc.isFinite && acc > 0 && acc <= 25;
            return NavReadyTopBar(
              hasGoodGps: hasGoodGps,
              onBack: () {
                if (c.lifecycle.hasSavableTrack()) {
                  c.lifecycle.confirmExit(context, localizations);
                } else {
                  sessionPersistence.clear();
                  c.lifecycle.endHostedSession();
                }
              },
              onLayers: () =>
                  showMapLayersSheet(context, showTerrainSafetyLayers: true),
            );
          },
        ),
      ),
    if (!showReadyCard && !isPaused) ...[
      NavTerrainOverlays(
        bottomOffset: screenHeight * sheetMinSize + 14,
        isRo: ro,
        resolveCenter: c.mapInteraction.resolveTerrainCenter,
        simulatedSolarTimeListenable:
            c.mapInteraction.simulatedSolarTimeNotifier,
        onSolarTimeChanged: (nextTime, center) {
          c.mapInteraction.simulatedSolarTimeNotifier.value = nextTime;
          unawaited(
            c.mapInteraction.resyncTerrainIntel(
              solarTime: nextTime,
              center: center,
            ),
          );
        },
      ),
      Positioned(
        left: 16,
        right: 16,
        bottom: screenHeight * sheetMinSize + 10,
        child: NavNearbyWazePromptOverlay(
          nearbyPromptReportListenable: c.liveSync.nearbyPromptReport,
          liveActionBusyListenable: c.liveSync.liveActionBusy,
          isRo: ro,
          onVote: c.mapInteraction.handleVoteReport,
          onClose: c.liveSync.dismissPromptReport,
        ),
      ),
      ValueListenableBuilder<SunsetAlertEvent?>(
        valueListenable: c.alertsWeather.activeSunsetAlert,
        builder: (context, sunsetEvent, _) {
          if (!isRecording && sunsetEvent != null) {
            final eta = c.trackProgress.etaListenable.value;
            final alongM =
                c.trackProgress.lastMatchedAlongTrackM ??
                c.trackProgress.liveTrackMeters.value ??
                0.0;
            final backtrackDescent = estimateReturnDescentDuration(
              c.trackProgress.navTrackPoints,
              alongM,
              paceFactor: eta?.paceFactor ?? 1.0,
            );
            final alts = c.junctions.junctionAlternatives.value;
            final shortestAlt = alts.isNotEmpty ? alts.first : null;
            final altSec = shortestAlt?.trail.duration.round() ?? 0;
            final Duration? altDuration =
                altSec > 0 ? Duration(seconds: altSec) : null;
            final Duration? descentDuration = backtrackDescent == null
                ? null
                : (altDuration != null && altDuration < backtrackDescent
                      ? altDuration
                      : backtrackDescent);
            return Positioned(
              left: 16,
              right: 16,
              bottom: bottomInset + 12,
              child: NavSunsetAlertCard(
                sunsetTime: sunsetEvent.sunsetTime.toLocal(),
                isAfterSunset: sunsetEvent.isAfterSunset,
                isRidgeSunset: sunsetEvent.isRidgeSunset,
                remainingDescentDuration: descentDuration,
                shortestDescentVia: shortestAlt?.trail.name,
                onShowDescent: () {
                  if (shortestAlt != null) {
                    unawaited(c.junctions.onSwitchToCatalogTrail(shortestAlt.trail));
                  }
                  c.alertsWeather.activeSunsetAlert.value = null;
                  unawaited(navAlertNotificationService.clearSunset());
                },
                onDismiss: () {
                  c.alertsWeather.activeSunsetAlert.value = null;
                  unawaited(navAlertNotificationService.clearSunset());
                },
                onSnooze30m: () {
                  c.alertsWeather.sunsetAlertGate.snooze(
                    const Duration(minutes: 30),
                  );
                  c.alertsWeather.activeSunsetAlert.value = null;
                  unawaited(navAlertNotificationService.clearSunset());
                },
              ),
            );
          }
          return NavBottomSheetHost(
            sheetController: sheetController,
            sheetElevationToggle: sheetElevationToggle,
            liveSync: c.liveSync,
            trackProgress: c.trackProgress,
            currentSnaps: currentSnaps,
            isRecording: isRecording,
            unit: unit,
            ro: ro,
            trailAsync: trailAsync,
            navProviderInstance: navProviderInstance,
            statsProviderInstance: statsProviderInstance,
            powerStateListenable: c.pipeline.powerStateNotifier,
            gpsHealthListenable: c.pipeline.gpsWatchdog.snapshotNotifier,
            verticalAccuracyMListenable: c.pipeline.verticalAccuracyNotifier,
            barometerActiveListenable: c.pipeline.barometerActiveNotifier,
            screenTimeoutModeListenable:
                c.offTrailVoice.screenTimeoutModeNotifier,
            activeClimbProgressListenable:
                c.climbs.activeClimbProgressNotifier,
            upcomingWaypointsListenable: c.climbs.upcomingWaypointsNotifier,
            sportMode: sportMode,
            winterSummaryListenable: c.climbs.winterSummaryNotifier,
            onLiftListenable: c.climbs.onLiftNotifier,
            currentSpeedKmhListenable: c.pipeline.currentSpeedKmhNotifier,
            currentAltitudeMListenable: c.pipeline.currentAltitudeMNotifier,
            myActiveSosListenable: c.sos.myActiveSos,
            warmupStateListenable: c.pipeline.warmupStateNotifier,
            isModalSheetOpenListenable: isModalSheetOpenListenable,
            localizations: localizations,
            onToggleScreenTimeoutMode: () =>
                unawaited(c.offTrailVoice.toggleScreenTimeoutMode()),
            onUpcomingWaypointTap: (upcoming) =>
                c.mapInteraction.onWaypointSelected(upcoming.waypoint),
            onPinHighlight:
                !isRecording &&
                    isLiveSummaryTrailId(c.routeSwitch.activeTrailId)
                ? () => unawaited(onPinHighlightPressed())
                : null,
            onClearOffTrailNotification: () =>
                unawaited(navAlertNotificationService.clearOffTrail()),
            onOpenOffTrailSheet: () =>
                unawaited(c.offTrailVoice.openOffTrailSheet()),
            onTogglePause: () {
              statsNotifier.togglePause();
              c.lifecycle.persistNow();
            },
            onConfirmExit: () =>
                c.lifecycle.confirmExit(context, localizations),
            onDismissActiveClimb: c.climbs.dismissActiveClimb,
            onOpenPeakFinder: () =>
                c.mapInteraction.openPeakFinderSheet(context),
            onOpenMenu: () =>
                c.mapInteraction.openNavMenu(context, localizations),
            onStatusStripHeightChanged: onStatusStripHeightChanged,
          );
        },
      ),
      if (isRecording)
        NavRecordingPinButton(
          bottomOffset: screenHeight * sheetMinSize + 12,
          onPressed: () => c.mapInteraction.openWazeReportSheet(context),
        ),
    ],
    NavRightControlsOverlay(
      listenable: rightControlsListenable,
      sheetController: sheetController,
      sheetMinSize: sheetMinSize,
      screenHeight: screenHeight,
      topInset: topInset,
      bottomInset: bottomInset,
      isRecording: isRecording,
      showReadyCard: showReadyCard,
      isPaused: isPaused,
      bannerHeightListenable: bannerHeightNotifier,
      compassBearingListenable: c.cameraFollow.compassBearingNotifier,
      voiceCoachEnabledListenable: c.offTrailVoice.voiceCoachEnabledNotifier,
      myActiveSosListenable: c.sos.myActiveSos,
      followEnabled: c.cameraFollow.followEnabled,
      localizations: localizations,
      onToggleVoiceCoach: c.offTrailVoice.toggleVoiceCoach,
      onCompassPressed: () {
        c.cameraFollow.toggleHeadingUp();
        c.pipeline.syncCompassSamplingRate();
      },
      onRecenterPressed: c.cameraFollow.onRecenter,
      onSosPressed: () => c.sos.onSosButtonPressed(context),
      groupSessionListenable: c.liveSync.groupSession,
      onGroupPressed: () => c.groupBle.openLiveGroupSheet(context),
      onLayersPressed: () =>
          showMapLayersSheet(context, showTerrainSafetyLayers: true),
    ),
    if (c.mapInteraction.selectedWaypoint != null)
      WaypointSheet(
        waypoint: c.mapInteraction.selectedWaypoint!,
        user: user,
        controller: c.mapInteraction.waypointSheetController,
        onClose: () {
          if (c.mapInteraction.selectedWaypoint != null && isMounted()) {
            setStateFn(() => c.mapInteraction.selectedWaypoint = null);
          }
        },
      ),
    if (showReadyCard && !isPaused)
      NavReadyCardOverlay(
        bottomInset: bottomInset,
        topInset: topInset,
        screenHeight: screenHeight,
        effectiveGpsAccuracyListenable: c.trackProgress.effectiveGpsAccuracy,
        trailAsync: trailAsync,
        unit: unit,
        activeTrailId: c.routeSwitch.activeTrailId,
        batteryPercent: c.pipeline.latestBatteryPercent,
        localizations: localizations,
        showPermissionsPrompt: showPermissionsPrompt,
        onRequestPermissions: onRequestPermissions,
        onOpenTrail: onOpenTrailFromReady,
        onDismiss: onDismissReadyCard,
      ),
    if (isPaused)
      Positioned.fill(
        child: ValueListenableBuilder<Duration>(
          valueListenable: c.lifecycle.pausedDurationNotifier,
          builder: (context, pausedDuration, _) => NavPauseOverlay(
            pausedDuration: pausedDuration,
            elapsedDuration: navStats.elapsed,
            distanceMeters: navStats.distanceMeters,
            elevationGainMeters: navStats.elevationGainMeters,
            unit: unit,
            onResume: () {
              statsNotifier.togglePause();
              c.lifecycle.persistNow();
            },
            onFinish: () => c.lifecycle.confirmExit(context, localizations),
          ),
        ),
      ),
    const NavSafeStartBanner(),
  ];
}
