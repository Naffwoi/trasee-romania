import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

/// Primary 3-stat row (left-aligned big numbers with labels BELOW):
/// - Navigation (`!isRecording`, D2): remaining distance (`rămași`), time to
///   summit/end (`până sus`), current altitude (`altitudine`).
/// - Recording (`isRecording`, D11): distance (`distanță`), climb (`urcare`),
///   current speed (`viteză acum`).
class NavPrimaryStatsRow extends ConsumerWidget {
  const NavPrimaryStatsRow({
    super.key,
    this.isRecording = true,
    required this.statsProviderInstance,
    this.etaListenable,
    this.solarForecastListenable,
    this.currentSpeedKmhListenable,
    this.currentAltitudeMListenable,
    this.hasTrailingAction = false,
    required this.localizations,
    required this.unit,
  });

  final bool isRecording;
  final NavigationStatsNotifierProvider statsProviderInstance;
  final ValueListenable<EtaSnapshot?>? etaListenable;
  final ValueListenable<TrailSolarForecast?>? solarForecastListenable;
  final ValueListenable<double?>? currentSpeedKmhListenable;
  final ValueListenable<double?>? currentAltitudeMListenable;
  final bool hasTrailingAction;
  final AppLocalizations localizations;
  final String unit;

  static String _formatRecordingSpeed(
    double? speedKmh,
    String unit, {
    String? locale,
  }) {
    if (speedKmh == null || !speedKmh.isFinite || speedKmh < 0) {
      return '—';
    }
    final isImperial = unit == 'imperial' || unit == 'mi';
    final display = isImperial ? speedKmh * 0.621371 : speedKmh;
    final suffix = isImperial ? 'mph' : 'km/h';
    return '${formatDecimal(display, maxDecimals: 1, fixedDecimals: true, locale: locale)} $suffix';
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rightPad = hasTrailingAction ? 4.0 : 16.0;
    final locale = localizations.localeName;
    if (isRecording) {
      final stats = ref.watch(statsProviderInstance);

      Widget buildRecordingBody(double? listenableSpeedKmh) {
        final double? effectiveSpeed = currentSpeedKmhListenable != null
            ? listenableSpeedKmh
            : (stats.currentSpeedKmh.isFinite && stats.currentSpeedKmh > 0
                  ? stats.currentSpeedKmh
                  : null);
        return Padding(
          padding: EdgeInsets.fromLTRB(16, 4, rightPad, 10),
          child: Row(
            children: [
              NavStatCell(
                label: localizations.nav_ready_stat_distance,
                value: formatDistance(
                  stats.distanceMeters,
                  unit: unit,
                  locale: locale,
                ),
              ),
              const SizedBox(width: 8),
              NavStatCell(
                label: localizations.stat_climb,
                value:
                    '↑ ${formatElevation(stats.elevationGainMeters, unit: unit)}',
              ),
              const SizedBox(width: 8),
              NavStatCell(
                label: localizations.nav_recording_speed_now,
                value: _formatRecordingSpeed(
                  effectiveSpeed,
                  unit,
                  locale: locale,
                ),
              ),
            ],
          ),
        );
      }

      final speedListenable = currentSpeedKmhListenable;
      if (speedListenable != null) {
        return ValueListenableBuilder<double?>(
          valueListenable: speedListenable,
          builder: (_, speedKmh, _) => buildRecordingBody(speedKmh),
        );
      }
      return buildRecordingBody(null);
    }

    if (etaListenable == null &&
        solarForecastListenable == null &&
        currentAltitudeMListenable == null) {
      final stats = ref.watch(statsProviderInstance);
      return Padding(
        padding: EdgeInsets.fromLTRB(16, 4, rightPad, 10),
        child: Row(
          children: [
            NavStatCell(
              label: localizations.nav_ready_stat_distance,
              value: formatDistance(
                stats.distanceMeters,
                unit: unit,
                locale: locale,
              ),
            ),
            const SizedBox(width: 8),
            NavStatCell(
              label: localizations.nav_ready_stat_time,
              value: formatNavElapsed(stats.elapsed),
            ),
            const SizedBox(width: 8),
            NavStatCell(
              label: localizations.stat_climb,
              value:
                  '↑ ${formatElevation(stats.elevationGainMeters, unit: unit)}',
            ),
          ],
        ),
      );
    }

    final merged = Listenable.merge(<Listenable>[
      ?etaListenable,
      ?solarForecastListenable,
      ?currentAltitudeMListenable,
    ]);

    return ListenableBuilder(
      listenable: merged,
      builder: (context, _) {
        final eta = etaListenable?.value;
        final liveAlt = currentAltitudeMListenable?.value;
        final effectiveAlt =
            (eta != null && eta.currentEleM.isFinite && eta.currentEleM > 0)
            ? eta.currentEleM
            : (liveAlt != null && liveAlt.isFinite && liveAlt > 0
                  ? liveAlt
                  : null);

        return Padding(
          padding: EdgeInsets.fromLTRB(16, 4, rightPad, 10),
          child: Row(
            children: [
              NavStatCell(
                label: localizations.nav_remaining_short,
                value: eta == null
                    ? '—'
                    : formatDistance(
                        eta.remainingDistanceM,
                        unit: unit,
                        locale: locale,
                      ),
              ),
              const SizedBox(width: 8),
              NavStatCell(
                label: localizations.nav_to_summit,
                value: eta == null ? '—' : formatDuration(eta.remainingDuration),
              ),
              const SizedBox(width: 8),
              NavStatCell(
                label: localizations.nav_altitude,
                value: effectiveAlt == null
                    ? '—'
                    : formatElevation(effectiveAlt, unit: unit),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Narrowed [Consumer] watching [NavigationStats] for optional secondary stats.
class NavAdditionalStatsRow extends ConsumerWidget {
  const NavAdditionalStatsRow({
    super.key,
    required this.statsProviderInstance,
    required this.localizations,
    required this.unit,
  });

  final NavigationStatsNotifierProvider statsProviderInstance;
  final AppLocalizations localizations;
  final String unit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(statsProviderInstance);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const SizedBox(height: 12),
          Row(
            children: [
              NavStatCell(
                label: localizations.time_in_motion,
                value: formatNavElapsed(stats.elapsed),
              ),
              const SizedBox(width: 8),
              NavStatCell(
                label: localizations.distance,
                value: formatDistance(
                  stats.distanceMeters,
                  unit: unit,
                  locale: localizations.localeName,
                ),
              ),
              const SizedBox(width: 8),
              NavStatCell(
                label: localizations.elevation_gain,
                value: formatElevation(stats.elevationGainMeters, unit: unit),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Big left-aligned metric cell with label BELOW (`inkSecondary`).
class NavStatCell extends StatelessWidget {
  const NavStatCell({
    super.key,
    required this.label,
    required this.value,
    this.valueFontSize = 23,
    this.labelGap = 3,
  });

  final String label;
  final String value;
  final double valueFontSize;
  final double labelGap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: tabularMetricStyle(
                TextStyle(
                  fontSize: valueFontSize,
                  fontWeight: FontWeight.w800,
                  color: tokens.inkPrimary,
                  height: 1.15,
                ),
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          SizedBox(height: labelGap),
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: tokens.inkSecondary,
              fontSize: 12.5,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
