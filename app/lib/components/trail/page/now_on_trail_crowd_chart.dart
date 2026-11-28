import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Privacy floor for rendering a busy-hours bucket (matches backend RD11-7).
const int kHourlyCrowdPrivacyFloor = 3;

/// 14-day hourly crowd bar chart rendered inside `NowOnTrailSection`.
class NowOnTrailCrowdChart extends StatelessWidget {
  const NowOnTrailCrowdChart({
    super.key,
    required this.points,
    required this.l10n,
    required this.isDark,
    this.currentHour,
    this.activeHikers30m = 0,
  });

  final List<HourlyCrowdPoint> points;
  final AppLocalizations l10n;
  final bool isDark;
  final int? currentHour;
  final int activeHikers30m;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final byHour = <int, int>{};
    for (final p in points) {
      if (p.hour >= 0 && p.hour <= 23) {
        final safeCount = p.avgHikers >= kHourlyCrowdPrivacyFloor
            ? p.avgHikers
            : 0;
        final existing = byHour[p.hour] ?? 0;
        if (safeCount > existing) {
          byHour[p.hour] = safeCount;
        }
      }
    }

    var minHour = 6;
    var maxHour = 19;
    var maxAvg = 1;
    for (final entry in byHour.entries) {
      if (entry.value >= kHourlyCrowdPrivacyFloor) {
        if (entry.key < minHour) minHour = entry.key;
        if (entry.key > maxHour) maxHour = entry.key;
        if (entry.value > maxAvg) maxAvg = entry.value;
      }
    }

    final hours = <int>[for (var h = minHour; h <= maxHour; h++) h];
    final currentColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final barColor = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;

    final effectiveHour = currentHour ?? DateTime.now().hour;
    final currentAvg = byHour[effectiveHour] ?? 0;
    final isBusyNow =
        activeHikers30m >= 10 || (maxAvg > 0 && currentAvg >= maxAvg * 0.7);
    final statusLabel = isBusyNow
        ? l10n.trail_crowd_now_busy
        : l10n.trail_crowd_now_quiet;

    final span = maxHour - minHour;
    final tickHours = <int>{
      minHour,
      minHour + (span ~/ 3),
      minHour + ((span * 2) ~/ 3),
      maxHour,
    }.toList()..sort();

    return Column(
      key: const ValueKey('now-on-trail-busy-hours'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.now_on_trail_busy_hours_title,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  color: inkColor,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              statusLabel,
              style: theme.textTheme.bodySmall?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w600,
                color: secondaryColor,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          height: 54,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < hours.length; i++)
                Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(
                      left: i == 0 ? 0 : 2,
                      right: i == hours.length - 1 ? 0 : 2,
                    ),
                    child: Builder(
                      builder: (_) {
                        final h = hours[i];
                        final avg = byHour[h] ?? 0;
                        final isCurrent = h == effectiveHour;
                        final height = avg >= kHourlyCrowdPrivacyFloor
                            ? math.max(10.0, 50.0 * (avg / maxAvg))
                            : 6.0;
                        return Container(
                          height: height,
                          decoration: BoxDecoration(
                            color: isCurrent ? currentColor : barColor,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                              bottom: Radius.circular(2),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final h in tickHours)
              Flexible(
                child: Text(
                  '$h',
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.clip,
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 11,
                    color: secondaryColor,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          l10n.now_on_trail_busy_hours_caption,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: secondaryColor,
          ),
        ),
      ],
    );
  }
}
