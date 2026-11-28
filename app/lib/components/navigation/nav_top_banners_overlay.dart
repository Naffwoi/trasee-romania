import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/airplane_battery_tip_banner.dart';
import 'package:hiiko/components/navigation/nav_banner.dart';
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/components/navigation/nav_env_hazard_banner.dart';
import 'package:hiiko/components/navigation/nav_gps_health_banners.dart';
import 'package:hiiko/components/navigation/nav_junction_pills.dart';
import 'package:hiiko/components/navigation/nav_live_overlays.dart';
import 'package:hiiko/components/navigation/nav_ridge_wind_card.dart';
import 'package:hiiko/components/navigation/nav_summit_card.dart';
import 'package:hiiko/components/navigation/route_reverse_banner.dart';
import 'package:hiiko/components/navigation/route_switch_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart'
    show LocationMarkerPosition;
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/services/navigation/nav_maneuver_helpers.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart'
    show GpsHealthSnapshot;
import 'package:hiiko/util/navigation/junction_alternatives.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/path_change_state.dart';
import 'package:hiiko/util/navigation/sunset_alert_gate.dart';

class NavTopBannersOverlay extends StatelessWidget {
  const NavTopBannersOverlay({
    super.key,
    required this.isRecording,
    required this.unit,
    required this.ro,
    required this.localizations,
    required this.isOnline,
    required this.maneuvers,
    required this.currentIndex,
    required this.hasSynthesizedAlternateManeuvers,
    required this.hasSavableTrack,
    required this.savingTrack,
    required this.sheetElevationToggle,
    required this.trackProgress,
    required this.headingNotifier,
    required this.fallbackHeading,
    required this.activeHikersListenable,
    required this.junctionAlternativesListenable,
    required this.selectedJunctionAltListenable,
    required this.activeSunsetAlertListenable,
    required this.activeRidgeWindCardListenable,
    required this.activeFreezingChipListenable,
    required this.activeSummitCardListenable,
    required this.liveActionBusyListenable,
    required this.myActiveSosListenable,
    required this.nearbySosAlertsListenable,
    required this.rescueRouteListenable,
    required this.currentPositionListenable,
    required this.resendPendingListenable,
    required this.sosSendFailedListenable,
    required this.envHazardsListenable,
    required this.warmupStateListenable,
    required this.gpsSnapshotListenable,
    required this.batteryWarningDismissed,
    required this.returnToStartVisibleListenable,
    required this.driveAwayVisibleListenable,
    required this.onBannerHeightChanged,
    required this.onRouteSwitchAccepted,
    required this.onRouteSwitchKept,
    required this.onOfflineAlternateYes,
    required this.onOfflineAlternateNo,
    required this.onSwitchToCatalogTrail,
    required this.onWrongDirectionReversed,
    required this.onWrongDirectionKept,
    required this.onSaveRecordedTrack,
    required this.onLeaveNavigation,
    required this.onDismissFreezingChip,
    required this.onSelectJunctionAlternative,
    required this.onBypassRidge,
    required this.onAcknowledgeRidgeWind,
    required this.onDismissSunset,
    required this.onSnoozeSunset30m,
    required this.onSummitTakePhoto,
    required this.onDismissSummitCard,
    required this.onResolveMySos,
    required this.onRespondComing,
    required this.onCancelRespond,
    required this.onResendMySos,
    required this.onDismissSosFailed,
    required this.onDismissEnvHazard,
    required this.onDismissBatteryWarning,
    required this.onRequestIgnoreBatteryOptimizations,
    required this.onReturnToStartKeepGoing,
    required this.onReturnToStartStopNow,
    required this.onDriveAwayDismiss,
    required this.onDriveAwayStopNow,
    this.showReadyCard = false,
    this.isPaused = false,
    this.statsProviderInstance,
    this.destinationLabel,
  });

  final bool isRecording;
  final bool showReadyCard;
  final bool isPaused;
  final NavigationStatsNotifierProvider? statsProviderInstance;
  final String? destinationLabel;
  final String unit;
  final bool ro;
  final AppLocalizations localizations;
  final bool isOnline;
  final List<NavigateManeuver> maneuvers;
  final int currentIndex;
  final bool hasSynthesizedAlternateManeuvers;
  final bool hasSavableTrack;
  final bool savingTrack;
  final NavSheetElevationToggleController sheetElevationToggle;
  final NavTrackProgressController trackProgress;
  final ValueListenable<double?> headingNotifier;
  final double? Function() fallbackHeading;
  final ValueListenable<int?> activeHikersListenable;
  final ValueListenable<List<JunctionAlternative>> junctionAlternativesListenable;
  final ValueListenable<JunctionAlternative?> selectedJunctionAltListenable;
  final ValueListenable<SunsetAlertEvent?> activeSunsetAlertListenable;
  final ValueListenable<({int windPeakKmh, int etaMinutes})?>
  activeRidgeWindCardListenable;
  final ValueListenable<bool> activeFreezingChipListenable;
  final ValueListenable<({String name, double? elevationM})?>
  activeSummitCardListenable;
  final ValueListenable<bool> liveActionBusyListenable;
  final ValueListenable<SosAlertModel?> myActiveSosListenable;
  final ValueListenable<List<SosAlertModel>> nearbySosAlertsListenable;
  final ValueListenable<OffTrailRerouteResult?> rescueRouteListenable;
  final ValueListenable<LocationMarkerPosition?> currentPositionListenable;
  final ValueListenable<bool> resendPendingListenable;
  final ValueListenable<bool> sosSendFailedListenable;
  final ValueListenable<List<TrailEnvHazardModel>> envHazardsListenable;
  final ValueListenable<({bool locked, int count, int total})>
  warmupStateListenable;
  final ValueListenable<GpsHealthSnapshot> gpsSnapshotListenable;
  final bool batteryWarningDismissed;
  final ValueListenable<bool> returnToStartVisibleListenable;
  final ValueListenable<bool> driveAwayVisibleListenable;

  final ValueChanged<double> onBannerHeightChanged;
  final VoidCallback onRouteSwitchAccepted;
  final VoidCallback onRouteSwitchKept;
  final VoidCallback onOfflineAlternateYes;
  final VoidCallback onOfflineAlternateNo;
  final Future<void> Function(
    Trail trail, {
    bool acceptCatalogPathChange,
  })
  onSwitchToCatalogTrail;
  final VoidCallback onWrongDirectionReversed;
  final VoidCallback onWrongDirectionKept;
  final VoidCallback onSaveRecordedTrack;
  final VoidCallback onLeaveNavigation;
  final VoidCallback onDismissFreezingChip;
  final ValueChanged<JunctionAlternative?> onSelectJunctionAlternative;
  final ValueChanged<JunctionAlternative> onBypassRidge;
  final VoidCallback onAcknowledgeRidgeWind;
  final VoidCallback onDismissSunset;
  final VoidCallback onSnoozeSunset30m;
  final VoidCallback onSummitTakePhoto;
  final VoidCallback onDismissSummitCard;
  final ValueChanged<SosAlertModel> onResolveMySos;
  final ValueChanged<SosAlertModel> onRespondComing;
  final ValueChanged<SosAlertModel> onCancelRespond;
  final VoidCallback onResendMySos;
  final VoidCallback onDismissSosFailed;
  final ValueChanged<String> onDismissEnvHazard;
  final VoidCallback onDismissBatteryWarning;
  final VoidCallback onRequestIgnoreBatteryOptimizations;
  final VoidCallback onReturnToStartKeepGoing;
  final VoidCallback onReturnToStartStopNow;
  final VoidCallback onDriveAwayDismiss;
  final VoidCallback onDriveAwayStopNow;

  @override
  Widget build(BuildContext context) {
    final suppressGuidance = showReadyCard || isPaused;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
        child: VerticalExtentObserver(
          onHeightChanged: onBannerHeightChanged,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isRecording &&
                  !suppressGuidance &&
                  statsProviderInstance != null)
                NavRecordingTopPill(
                  statsProviderInstance: statsProviderInstance!,
                  warmupStateListenable: warmupStateListenable,
                  localizations: localizations,
                ),
              if (!isRecording && !suppressGuidance)
                ListenableBuilder(
                  listenable: Listenable.merge(<Listenable>[
                    sheetElevationToggle,
                    trackProgress.routeSwitchOffer,
                    trackProgress.routeSwitchOfflineOffer,
                    trackProgress.pathChangeState,
                    trackProgress.wrongDirectionPrompt,
                    trackProgress.activeRouteOverride,
                    activeSunsetAlertListenable,
                    activeRidgeWindCardListenable,
                    activeSummitCardListenable,
                    junctionAlternativesListenable,
                    selectedJunctionAltListenable,
                  ]),
                  builder: (context, _) {
                    final offer = trackProgress.routeSwitchOffer.value;
                    final offlineOffer =
                        trackProgress.routeSwitchOfflineOffer.value;
                    final pathChange = trackProgress.pathChangeState.value;
                    final pathProposal =
                        pathChange.stage == PathChangeStage.prompt
                        ? pathChange.proposal
                        : null;
                    final wrongDir = trackProgress.wrongDirectionPrompt.value;
                    final hasWrongDir =
                        wrongDir != null && wrongDir.isWrongDirection;
                    final sunsetEvent = activeSunsetAlertListenable.value;
                    final ridgeWindEvent = activeRidgeWindCardListenable.value;
                    final summitEvent = activeSummitCardListenable.value;

                    final Widget primaryBanner;
                    if (offer != null) {
                      primaryBanner = RouteSwitchBanner(
                        offer: offer,
                        onAccept: onRouteSwitchAccepted,
                        onKeep: onRouteSwitchKept,
                      );
                    } else if (offlineOffer != null) {
                      primaryBanner = RouteSwitchOfflineBanner(
                        offer: offlineOffer,
                        onStopAlerts: onOfflineAlternateYes,
                        onKeepAlerts: onOfflineAlternateNo,
                      );
                    } else if (pathProposal != null) {
                      primaryBanner = PathChangeBanner(
                        trailName: pathProposal.trail.name,
                        destinationName: pathProposal.destinationName,
                        estimatedRemaining: pathProposal.estimatedRemaining,
                        extraMinutes: pathProposal.extraMinutes,
                        onAccept: () => unawaited(
                          onSwitchToCatalogTrail(
                            pathProposal.trail,
                            acceptCatalogPathChange: true,
                          ),
                        ),
                        onKeep: () => trackProgress.declineCatalogPathChange(
                          pathProposal.trail.id,
                        ),
                      );
                    } else if (hasWrongDir) {
                      primaryBanner = RouteReverseBanner(
                        cumulativeReverseMeters:
                            wrongDir.cumulativeReverseMeters,
                        onReverse: onWrongDirectionReversed,
                        onKeep: onWrongDirectionKept,
                      );
                    } else {
                      final bannerManeuvers = effectiveNavManeuvers(
                        activeManeuvers: maneuvers,
                        lastReplaceReason: trackProgress.lastReplaceReason,
                        hasSynthesizedAlternateManeuvers:
                            hasSynthesizedAlternateManeuvers,
                      );
                      final bannerArrived =
                          currentIndex >= bannerManeuvers.length - 1 &&
                          bannerManeuvers.isNotEmpty;
                      primaryBanner = NavBanner(
                        maneuvers: bannerManeuvers,
                        currentIndex: currentIndex,
                        isArrived: bannerArrived,
                        unit: unit,
                        isRo: ro,
                        farPreviewDistanceListenable:
                            trackProgress.farPreviewDistanceM,
                        offTrailListenable: trackProgress.offTrailListenable,
                        headingListenable: headingNotifier,
                        fallbackHeading: fallbackHeading(),
                        hasSavableTrack: hasSavableTrack,
                        savingTrack: savingTrack,
                        onSaveRecordedTrack: onSaveRecordedTrack,
                        onLeaveNavigation: onLeaveNavigation,
                        destinationLabel: destinationLabel,
                        compact: sunsetEvent != null,
                      );
                    }

                    final hasPriorityCard =
                        offer != null ||
                        offlineOffer != null ||
                        pathProposal != null ||
                        hasWrongDir ||
                        sunsetEvent != null ||
                        ridgeWindEvent != null ||
                        summitEvent != null;

                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        primaryBanner,
                        if (!hasPriorityCard &&
                            !sheetElevationToggle.showingElevation)
                          NavJunctionPills(
                            alternatives: junctionAlternativesListenable.value,
                            selectedAlternative:
                                selectedJunctionAltListenable.value,
                            onSelectAlternative: onSelectJunctionAlternative,
                            onSwitchAlternative: (alt) =>
                                unawaited(onSwitchToCatalogTrail(alt.trail)),
                          ),
                        if (ridgeWindEvent != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: NavRidgeWindCard(
                              windPeakKmh: ridgeWindEvent.windPeakKmh,
                              etaMinutes: ridgeWindEvent.etaMinutes,
                              onBypassRidge:
                                  junctionAlternativesListenable
                                      .value
                                      .isNotEmpty
                                  ? () => onBypassRidge(
                                      junctionAlternativesListenable
                                          .value
                                          .first,
                                    )
                                  : null,
                              onAcknowledge: onAcknowledgeRidgeWind,
                            ),
                          ),
                        if (summitEvent != null)
                          Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: NavSummitCard(
                              summitName: summitEvent.name,
                              summitElevationM: summitEvent.elevationM,
                              onTakePhoto: onSummitTakePhoto,
                              onDismiss: onDismissSummitCard,
                            ),
                          ),
                      ],
                    );
                  },
                ),
              NavLiveSosOverlays(
                liveActionBusyListenable: liveActionBusyListenable,
                myActiveSosListenable: myActiveSosListenable,
                nearbySosAlertsListenable: nearbySosAlertsListenable,
                rescueRouteListenable: rescueRouteListenable,
                currentPositionListenable: currentPositionListenable,
                fallbackHeading: fallbackHeading,
                isRo: ro,
                onResolveMySos: onResolveMySos,
                onRespondComing: onRespondComing,
                onCancelRespond: onCancelRespond,
                onResendMySos: onResendMySos,
                resendPendingListenable: resendPendingListenable,
                sosSendFailedListenable: sosSendFailedListenable,
                onDismissSosFailed: onDismissSosFailed,
              ),
              if (!suppressGuidance) ...[
                NavEnvHazardBanner(
                  envHazardsListenable: envHazardsListenable,
                  onDismiss: onDismissEnvHazard,
                ),
                NavReturnToStartBanner(
                  l10n: localizations,
                  visibleListenable: returnToStartVisibleListenable,
                  onKeepGoing: onReturnToStartKeepGoing,
                  onStopNow: onReturnToStartStopNow,
                ),
                NavDriveAwayBanner(
                  l10n: localizations,
                  visibleListenable: driveAwayVisibleListenable,
                  onDismiss: onDriveAwayDismiss,
                  onStopNow: onDriveAwayStopNow,
                ),
                AirplaneBatteryTipBanner(
                  isOnline: isOnline,
                  isNavigating: true,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Top center dark `HiikoTokens.ink` pill for D11 free recording:
/// red dot + `"Se înregistrează · 1:24:10"`, with GPS calibration as a
/// secondary line inside the pill while warming up.
class NavRecordingTopPill extends ConsumerWidget {
  const NavRecordingTopPill({
    super.key,
    required this.statsProviderInstance,
    required this.warmupStateListenable,
    required this.localizations,
  });

  final NavigationStatsNotifierProvider statsProviderInstance;
  final ValueListenable<({bool locked, int count, int total})>
  warmupStateListenable;
  final AppLocalizations localizations;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elapsed = ref.watch(
      statsProviderInstance.select((s) => s.elapsed),
    );
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final pillBg = tokens.isSunMode ? Colors.black : HiikoTokens.ink;

    return ValueListenableBuilder<({bool locked, int count, int total})>(
      valueListenable: warmupStateListenable,
      builder: (context, warmup, _) {
        return Center(
          child: Container(
            key: const ValueKey('nav-recording-top-pill'),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            decoration: BoxDecoration(
              color: pillBg,
              borderRadius: BorderRadius.circular(24),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.22),
                  blurRadius: 14,
                  offset: const Offset(0, 4),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 14,
                      height: 14,
                      decoration: BoxDecoration(
                        color: HiikoTokens.record.withValues(alpha: 0.28),
                        shape: BoxShape.circle,
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          color: HiikoTokens.record,
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        localizations.nav_recording_title(
                          formatNavElapsed(elapsed),
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tabularMetricStyle(
                          (theme.textTheme.titleSmall ?? const TextStyle())
                              .copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 14.5,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
                if (!warmup.locked) ...[
                  const SizedBox(height: 3),
                  Text(
                    localizations.gpsWarmupBanner(warmup.count, warmup.total),
                    key: const ValueKey('nav-recording-warmup-line'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: tabularMetricStyle(
                      (theme.textTheme.labelSmall ?? const TextStyle())
                          .copyWith(
                            color: Colors.white.withValues(alpha: 0.72),
                            fontWeight: FontWeight.w600,
                          ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}
