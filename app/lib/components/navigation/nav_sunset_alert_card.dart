import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Single sunset alert bottom card (D06).
///
/// Uses `warning` tint accent (never solid red fill), shows `"Apune în ..."` /
/// `"Până jos ai nevoie de ..."`, a mint advice box, `"Arată coborârea"`
/// (forest), and `"Am lanternă, continui"` (tonal, snoozes 30 min).
class NavSunsetAlertCard extends StatelessWidget {
  const NavSunsetAlertCard({
    super.key,
    required this.sunsetTime,
    required this.isAfterSunset,
    required this.isRidgeSunset,
    required this.onDismiss,
    required this.onSnooze30m,
    this.timeUntilSunset,
    this.remainingDescentDuration,
    this.shortestDescentVia,
    this.onShowDescent,
    this.clock,
  });

  final DateTime sunsetTime;
  final bool isAfterSunset;
  final bool isRidgeSunset;
  final VoidCallback onDismiss;
  final VoidCallback onSnooze30m;
  final Duration? timeUntilSunset;
  final Duration? remainingDescentDuration;
  final String? shortestDescentVia;
  final VoidCallback? onShowDescent;
  final DateTime Function()? clock;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;

    final nowLocal = (clock ?? DateTime.now)().toLocal();
    final effectiveUntil =
        timeUntilSunset ?? sunsetTime.toLocal().difference(nowLocal);
    final bool isBeforeSunriseDark =
        isAfterSunset && effectiveUntil > const Duration(hours: 10);
    final bool sunAlreadySet =
        effectiveUntil <= Duration.zero || isBeforeSunriseDark;
    final String title = isBeforeSunriseDark
        ? l10n.nav_sunset_still_dark
        : (sunAlreadySet
              ? l10n.nav_sunset_passed
              : l10n.nav_sunset_in(formatDuration(effectiveUntil)));

    final String subtitle = remainingDescentDuration != null &&
            remainingDescentDuration! > Duration.zero
        ? l10n.nav_sunset_descent_need(
            formatDuration(remainingDescentDuration),
          )
        : (isAfterSunset || sunAlreadySet
              ? l10n.nav_sunset_alert_after_body(
                  formatClockRounded(sunsetTime.toLocal()),
                )
              : l10n.nav_sunset_alert_30_body(
                  formatClockRounded(sunsetTime.toLocal()),
                ));

    final via = shortestDescentVia?.trim() ?? '';
    final advice = via.isNotEmpty
        ? l10n.nav_sunset_advice_via(via)
        : l10n.nav_sunset_advice_generic;

    final warningAccent = tokens.statusWarning;
    final iconCircleBg = isDark
        ? warningAccent.withValues(alpha: 0.2)
        : Color.alphaBlend(
            warningAccent.withValues(alpha: 0.12),
            tokens.surfaceCard,
          );
    final mintBg = isDark ? tokens.surfaceElevated : HiikoTokens.mint;
    final tonalBg = isDark ? tokens.surfaceElevated : HiikoTokens.sage;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('nav-sunset-alert-card'),
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 18),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(
            color: warningAccent.withValues(alpha: tokens.isSunMode ? 1.0 : 0.35),
            width: tokens.borderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.16),
              blurRadius: 20,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 48,
                  height: 48,
                  decoration: BoxDecoration(
                    color: iconCircleBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    sunAlreadySet
                        ? Icons.nights_stay_outlined
                        : Icons.wb_twilight_rounded,
                    color: warningAccent,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: tabularMetricStyle(
                          theme.textTheme.titleLarge?.copyWith(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 19,
                              ) ??
                              TextStyle(
                                color: tokens.inkPrimary,
                                fontWeight: FontWeight.w800,
                                fontSize: 19,
                              ),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        subtitle,
                        style: tabularMetricStyle(
                          theme.textTheme.bodyMedium?.copyWith(
                                color: tokens.inkSecondary,
                                fontWeight: FontWeight.w500,
                              ) ??
                              TextStyle(
                                color: tokens.inkSecondary,
                                fontWeight: FontWeight.w500,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              key: const ValueKey('nav-sunset-advice-box'),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: mintBg,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Text(
                advice,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: tokens.inkPrimary,
                  height: 1.35,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(height: 14),
            FilledButton(
              key: const ValueKey('nav-sunset-descent-btn'),
              onPressed: onShowDescent ?? onDismiss,
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              child: Text(
                l10n.nav_sunset_show_descent,
                style: const TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 15,
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              key: const ValueKey('nav-sunset-snooze-btn'),
              onPressed: onSnooze30m,
              style: FilledButton.styleFrom(
                backgroundColor: tonalBg,
                foregroundColor: tokens.inkPrimary,
                elevation: 0,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(25),
                ),
              ),
              child: Text(
                l10n.nav_sunset_have_headlamp,
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
