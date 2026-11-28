import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/terrain_overlay_controls.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';

/// Top warning pill displayed under the navigation banner when the projected
/// finish falls into ridge shade, twilight, or night.
class NavRidgeSunsetWarningPill extends StatelessWidget {
  const NavRidgeSunsetWarningPill({
    super.key,
    required this.solarForecastListenable,
    this.isRo = true,
  });

  final ValueListenable<TrailSolarForecast?> solarForecastListenable;
  final bool isRo;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(Locale(isRo ? 'ro' : 'en'));

    return ValueListenableBuilder<TrailSolarForecast?>(
      valueListenable: solarForecastListenable,
      builder: (context, forecast, _) {
        final ridge = forecast?.finishRidgeSunset.ridgeSunset;
        if (forecast == null ||
            ridge == null ||
            forecast.status == LightSafetyStatus.daylightSafe) {
          return const SizedBox.shrink();
        }
        final local = ridge.toLocal();
        final sunsetClock = formatClockRounded(local);
        final Color pillBg = switch (forecast.status) {
          LightSafetyStatus.nightDanger => tokens.statusDanger,
          LightSafetyStatus.twilightWarning => tokens.statusWarning,
          LightSafetyStatus.ridgeShade => tokens.statusWarning,
          LightSafetyStatus.daylightSafe => tokens.inkPrimary,
        };
        final Color pillFg = isDark
            ? (forecast.status == LightSafetyStatus.nightDanger
                ? HiikoTokens.darkOnSos
                : HiikoTokens.darkBackground)
            : Colors.white;
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Container(
            key: const ValueKey('ridge-sunset-warning'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: pillBg.withValues(alpha: tokens.isSunMode ? 1.0 : 0.94),
              borderRadius: BorderRadius.circular(10),
              border: tokens.isSunMode
                  ? Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    )
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.wb_twilight_rounded, color: pillFg, size: 15),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    l10n.nav_sunset_pill_ridge(sunsetClock),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: tabularMetricStyle(
                      (theme.textTheme.labelSmall ?? const TextStyle())
                          .copyWith(
                            color: pillFg,
                            fontWeight: FontWeight.w700,
                          ),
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
}

/// Avalanche slope legend and solar shadow time-scrubber card, backed by a
/// [ValueNotifier] so scrubbing time never rebuilds `NavigationScreen` (N4).
class NavTerrainOverlays extends ConsumerWidget {
  const NavTerrainOverlays({
    super.key,
    required this.bottomOffset,
    required this.isRo,
    required this.resolveCenter,
    required this.simulatedSolarTimeListenable,
    required this.onSolarTimeChanged,
  });

  final double bottomOffset;
  final bool isRo;
  final ml.Geographic Function() resolveCenter;
  final ValueListenable<DateTime?> simulatedSolarTimeListenable;
  final void Function(DateTime nextTime, ml.Geographic center)
  onSolarTimeChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final showSlope = ref.watch(showAvalancheSlopeProvider);
    final showShade = ref.watch(showSolarShadowsProvider);
    if (!showSlope && !showShade) {
      return const SizedBox.shrink();
    }
    final center = resolveCenter();
    return Positioned(
      left: 12,
      bottom: bottomOffset,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (showSlope) SlopeLegendPill(isRo: isRo),
          if (showSlope && showShade) const SizedBox(height: 6),
          if (showShade)
            ValueListenableBuilder<DateTime?>(
              valueListenable: simulatedSolarTimeListenable,
              builder: (context, simulatedTime, _) {
                return SolarTimeScrubberCard(
                  lat: center.lat,
                  lon: center.lon,
                  simulatedTime: simulatedTime ?? DateTime.now(),
                  onChanged: (nextTime) => onSolarTimeChanged(nextTime, center),
                );
              },
            ),
        ],
      ),
    );
  }
}
