import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Compact live winter / ski-touring telemetry strip displaying descent runs,
/// vertical drop (`D-`), top speed, and a calm lift auto-detection advisory
/// when riding a chairlift or gondola (`K1-3`).
class SkiTouringStatsStrip extends StatelessWidget {
  const SkiTouringStatsStrip({
    super.key,
    required this.runCount,
    required this.descentMeters,
    required this.topSpeedKmh,
    this.onLiftDetected = false,
  });

  final int runCount;
  final double descentMeters;
  final double topSpeedKmh;
  final bool onLiftDetected;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark && !tokens.isSunMode;

    final cardSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurface : HiikoTokens.surface);
    final pillSurface = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage);
    final borderColor = tokens.isSunMode
        ? HiikoTokens.ink
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final inkPrimary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final accentPrimary = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final tipBg = tokens.isSunMode
        ? HiikoTokens.surface
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);
    final tipAccent = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.cabinet);
    final tipBorder = tokens.isSunMode
        ? HiikoTokens.ink
        : tipAccent.withValues(alpha: 0.45);

    final safeRuns = math.max(0, runCount);
    final safeDescent = descentMeters.isFinite
        ? descentMeters.abs().round()
        : 0;
    final safeTopSpeed = (topSpeedKmh.isFinite && topSpeedKmh >= 0)
        ? topSpeedKmh
        : 0.0;

    final pillTextStyle = HiikoTokens.numbers.merge(
      (theme.textTheme.labelMedium ?? const TextStyle(fontSize: 12)).copyWith(
        fontFamily: HiikoTokens.fontFamily,
        color: inkPrimary,
        fontWeight: FontWeight.w700,
      ),
    );

    return Container(
      key: const ValueKey('ski-touring-stats-strip'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: cardSurface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: borderColor,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _StatPill(
                pillKey: const ValueKey('ski-stats-runs'),
                icon: Icons.downhill_skiing_rounded,
                label: l10n.winterStatsRunsCount(safeRuns),
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                iconColor: accentPrimary,
                textStyle: pillTextStyle,
              ),
              _StatPill(
                pillKey: const ValueKey('ski-stats-descent'),
                icon: Icons.south_east_rounded,
                label: l10n.winterStatsDescentM(safeDescent),
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                iconColor: accentPrimary,
                textStyle: pillTextStyle,
              ),
              _StatPill(
                pillKey: const ValueKey('ski-stats-top-speed'),
                icon: Icons.speed_rounded,
                label: l10n.winterStatsTopSpeed(
                  formatDecimal(safeTopSpeed, maxDecimals: 1, fixedDecimals: true, locale: l10n.localeName),
                ),
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                iconColor: accentPrimary,
                textStyle: pillTextStyle,
              ),
            ],
          ),
          if (onLiftDetected) ...[
            const SizedBox(height: 8),
            Container(
              key: const ValueKey('ski-lift-auto-detect-tip'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: tipBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tipBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: tipAccent,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.winterLiftAutoDetectTip,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: inkPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({
    required this.pillKey,
    required this.icon,
    required this.label,
    required this.surfaceColor,
    required this.borderColor,
    required this.borderWidth,
    required this.iconColor,
    required this.textStyle,
  });

  final Key pillKey;
  final IconData icon;
  final String label;
  final Color surfaceColor;
  final Color borderColor;
  final double borderWidth;
  final Color iconColor;
  final TextStyle textStyle;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: pillKey,
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: borderColor,
          width: borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: iconColor),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: textStyle,
            ),
          ),
        ],
      ),
    );
  }
}
