import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/map/map_layers_sheet.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/components/navigation/nav_ready_card.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show ActivitySegmentSummary, ActivitySportMode;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/climb_segment_detector.dart'
    show ActiveClimbProgress, UpcomingWaypoint;
import 'package:hiiko/util/navigation/gps_health_watchdog.dart'
    show GpsHealthSnapshot;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ScreenTimeoutMode;

class NavBottomSheetHost extends StatelessWidget {
  const NavBottomSheetHost({
    super.key,
    required this.sheetController,
    required this.sheetElevationToggle,
    required this.liveSync,
    required this.trackProgress,
    required this.currentSnaps,
    required this.isRecording,
    required this.unit,
    required this.ro,
    required this.trailAsync,
    required this.navProviderInstance,
    required this.statsProviderInstance,
    required this.powerStateListenable,
    required this.gpsHealthListenable,
    required this.verticalAccuracyMListenable,
    required this.barometerActiveListenable,
    required this.screenTimeoutModeListenable,
    required this.activeClimbProgressListenable,
    required this.upcomingWaypointsListenable,
    required this.sportMode,
    required this.winterSummaryListenable,
    required this.onLiftListenable,
    required this.currentSpeedKmhListenable,
    required this.localizations,
    required this.onToggleScreenTimeoutMode,
    required this.onUpcomingWaypointTap,
    required this.onPinHighlight,
    required this.onClearOffTrailNotification,
    required this.onOpenOffTrailSheet,
    required this.onTogglePause,
    required this.onConfirmExit,
    required this.onDismissActiveClimb,
    required this.onOpenPeakFinder,
    required this.onOpenMenu,
    required this.onStatusStripHeightChanged,
    this.currentAltitudeMListenable,
    this.myActiveSosListenable,
    this.warmupStateListenable,
    this.isModalSheetOpenListenable,
  });

  final DraggableScrollableController sheetController;
  final NavSheetElevationToggleController sheetElevationToggle;
  final NavLiveSyncController liveSync;
  final NavTrackProgressController trackProgress;
  final NavSheetSnaps Function() currentSnaps;
  final bool isRecording;
  final String unit;
  final bool ro;
  final AsyncValue<Trail> trailAsync;
  final NavigationProvider navProviderInstance;
  final NavigationStatsNotifierProvider statsProviderInstance;
  final ValueListenable<MountainPowerState> powerStateListenable;
  final ValueListenable<GpsHealthSnapshot> gpsHealthListenable;
  final ValueListenable<double?> verticalAccuracyMListenable;
  final ValueListenable<bool> barometerActiveListenable;
  final ValueListenable<ScreenTimeoutMode> screenTimeoutModeListenable;
  final ValueListenable<ActiveClimbProgress?> activeClimbProgressListenable;
  final ValueListenable<List<UpcomingWaypoint>> upcomingWaypointsListenable;
  final ActivitySportMode sportMode;
  final ValueListenable<ActivitySegmentSummary> winterSummaryListenable;
  final ValueListenable<bool> onLiftListenable;
  final ValueListenable<double?> currentSpeedKmhListenable;
  final ValueListenable<double?>? currentAltitudeMListenable;
  final ValueListenable<SosAlertModel?>? myActiveSosListenable;
  final ValueListenable<({bool locked, int count, int total})>?
  warmupStateListenable;
  final ValueListenable<bool>? isModalSheetOpenListenable;
  final AppLocalizations localizations;
  final VoidCallback onToggleScreenTimeoutMode;
  final ValueChanged<UpcomingWaypoint> onUpcomingWaypointTap;
  final VoidCallback? onPinHighlight;
  final VoidCallback onClearOffTrailNotification;
  final VoidCallback onOpenOffTrailSheet;
  final VoidCallback onTogglePause;
  final VoidCallback onConfirmExit;
  final VoidCallback onDismissActiveClimb;
  final Future<void> Function() onOpenPeakFinder;
  final VoidCallback onOpenMenu;
  final ValueChanged<double> onStatusStripHeightChanged;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[
        sheetElevationToggle,
        liveSync.activeHikers30m,
        trackProgress.solarForecastListenable,
        trackProgress.offTrailListenable,
        trackProgress.farPreviewDistanceM,
        trackProgress.showingAccessRouteListenable,
      ]),
      builder: (context, _) {
        final liveSnaps = currentSnaps();
        return NavStatsSheet(
          sheetController: sheetController,
          sheetMinSize: liveSnaps.min,
          statsSnapSize: liveSnaps.stats,
          elevationSheetSize: liveSnaps.elevation,
          sheetAtElevationSize: sheetElevationToggle.sheetAtElevationSize,
          showingElevation: sheetElevationToggle.showingElevation,
          isRecording: isRecording,
          unit: unit,
          isRo: ro,
          trailAsync: trailAsync,
          navProviderInstance: navProviderInstance,
          statsProviderInstance: statsProviderInstance,
          activeHikersListenable: liveSync.activeHikers30m,
          powerStateListenable: powerStateListenable,
          farPreviewDistanceListenable: trackProgress.farPreviewDistanceM,
          offTrailListenable: trackProgress.offTrailListenable,
          gpsSignalStateListenable: trackProgress.gpsSignalState,
          effectiveGpsAccuracyListenable: trackProgress.effectiveGpsAccuracy,
          gpsHealthListenable: gpsHealthListenable,
          verticalAccuracyMListenable: verticalAccuracyMListenable,
          barometerActiveListenable: barometerActiveListenable,
          screenTimeoutModeListenable: screenTimeoutModeListenable,
          onToggleScreenTimeoutMode: onToggleScreenTimeoutMode,
          activeClimbProgressListenable: activeClimbProgressListenable,
          upcomingWaypointsListenable: upcomingWaypointsListenable,
          onUpcomingWaypointTap: onUpcomingWaypointTap,
          onPinHighlight: onPinHighlight,
          sportMode: sportMode,
          winterSummaryListenable: winterSummaryListenable,
          onLiftListenable: onLiftListenable,
          accessRouteLoadingListenable: trackProgress.accessRouteLoading,
          etaListenable: trackProgress.etaListenable,
          solarForecastListenable: trackProgress.solarForecastListenable,
          liveTrackMeters: trackProgress.liveTrackMeters,
          offTrailChartSpots: trackProgress.offTrailChartSpots,
          showingAccessRoute: trackProgress.showingAccessRoute,
          onToggleAccessRoute: trackProgress.toggleFarPreviewAccessRoute,
          onSnoozeOffTrail: () {
            trackProgress.snoozeOffTrail();
            onClearOffTrailNotification();
          },
          onOpenOffTrailSheet: onOpenOffTrailSheet,
          onTogglePause: onTogglePause,
          onConfirmExit: onConfirmExit,
          onToggleElevation: () {
            if (sheetElevationToggle.showingElevation) {
              onDismissActiveClimb();
            }
            final live = currentSnaps();
            sheetElevationToggle.toggle(
              sheetController: sheetController,
              elevationSheetSize: live.elevation,
              statsSnapSize: live.stats,
            );
          },
          onOpenMapLayers: () =>
              showMapLayersSheet(context, showTerrainSafetyLayers: true),
          onOpenPeakFinder: onOpenPeakFinder,
          onOpenMenu: onOpenMenu,
          currentSpeedKmhListenable: currentSpeedKmhListenable,
          currentAltitudeMListenable: currentAltitudeMListenable,
          onStatusStripHeightChanged: onStatusStripHeightChanged,
          myActiveSosListenable: myActiveSosListenable,
          warmupStateListenable: warmupStateListenable,
          isModalSheetOpenListenable: isModalSheetOpenListenable,
        );
      },
    );
  }
}

/// D01 pre-start single white bottom sheet overlay.
class NavReadyCardOverlay extends ConsumerWidget {
  const NavReadyCardOverlay({
    super.key,
    required this.bottomInset,
    required this.topInset,
    required this.screenHeight,
    required this.effectiveGpsAccuracyListenable,
    required this.trailAsync,
    required this.unit,
    required this.activeTrailId,
    required this.batteryPercent,
    required this.localizations,
    required this.onDismiss,
    this.showPermissionsPrompt = false,
    this.onRequestPermissions,
    this.onOpenTrail,
  });

  final double bottomInset;
  final double topInset;
  final double screenHeight;
  final ValueListenable<double> effectiveGpsAccuracyListenable;
  final AsyncValue<Trail> trailAsync;
  final String unit;
  final String activeTrailId;
  final int? batteryPercent;
  final AppLocalizations localizations;
  final VoidCallback onDismiss;
  final bool showPermissionsPrompt;
  final VoidCallback? onRequestPermissions;
  final VoidCallback? onOpenTrail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: ValueListenableBuilder<double>(
        valueListenable: effectiveGpsAccuracyListenable,
        builder: (context, acc, _) {
          final trail = trailAsync.value;
          final summaryParts = <String>[
            if (trail != null && trail.distance > 0)
              formatDistance(
                trail.distance,
                unit: unit,
                locale: localizations.localeName,
              ),
            if (trail != null && trail.elevationGain > 0)
              '↑ ${formatElevation(trail.elevationGain, unit: unit)}',
          ];
          final isOffline = ref
              .watch(downloadedTrailIdsProvider)
              .contains(activeTrailId);
          return NavReadyCard(
            trail: trail,
            unit: unit,
            trailName: (trail?.name ?? '').trim().isNotEmpty
                ? trail!.name
                : localizations.route_switch_destination_fallback,
            statsSummary: summaryParts.join(' · '),
            gpsAccuracyM: acc.isFinite && acc > 0 ? acc.round() : null,
            batteryPercent: batteryPercent,
            availableOffline: isOffline,
            showPermissionsPrompt: showPermissionsPrompt,
            onRequestPermissions: onRequestPermissions,
            onOpenTrail: onOpenTrail,
            onStart: onDismiss,
          );
        },
      ),
    );
  }
}
