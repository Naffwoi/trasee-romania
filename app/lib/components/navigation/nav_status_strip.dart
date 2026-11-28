import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/gps_diagnostics_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/gps_health_watchdog.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show ScreenTimeoutMode;

/// Single transient status chip displayed in the D2/D11 sheet header (NEVER on
/// the map, and hidden while a modal sheet like D02 is open).
///
/// Priority: `SOS / GPS pierdut > apus > calibrare`. Renders at most ONE chip.
class NavSheetHeaderStatusChip extends StatelessWidget {
  const NavSheetHeaderStatusChip({
    super.key,
    required this.gpsSignalStateListenable,
    required this.effectiveGpsAccuracyListenable,
    this.myActiveSosListenable,
    this.gpsHealthListenable,
    this.solarForecastListenable,
    this.warmupStateListenable,
    this.isModalSheetOpenListenable,
    this.onTapGpsDetails,
  });

  final ValueListenable<GpsSignalState> gpsSignalStateListenable;
  final ValueListenable<double> effectiveGpsAccuracyListenable;
  final ValueListenable<SosAlertModel?>? myActiveSosListenable;
  final ValueListenable<GpsHealthSnapshot>? gpsHealthListenable;
  final ValueListenable<TrailSolarForecast?>? solarForecastListenable;
  final ValueListenable<({bool locked, int count, int total})>?
  warmupStateListenable;
  final ValueListenable<bool>? isModalSheetOpenListenable;
  final VoidCallback? onTapGpsDetails;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return ListenableBuilder(
      listenable: Listenable.merge([
        gpsSignalStateListenable,
        effectiveGpsAccuracyListenable,
        ?myActiveSosListenable,
        ?gpsHealthListenable,
        ?solarForecastListenable,
        ?warmupStateListenable,
        ?isModalSheetOpenListenable,
      ]),
      builder: (context, _) {
        if (isModalSheetOpenListenable?.value == true) {
          return const SizedBox.shrink();
        }

        final sosActive = myActiveSosListenable?.value != null;
        final sigState = gpsSignalStateListenable.value;
        final health = gpsHealthListenable?.value;
        final acc = health?.lastAccuracyM ?? effectiveGpsAccuracyListenable.value;
        final gpsLost =
            sigState == GpsSignalState.degraded ||
            (acc.isFinite && acc > 35.0) ||
            health?.issue == GpsHealthIssueKind.noLocation ||
            health?.issue == GpsHealthIssueKind.oldLocation ||
            health?.issue == GpsHealthIssueKind.duplicateLocation;

        final forecast = solarForecastListenable?.value;
        final sunset =
            forecast?.finishRidgeSunset.ridgeSunset ??
            forecast?.finishRidgeSunset.astroSunset;
        final sunsetTight =
            forecast != null &&
            sunset != null &&
            forecast.status != LightSafetyStatus.daylightSafe;

        final warmup = warmupStateListenable?.value;
        final calibrating = warmup != null && !warmup.locked;

        final IconData icon;
        final String label;
        final Color fg;
        final Color bg;
        final Key chipKey;

        if (sosActive) {
          chipKey = const ValueKey('nav-header-chip-sos');
          icon = Icons.sos_rounded;
          label = l10n.nav_status_sos;
          fg = tokens.statusDanger;
          bg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
        } else if (gpsLost) {
          chipKey = const ValueKey('nav-header-chip-gps-lost');
          icon = Icons.gps_off_rounded;
          label = l10n.nav_status_gps_lost;
          fg = tokens.statusDanger;
          bg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
        } else if (sunsetTight) {
          chipKey = const ValueKey('nav-header-chip-sunset');
          icon = Icons.wb_twilight_rounded;
          label = l10n.nav_status_sunset(formatClockRounded(sunset.toLocal()));
          fg = tokens.statusWarning;
          bg = tokens.statusWarning.withValues(alpha: 0.14);
        } else if (calibrating) {
          chipKey = const ValueKey('nav-header-chip-calibrating');
          icon = Icons.gps_not_fixed_rounded;
          label = l10n.nav_status_calibrating(warmup.count, warmup.total);
          fg = tokens.inkPrimary;
          bg = isDark ? tokens.surfaceElevated : HiikoTokens.sage;
        } else {
          return const SizedBox.shrink();
        }

        return Align(
          alignment: Alignment.centerLeft,
          child: Material(
            key: chipKey,
            color: bg,
            borderRadius: BorderRadius.circular(999),
            child: InkWell(
              borderRadius: BorderRadius.circular(999),
              onTap: onTapGpsDetails,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 14, color: fg),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: tabularMetricStyle(
                          (theme.textTheme.labelSmall ?? const TextStyle())
                              .copyWith(
                                color: fg,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Compact status and mode chip strip shown in the navigation bottom sheet
/// (battery saver toggle, stationary sleep pill, far-preview access route,
/// off-trail detour pill + snooze, and tappable GPS accuracy/health chip).
class NavStatusStrip extends ConsumerWidget {
  const NavStatusStrip({
    super.key,
    required this.powerStateListenable,
    required this.farPreviewDistanceListenable,
    required this.offTrailListenable,
    required this.gpsSignalStateListenable,
    required this.effectiveGpsAccuracyListenable,
    required this.accessRouteLoadingListenable,
    required this.showingAccessRoute,
    required this.unit,
    required this.isRo,
    required this.onToggleAccessRoute,
    required this.onSnoozeOffTrail,
    this.onOpenOffTrailSheet,
    this.gpsHealthListenable,
    this.verticalAccuracyMListenable,
    this.barometerActiveListenable,
    this.onOpenGpsDiagnostics,
    this.screenTimeoutModeListenable,
    this.screenTimeoutMode,
    this.onToggleScreenTimeoutMode,
  });

  final ValueListenable<MountainPowerState> powerStateListenable;
  final ValueListenable<double?> farPreviewDistanceListenable;
  final ValueListenable<OffTrailRerouteResult?> offTrailListenable;
  final ValueListenable<GpsSignalState> gpsSignalStateListenable;
  final ValueListenable<double> effectiveGpsAccuracyListenable;
  final ValueListenable<bool> accessRouteLoadingListenable;
  final bool showingAccessRoute;
  final String unit;
  final bool isRo;
  final VoidCallback onToggleAccessRoute;
  final VoidCallback onSnoozeOffTrail;
  final VoidCallback? onOpenOffTrailSheet;
  final ValueListenable<GpsHealthSnapshot>? gpsHealthListenable;
  final ValueListenable<double?>? verticalAccuracyMListenable;
  final ValueListenable<bool>? barometerActiveListenable;
  final VoidCallback? onOpenGpsDiagnostics;
  final ValueListenable<ScreenTimeoutMode>? screenTimeoutModeListenable;
  final ScreenTimeoutMode? screenTimeoutMode;
  final VoidCallback? onToggleScreenTimeoutMode;

  Color _gpsStatusColor({
    required OutdoorTokens tokens,
    required GpsSignalState signalState,
    required double accuracyM,
    required GpsHealthIssueKind healthIssue,
  }) {
    if (signalState == GpsSignalState.degraded ||
        accuracyM > 35.0 ||
        healthIssue == GpsHealthIssueKind.noLocation ||
        healthIssue == GpsHealthIssueKind.duplicateLocation ||
        healthIssue == GpsHealthIssueKind.batterySaverBlocking) {
      return tokens.statusDanger;
    }
    if (signalState == GpsSignalState.coasting ||
        signalState == GpsSignalState.cooperative ||
        accuracyM > 15.0 ||
        healthIssue == GpsHealthIssueKind.oldLocation ||
        healthIssue == GpsHealthIssueKind.accuracyExcursion) {
      return tokens.statusWarning;
    }
    return tokens.statusSafe;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final localizations = AppLocalizations.of(context)!;
    final expeditionEnabled = ref.watch(expeditionBatteryModeProvider);
    final effectiveHealthListenable = gpsHealthListenable;

    return ListenableBuilder(
      listenable: Listenable.merge([
        powerStateListenable,
        farPreviewDistanceListenable,
        offTrailListenable,
        gpsSignalStateListenable,
        effectiveGpsAccuracyListenable,
        accessRouteLoadingListenable,
        ?effectiveHealthListenable,
        ?verticalAccuracyMListenable,
        ?barometerActiveListenable,
        ?screenTimeoutModeListenable,
      ]),
      builder: (context, _) {
        final powerState = powerStateListenable.value;
        final isCabanaSleep =
            powerState == MountainPowerState.stationaryCabanaSleep;
        final farDist = farPreviewDistanceListenable.value;
        final reroute = offTrailListenable.value;
        final sigState = gpsSignalStateListenable.value;
        final effAcc = effectiveGpsAccuracyListenable.value;
        final accessLoading = accessRouteLoadingListenable.value;
        final health = effectiveHealthListenable?.value;
        final rawAcc = health?.lastAccuracyM ?? effAcc;
        final displayAcc = rawAcc.isFinite && rawAcc > 0 ? rawAcc : 0.0;
        final gpsColor = _gpsStatusColor(
          tokens: tokens,
          signalState: sigState,
          accuracyM: displayAcc,
          healthIssue: health?.issue ?? GpsHealthIssueKind.healthy,
        );

        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        final compactBadgeScaler = MediaQuery.textScalerOf(
          context,
        ).clamp(maxScaleFactor: 1.15);

        final showGpsChip =
            displayAcc > 0 ||
            effectiveHealthListenable != null ||
            onOpenGpsDiagnostics != null ||
            sigState != GpsSignalState.good;

        final expeditionChip = NavContextModeChip(
          key: const ValueKey('nav-expedition-mode-chip'),
          icon: Icons.battery_saver,
          label: localizations.nav_battery_saver,
          selected: expeditionEnabled,
          onTap: () {
            unawaited(
              ref
                  .read(localSettingsProvider.notifier)
                  .setExpeditionBatteryMode(!expeditionEnabled),
            );
          },
        );

        final effectiveTimeoutMode =
            screenTimeoutModeListenable?.value ?? screenTimeoutMode;
        final showTurnWakeChip =
            screenTimeoutModeListenable != null ||
            screenTimeoutMode != null ||
            onToggleScreenTimeoutMode != null;
        final Widget? turnWakeChip = showTurnWakeChip
            ? NavContextModeChip(
                key: const ValueKey('nav-turn-wake-chip'),
                icon: Icons.smartphone_rounded,
                label: localizations.navScreenTimeoutWakeShort,
                selected:
                    effectiveTimeoutMode == ScreenTimeoutMode.wakeForTurns,
                onTap: onToggleScreenTimeoutMode ?? () {},
              )
            : null;

        final Widget? gpsChip = showGpsChip
            ? Material(
                key: const ValueKey('nav-gps-status-chip'),
                color: gpsColor.withValues(alpha: 0.12),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: BorderSide(
                    color: gpsColor.withValues(
                      alpha: tokens.isSunMode ? 1.0 : 0.65,
                    ),
                    width: tokens.borderWidth,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap:
                      onOpenGpsDiagnostics ??
                      () {
                        unawaited(
                          GpsDiagnosticsSheet.show(
                            context,
                            snapshotListenable: effectiveHealthListenable,
                            fallbackHorizontalAccuracyM: displayAcc,
                            verticalAccuracyM:
                                verticalAccuracyMListenable?.value,
                            barometerActive: barometerActiveListenable?.value,
                          ),
                        );
                      },
                  child: Padding(
                    padding: EdgeInsets.symmetric(
                      horizontal: textScale > 1.3 ? 6 : 7,
                      vertical: 3,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (textScale <= 1.3 || displayAcc <= 0)
                          Icon(
                            Icons.gps_fixed_rounded,
                            size: 12,
                            color: gpsColor,
                          ),
                        if (displayAcc > 0) ...[
                          if (textScale <= 1.3) const SizedBox(width: 3),
                          Text(
                            '±${displayAcc.round()}m',
                            textScaler: compactBadgeScaler,
                            style: tabularMetricStyle(
                              (theme.textTheme.labelSmall ?? const TextStyle())
                                  .copyWith(
                                    color: tokens.isSunMode
                                        ? tokens.inkPrimary
                                        : gpsColor,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              )
            : null;

        final isCalmSingleRow =
            !isCabanaSleep &&
            farDist == null &&
            reroute == null &&
            turnWakeChip == null;

        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: isCalmSingleRow
              ? Row(
                  children: [
                    Flexible(child: expeditionChip),
                    if (gpsChip != null) ...[
                      const SizedBox(width: 6),
                      gpsChip,
                    ],
                  ],
                )
              : Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (isCabanaSleep)
                      Container(
                        key: const ValueKey('nav-stationary-sleep-pill'),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: theme.brightness == Brightness.dark
                              ? tokens.surfaceElevated
                              : HiikoTokens.mint,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: tokens.hairlineBorder,
                            width: tokens.borderWidth,
                          ),
                        ),
                        child: Text(
                          '💤 GPS',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    expeditionChip,
                    ?turnWakeChip,
                    ?gpsChip,
              if (farDist != null) ...[
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.canvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Text(
                    formatDistance(farDist, unit: unit),
                    style: tabularMetricStyle(
                      (theme.textTheme.labelSmall ?? const TextStyle())
                          .copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('nav-access-route-btn'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: tokens.inkPrimary,
                    side: BorderSide(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  onPressed: accessLoading ? null : onToggleAccessRoute,
                  icon: accessLoading
                      ? const SizedBox(
                          width: 12,
                          height: 12,
                          child: CircularProgressIndicator(strokeWidth: 1.8),
                        )
                      : Icon(
                          showingAccessRoute
                              ? Icons.visibility_off_outlined
                              : Icons.alt_route_rounded,
                          size: 14,
                        ),
                  label: Text(
                    localizations.off_trail_show_route,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tokens.inkPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
              if (reroute != null && farDist == null) ...[
                Material(
                  key: const ValueKey('offtrail-open-sheet-chip'),
                  color: tokens.statusWarning.withValues(alpha: 0.14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(
                      color: tokens.statusWarning.withValues(
                        alpha: tokens.isSunMode ? 1.0 : 0.45,
                      ),
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: onOpenOffTrailSheet,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      child: Text(
                        '${localizations.off_trail_how_back} · +${reroute.ascentM.round()} m',
                        style: tabularMetricStyle(
                          (theme.textTheme.labelSmall ?? const TextStyle())
                              .copyWith(
                                color: tokens.isSunMode
                                    ? tokens.inkPrimary
                                    : tokens.statusWarning,
                                fontWeight: FontWeight.w700,
                              ),
                        ),
                      ),
                    ),
                  ),
                ),
                TextButton(
                  key: const ValueKey('offtrail-snooze-btn'),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 4,
                    ),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onSnoozeOffTrail,
                  child: Text(
                    localizations.off_trail_snooze,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: tokens.actionPrimary,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class NavContextModeChip extends StatelessWidget {
  const NavContextModeChip({
    super.key,
    this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData? icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final foreground = selected ? tokens.onActionPrimary : tokens.inkPrimary;
    return Material(
      color: selected ? tokens.actionPrimary : tokens.canvas,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? tokens.actionPrimary : tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 14, color: foreground),
                const SizedBox(width: 4),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: foreground,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
