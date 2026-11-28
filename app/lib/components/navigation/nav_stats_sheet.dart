import 'dart:async';

import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/gps_diagnostics_sheet.dart';
import 'package:hiiko/components/navigation/nav_banner.dart'
    show VerticalExtentObserver;
import 'package:hiiko/components/navigation/nav_elevation_panel.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/components/navigation/nav_stats_rows.dart';
import 'package:hiiko/components/navigation/nav_status_strip.dart';
import 'package:hiiko/components/navigation/ski_touring_stats_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show ActivitySegmentSummary, ActivitySportMode;
import 'package:hiiko/util/navigation/climb_segment_detector.dart'
    show ActiveClimbProgress, UpcomingWaypoint;
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart'
    show GpsHealthSnapshot;
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ScreenTimeoutMode;

export 'package:hiiko/components/navigation/nav_expanded_tools_row.dart'
    show
        NavExpandedToolsRow,
        NavHikersOnTrailPill,
        NavPinHighlightAction,
        NavToolTile;
export 'package:hiiko/components/navigation/nav_stats_rows.dart'
    show NavAdditionalStatsRow, NavPrimaryStatsRow, NavStatCell;

/// Draggable bottom stats & controls sheet for `NavigationScreen` (D2 & D11).
class NavStatsSheet extends StatelessWidget {
  const NavStatsSheet({
    super.key,
    required this.sheetController,
    required this.sheetMinSize,
    required this.statsSnapSize,
    required this.elevationSheetSize,
    required this.sheetAtElevationSize,
    required this.showingElevation,
    required this.isRecording,
    required this.unit,
    required this.isRo,
    required this.trailAsync,
    required this.navProviderInstance,
    required this.statsProviderInstance,
    required this.activeHikersListenable,
    required this.powerStateListenable,
    required this.farPreviewDistanceListenable,
    required this.offTrailListenable,
    required this.gpsSignalStateListenable,
    required this.effectiveGpsAccuracyListenable,
    required this.accessRouteLoadingListenable,
    required this.etaListenable,
    required this.solarForecastListenable,
    required this.liveTrackMeters,
    required this.offTrailChartSpots,
    required this.showingAccessRoute,
    required this.onToggleAccessRoute,
    required this.onSnoozeOffTrail,
    this.onOpenOffTrailSheet,
    this.onTogglePause,
    this.onConfirmExit,
    this.onToggleElevation,
    this.onOpenMapLayers,
    this.onOpenPeakFinder,
    this.onOpenMenu,
    this.currentSpeedKmhListenable,
    this.currentAltitudeMListenable,
    this.onStatusStripHeightChanged,
    this.gpsHealthListenable,
    this.verticalAccuracyMListenable,
    this.barometerActiveListenable,
    this.onOpenGpsDiagnostics,
    this.screenTimeoutModeListenable,
    this.onToggleScreenTimeoutMode,
    this.activeClimbProgressListenable,
    this.upcomingWaypointsListenable,
    this.onUpcomingWaypointTap,
    this.onPinHighlight,
    this.sportMode,
    this.winterSummaryListenable,
    this.onLiftListenable,
    this.myActiveSosListenable,
    this.warmupStateListenable,
    this.isModalSheetOpenListenable,
  });

  final ValueChanged<double>? onStatusStripHeightChanged;
  final VoidCallback? onOpenMenu;
  final ValueListenable<double?>? currentSpeedKmhListenable;
  final ValueListenable<double?>? currentAltitudeMListenable;
  final ValueListenable<GpsHealthSnapshot>? gpsHealthListenable;
  final ValueListenable<double?>? verticalAccuracyMListenable;
  final ValueListenable<bool>? barometerActiveListenable;
  final VoidCallback? onOpenGpsDiagnostics;
  final ValueListenable<ScreenTimeoutMode>? screenTimeoutModeListenable;
  final VoidCallback? onToggleScreenTimeoutMode;
  final ValueListenable<ActiveClimbProgress?>? activeClimbProgressListenable;
  final ValueListenable<List<UpcomingWaypoint>>? upcomingWaypointsListenable;
  final ValueChanged<UpcomingWaypoint>? onUpcomingWaypointTap;
  final VoidCallback? onPinHighlight;
  final ActivitySportMode? sportMode;
  final ValueListenable<ActivitySegmentSummary>? winterSummaryListenable;
  final ValueListenable<bool>? onLiftListenable;
  final ValueListenable<SosAlertModel?>? myActiveSosListenable;
  final ValueListenable<({bool locked, int count, int total})>?
  warmupStateListenable;
  final ValueListenable<bool>? isModalSheetOpenListenable;

  final DraggableScrollableController sheetController;
  final double sheetMinSize;
  final double statsSnapSize;
  final double elevationSheetSize;
  final bool sheetAtElevationSize;
  final bool showingElevation;
  final bool isRecording;
  final String unit;
  final bool isRo;
  final AsyncValue<Trail> trailAsync;
  final NavigationProvider navProviderInstance;
  final NavigationStatsNotifierProvider statsProviderInstance;
  final ValueListenable<int?> activeHikersListenable;
  final ValueListenable<MountainPowerState> powerStateListenable;
  final ValueListenable<double?> farPreviewDistanceListenable;
  final ValueListenable<OffTrailRerouteResult?> offTrailListenable;
  final ValueListenable<GpsSignalState> gpsSignalStateListenable;
  final ValueListenable<double> effectiveGpsAccuracyListenable;
  final ValueListenable<bool> accessRouteLoadingListenable;
  final ValueListenable<EtaSnapshot?> etaListenable;
  final ValueListenable<TrailSolarForecast?> solarForecastListenable;
  final ValueListenable<double?> liveTrackMeters;
  final ValueListenable<List<FlSpot>?> offTrailChartSpots;
  final bool showingAccessRoute;
  final VoidCallback onToggleAccessRoute;
  final VoidCallback onSnoozeOffTrail;
  final VoidCallback? onOpenOffTrailSheet;
  final VoidCallback? onTogglePause;
  final VoidCallback? onConfirmExit;
  final VoidCallback? onToggleElevation;
  final VoidCallback? onOpenMapLayers;
  final Future<void> Function()? onOpenPeakFinder;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final localizations = AppLocalizations.of(context)!;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final isDark = theme.brightness == Brightness.dark;
    final maxSize = elevationSheetSize;
    final elevationBoxHeight = computeNavElevationBoxHeight(
      screenWidth: MediaQuery.sizeOf(context).width,
      isRecording: isRecording,
      textScaler: MediaQuery.textScalerOf(context),
      textTheme: theme.textTheme,
    );

    final tonalBg = isDark ? tokens.surfaceElevated : HiikoTokens.sage;
    final finishBg = isDark ? tokens.inkPrimary : HiikoTokens.ink;
    final finishFg = isDark ? tokens.canvas : Colors.white;

    final primaryStatsRow = NavPrimaryStatsRow(
      key: const ValueKey('nav-primary-stats-row'),
      isRecording: isRecording,
      statsProviderInstance: statsProviderInstance,
      etaListenable: etaListenable,
      solarForecastListenable: solarForecastListenable,
      currentSpeedKmhListenable: currentSpeedKmhListenable,
      currentAltitudeMListenable: currentAltitudeMListenable,
      hasTrailingAction: false,
      localizations: localizations,
      unit: unit,
    );

    final Widget headerChip = VerticalExtentObserver(
      onHeightChanged: (h) => onStatusStripHeightChanged?.call(h),
      child: NavSheetHeaderStatusChip(
        gpsSignalStateListenable: gpsSignalStateListenable,
        effectiveGpsAccuracyListenable: effectiveGpsAccuracyListenable,
        myActiveSosListenable: myActiveSosListenable,
        gpsHealthListenable: gpsHealthListenable,
        solarForecastListenable: isRecording ? null : solarForecastListenable,
        warmupStateListenable: isRecording ? null : warmupStateListenable,
        isModalSheetOpenListenable: isModalSheetOpenListenable,
        onTapGpsDetails:
            onOpenGpsDiagnostics ??
            () {
              unawaited(
                GpsDiagnosticsSheet.show(
                  context,
                  snapshotListenable: gpsHealthListenable,
                  fallbackHorizontalAccuracyM:
                      effectiveGpsAccuracyListenable.value,
                  verticalAccuracyM: verticalAccuracyMListenable?.value,
                  barometerActive: barometerActiveListenable?.value,
                ),
              );
            },
      ),
    );

    return DraggableScrollableSheet(
      controller: sheetController,
      initialChildSize: sheetAtElevationSize
          ? elevationSheetSize
          : sheetMinSize,
      minChildSize: sheetMinSize,
      maxChildSize: maxSize,
      snap: true,
      snapSizes: [sheetMinSize, maxSize],
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
            border: Border(
              top: BorderSide(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 16,
                offset: const Offset(0, -4),
              ),
            ],
          ),
          child: SingleChildScrollView(
            controller: scrollController,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                // Sheet header: drag handle centered + optional single chip +
                // compact "…" menu trigger on right.
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 12, 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: tokens.hairlineBorder,
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      if (!isRecording || onOpenMenu != null)
                        Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Row(
                            children: [
                              Expanded(child: headerChip),
                              if (onOpenMenu != null)
                                SizedBox(
                                  width: 48,
                                  height: 48,
                                  child: IconButton(
                                    key: const ValueKey('nav-menu-btn'),
                                    tooltip: localizations.nav_menu_title,
                                    onPressed: onOpenMenu,
                                    padding: EdgeInsets.zero,
                                    icon: Icon(
                                      Icons.more_horiz_rounded,
                                      color: tokens.inkSecondary,
                                      size: 22,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),

                primaryStatsRow,

                if (!isRecording)
                  NavSunsetStat(
                    solarForecastListenable: solarForecastListenable,
                    etaListenable: etaListenable,
                  ),

                if (sportMode != null &&
                    sportMode!.isWinterSnow &&
                    winterSummaryListenable != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                    child: ListenableBuilder(
                      listenable: Listenable.merge(<Listenable>[
                        winterSummaryListenable!,
                        ?onLiftListenable,
                      ]),
                      builder: (context, _) {
                        final summary = winterSummaryListenable!.value;
                        return SkiTouringStatsStrip(
                          runCount: summary.runCount,
                          descentMeters: summary.totalRunDescentM,
                          topSpeedKmh: summary.topSpeedKmh,
                          onLiftDetected: onLiftListenable?.value ?? false,
                        );
                      },
                    ),
                  ),

                // Bottom 52 px pill buttons: Pauză (tonal) + Termină (ink).
                Padding(
                  padding: EdgeInsets.fromLTRB(16, 4, 16, 16 + bottomInset),
                  child: Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          key: const ValueKey('nav-pause-btn'),
                          onPressed: onTogglePause,
                          style: FilledButton.styleFrom(
                            backgroundColor: tonalBg,
                            foregroundColor: tokens.inkPrimary,
                            elevation: 0,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                          icon: isRecording
                              ? const Icon(Icons.pause_rounded, size: 18)
                              : const SizedBox.shrink(),
                          label: Text(
                            localizations.nav_btn_pause,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FilledButton(
                          key: const ValueKey('nav-exit-btn'),
                          onPressed: onConfirmExit,
                          style: FilledButton.styleFrom(
                            backgroundColor: finishBg,
                            foregroundColor: finishFg,
                            minimumSize: const Size.fromHeight(52),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(26),
                            ),
                          ),
                          child: Text(
                            localizations.nav_btn_finish,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                // Elevation profile revealed only when user drags the sheet up.
                AnimatedBuilder(
                  animation: sheetController,
                  builder: (ctx, child) {
                    final span = maxSize - sheetMinSize;
                    final t = sheetController.isAttached && span > 0
                        ? ((sheetController.size - sheetMinSize) / span).clamp(
                            0.0,
                            1.0,
                          )
                        : (showingElevation ? 1.0 : 0.0);
                    if (t < 0.05) return const SizedBox.shrink();
                    return Opacity(opacity: t, child: child);
                  },
                  child: _buildNavElevationBox(
                    elevationBoxHeight: elevationBoxHeight,
                    child: NavElevationPage(
                      isRecording: isRecording,
                      trailAsync: trailAsync,
                      navProviderInstance: navProviderInstance,
                      statsProviderInstance: statsProviderInstance,
                      liveTrackMeters: liveTrackMeters,
                      offTrailChartSpots: offTrailChartSpots,
                      activeClimbProgressListenable: isRecording
                          ? null
                          : activeClimbProgressListenable,
                      upcomingWaypointsListenable: isRecording
                          ? null
                          : upcomingWaypointsListenable,
                      unit: unit,
                      onWaypointTap: onUpcomingWaypointTap,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildNavElevationBox({
    required double elevationBoxHeight,
    required Widget child,
  }) {
    final climbListenable = activeClimbProgressListenable;
    final wpListenable = upcomingWaypointsListenable;
    if (climbListenable == null && wpListenable == null) {
      return SizedBox(height: elevationBoxHeight, child: child);
    }
    final listenables = <Listenable>[
      ?climbListenable,
      ?wpListenable,
    ];
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, builtChild) {
        final hasExtras =
            trailAsync.hasValue &&
            trailAsync.value?.expand?.gpx != null &&
            ((climbListenable?.value != null) ||
                (wpListenable?.value.isNotEmpty ?? false));
        if (!hasExtras) {
          return SizedBox(height: elevationBoxHeight, child: builtChild);
        }
        return ConstrainedBox(
          constraints: BoxConstraints(minHeight: elevationBoxHeight),
          child: builtChild,
        );
      },
      child: child,
    );
  }
}
