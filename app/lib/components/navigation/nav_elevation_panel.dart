import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/foundation.dart' show ValueListenable, visibleForTesting;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/navigation/nav_live_climb_card.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/components/trail/surface_breakdown_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/navigation/climb_segment_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

/// Breadcrumb length below which the live elevation chart still refreshes on
/// every single GPS fix.
const _kLiveChartFullFidelityPoints = 300;

/// One chart refresh per this many fixes once past
/// [_kLiveChartFullFidelityPoints].
const _kLiveChartStride = 10;

/// Change signal for the live (recording) elevation chart, derived from
/// `NavigationState.breadcrumbLength`.
@visibleForTesting
int liveElevationChartRevision(int breadcrumbLength) =>
    breadcrumbLength <= _kLiveChartFullFidelityPoints
    ? breadcrumbLength
    : _kLiveChartFullFidelityPoints + breadcrumbLength ~/ _kLiveChartStride;

class NavTripSummaryRow extends StatelessWidget {
  const NavTripSummaryRow({
    super.key,
    required this.etaListenable,
    required this.unit,
  });

  final ValueListenable<EtaSnapshot?> etaListenable;
  final String unit;

  static String formatCompactDuration(Duration d) => formatDuration(d);

  @override
  Widget build(BuildContext context) {
    final localizations = AppLocalizations.of(context)!;
    return ValueListenableBuilder<EtaSnapshot?>(
      valueListenable: etaListenable,
      builder: (context, eta, _) {
        final theme = Theme.of(context);
        final remTimeText = eta == null
            ? '—'
            : formatCompactDuration(eta.remainingDuration);
        final arrivalText = eta?.arrivalTimeFormatted ?? '—';
        final remDistText = eta == null
            ? '—'
            : formatDistance(eta.remainingDistanceM, unit: unit);
        final remClimbText = eta == null
            ? '—'
            : '+${formatElevation(eta.remainingAscentM, unit: unit)}';

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.45,
              ),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                _NavTripSummaryCell(
                  label: localizations.nav_remaining,
                  value: remTimeText,
                ),
                _NavTripSummaryCell(
                  label: localizations.nav_arrival,
                  value: arrivalText,
                ),
                _NavTripSummaryCell(
                  label: localizations.distance,
                  value: remDistText,
                ),
                _NavTripSummaryCell(
                  label: localizations.nav_climb_left,
                  value: remClimbText,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _NavTripSummaryCell extends StatelessWidget {
  const _NavTripSummaryCell({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Expanded(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
          ),
        ],
      ),
    );
  }
}

/// Single mint sunset note (or warning tint if margin < 60 min):
/// `"Apus la HH:MM. Ajungi la vârf la HH:MM, ai timp de coborâre."`
/// using ONE single sunset time source.
class NavSunsetStat extends StatelessWidget {
  const NavSunsetStat({
    super.key,
    required this.solarForecastListenable,
    this.etaListenable,
    this.clock,
  });

  final ValueListenable<TrailSolarForecast?> solarForecastListenable;
  final ValueListenable<EtaSnapshot?>? etaListenable;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return ListenableBuilder(
      listenable: Listenable.merge([solarForecastListenable, ?etaListenable]),
      builder: (context, _) {
        final forecast = solarForecastListenable.value;
        final sunset =
            forecast?.finishRidgeSunset.ridgeSunset ??
            forecast?.finishRidgeSunset.astroSunset;
        if (forecast == null || sunset == null) {
          return const SizedBox.shrink();
        }
        final nowLocal = (clock ?? DateTime.now)().toLocal();
        final localSunset = sunset.toLocal();
        final sunsetHhMm = formatClock(localSunset);
        final eta = etaListenable?.value;
        final arrival = eta == null
            ? null
            : nowLocal.add(eta.remainingDuration);
        final arrivalHhMm = eta?.arrivalTimeFormatted.isNotEmpty == true
            ? eta!.arrivalTimeFormatted
            : (arrival != null ? formatClock(arrival) : null);

        final bool sunAlreadySet =
            !nowLocal.isBefore(localSunset) ||
            (forecast.status == LightSafetyStatus.nightDanger &&
                localSunset.difference(nowLocal) > const Duration(hours: 10));
        final bool etaAfterSunset =
            !sunAlreadySet && arrival != null && arrival.isAfter(localSunset);
        final int? marginMin = arrival == null
            ? null
            : localSunset.difference(arrival).inMinutes;
        final bool isTight =
            sunAlreadySet ||
            etaAfterSunset ||
            (marginMin != null && marginMin < 60) ||
            forecast.status != LightSafetyStatus.daylightSafe;

        final String text;
        if (sunAlreadySet) {
          text = l10n.nav_sunset_note_after_now;
        } else if (etaAfterSunset) {
          text = l10n.nav_sunset_note_after_eta(
            sunsetHhMm,
            arrivalHhMm ?? formatClock(arrival),
          );
        } else if (arrivalHhMm != null) {
          text = isTight
              ? l10n.nav_sunset_note_tight(sunsetHhMm, arrivalHhMm)
              : l10n.nav_sunset_note_ok(sunsetHhMm, arrivalHhMm);
        } else {
          text = isTight
              ? l10n.nav_sunset_hurry(sunsetHhMm)
              : l10n.nav_sunset_safe(sunsetHhMm);
        }

        final Color bg = isTight
            ? tokens.statusWarning.withValues(alpha: 0.14)
            : (isDark ? tokens.surfaceElevated : HiikoTokens.mint);
        final Color textColor = isTight
            ? (isDark ? HiikoTokens.darkWarning : tokens.statusWarning)
            : tokens.inkPrimary;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
          child: Container(
            key: const ValueKey('nav-sunset-stat'),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              text,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: tabularMetricStyle(
                (theme.textTheme.bodySmall ?? const TextStyle()).copyWith(
                  color: textColor,
                  fontWeight: FontWeight.w600,
                  height: 1.35,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class NavElevationPage extends StatelessWidget {
  const NavElevationPage({
    super.key,
    required this.isRecording,
    required this.trailAsync,
    required this.navProviderInstance,
    required this.statsProviderInstance,
    required this.liveTrackMeters,
    required this.offTrailChartSpots,
    this.activeClimbProgressListenable,
    this.upcomingWaypointsListenable,
    this.unit = 'metric',
    this.onWaypointTap,
  });

  final bool isRecording;
  final AsyncValue<Trail> trailAsync;
  final NavigationProvider navProviderInstance;
  final NavigationStatsNotifierProvider statsProviderInstance;
  final ValueListenable<double?> liveTrackMeters;
  final ValueListenable<List<FlSpot>?> offTrailChartSpots;
  final ValueListenable<ActiveClimbProgress?>? activeClimbProgressListenable;
  final ValueListenable<List<UpcomingWaypoint>>? upcomingWaypointsListenable;
  final String unit;
  final ValueChanged<UpcomingWaypoint>? onWaypointTap;

  @override
  Widget build(BuildContext context) {
    if (isRecording) {
      return Consumer(
        builder: (context, ref, _) {
          ref.watch(
            navProviderInstance.select(
              (s) => liveElevationChartRevision(s.breadcrumbLength),
            ),
          );
          final elapsedMinutes = ref.watch(
            statsProviderInstance.select((s) => s.elapsed.inMinutes),
          );
          final live = ref.read(navProviderInstance).breadcrumb;
          if (live.length < 2) {
            return const SizedBox.shrink();
          }
          final gpx = buildGpxFromPoints(List<Wpt>.of(live));
          return Padding(
            padding: const EdgeInsets.all(16.0),
            child: ElevationProfile(
              trail: null,
              gpx: gpx,
              enableLineTouch: false,
              durationOverride: Duration(minutes: elapsedMinutes),
            ),
          );
        },
      );
    }

    return trailAsync.when(
      data: (trail) {
        final gpx = trail.expand?.gpx;
        if (gpx == null) {
          return const SizedBox.shrink();
        }
        final surfaceBreakdown = SurfaceBreakdown.fromTrail(
          trail: trail,
          gpx: gpx,
        );
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ElevationProfile(
                trail: trail,
                gpx: gpx,
                chartHeight: surfaceBreakdown.isEmpty ? 140 : 104,
                enableLineTouch: false,
                livePositionMeters: liveTrackMeters,
                splitLiveProgress: true,
                offTrailPreviewSpots: offTrailChartSpots,
              ),
              if (!surfaceBreakdown.isEmpty) ...[
                const SizedBox(height: 6),
                SurfaceBreakdownBar(
                  breakdown: surfaceBreakdown,
                  compact: true,
                ),
              ],
              if (activeClimbProgressListenable != null ||
                  upcomingWaypointsListenable != null)
                _NavClimbAndWaypointsSlot(
                  activeClimbProgressListenable: activeClimbProgressListenable,
                  upcomingWaypointsListenable: upcomingWaypointsListenable,
                  unit: unit,
                  onWaypointTap: onWaypointTap,
                ),
            ],
          ),
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(
        child: Text(
          AppLocalizations.of(context)!.error_reading_file,
          style: TextStyle(color: Theme.of(context).colorScheme.error),
        ),
      ),
    );
  }
}

class _NavClimbAndWaypointsSlot extends StatelessWidget {
  const _NavClimbAndWaypointsSlot({
    required this.activeClimbProgressListenable,
    required this.upcomingWaypointsListenable,
    required this.unit,
    required this.onWaypointTap,
  });

  final ValueListenable<ActiveClimbProgress?>? activeClimbProgressListenable;
  final ValueListenable<List<UpcomingWaypoint>>? upcomingWaypointsListenable;
  final String unit;
  final ValueChanged<UpcomingWaypoint>? onWaypointTap;

  @override
  Widget build(BuildContext context) {
    final listenables = <Listenable>[
      ?activeClimbProgressListenable,
      ?upcomingWaypointsListenable,
    ];
    return ListenableBuilder(
      listenable: Listenable.merge(listenables),
      builder: (context, _) {
        final progress = activeClimbProgressListenable?.value;
        final waypoints =
            upcomingWaypointsListenable?.value ?? const <UpcomingWaypoint>[];
        if (progress != null) {
          return Padding(
            padding: const EdgeInsets.only(top: 8),
            child: NavLiveClimbCard(
              progress: progress,
              upcomingWaypoints: waypoints,
              unit: unit,
              onWaypointTap: onWaypointTap,
            ),
          );
        }
        if (waypoints.isNotEmpty) {
          return Padding(
            padding: const EdgeInsets.fromLTRB(2, 8, 2, 0),
            child: NavUpcomingWaypointsRow(
              waypoints: waypoints,
              unit: unit,
              onWaypointTap: onWaypointTap,
            ),
          );
        }
        return const SizedBox.shrink();
      },
    );
  }
}
