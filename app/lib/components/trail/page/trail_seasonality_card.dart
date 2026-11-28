import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/trail/trail_seasonality_calculator.dart';

/// 12-month seasonality bar chart card (`J3-4`) with Carpathian winter
/// safety advisory when `profile.alpineWinterAdvisory` is true.
class TrailSeasonalityCard extends StatelessWidget {
  const TrailSeasonalityCard({
    super.key,
    required this.profile,
  });

  final TrailSeasonalityProfile profile;

  static const List<String> _roMonthInitials = [
    'I',
    'F',
    'M',
    'A',
    'M',
    'I',
    'I',
    'A',
    'S',
    'O',
    'N',
    'D',
  ];

  static const List<String> _enMonthInitials = [
    'J',
    'F',
    'M',
    'A',
    'M',
    'J',
    'J',
    'A',
    'S',
    'O',
    'N',
    'D',
  ];

  static String formatBestMonths(List<int> months, String localeStr) {
    if (months.isEmpty) return '';
    final sorted = months.toSet().toList()..sort();
    final fmt = DateFormat.MMM(localeStr);

    String monthName(int m) {
      final raw = fmt.format(DateTime(2026, m.clamp(1, 12)));
      if (raw.isEmpty) return m.toString();
      return raw[0].toUpperCase() + raw.substring(1).replaceAll('.', '');
    }

    // Group contiguous ranges (e.g. [7, 8, 9] -> "Iul–Sep") for clean copy.
    final ranges = <String>[];
    var start = sorted.first;
    var prev = sorted.first;
    for (var i = 1; i < sorted.length; i++) {
      final cur = sorted[i];
      if (cur == prev + 1) {
        prev = cur;
      } else {
        ranges.add(
          start == prev
              ? monthName(start)
              : '${monthName(start)}–${monthName(prev)}',
        );
        start = cur;
        prev = cur;
      }
    }
    ranges.add(
      start == prev
          ? monthName(start)
          : '${monthName(start)}–${monthName(prev)}',
    );
    return ranges.join(', ');
  }

  static Color _barColor(
    SeasonPopularity pop,
    OutdoorTokens tokens,
    bool isDark,
  ) {
    return switch (pop) {
      SeasonPopularity.high =>
        isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
      SeasonPopularity.medium =>
        isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint,
      SeasonPopularity.low => tokens.hairlineBorder,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final localeStr = Localizations.maybeLocaleOf(context)?.toString() ?? 'ro';
    final isRo = localeStr.toLowerCase().startsWith('ro');
    final initials = isRo ? _roMonthInitials : _enMonthInitials;
    final bestMonthsText = formatBestMonths(profile.bestMonths, localeStr);

    return Container(
      key: const ValueKey('trail-seasonality-card'),
      margin: const EdgeInsets.only(bottom: 16),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.calendar_month_outlined,
                size: 18,
                color: tokens.actionPrimary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l10n.seasonalityTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
          if (bestMonthsText.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              l10n.seasonalityBestMonthsLabel(bestMonthsText),
              style: theme.textTheme.bodySmall?.copyWith(
                color: tokens.inkSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (var i = 0; i < profile.months.length && i < 12; i++) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        height: 46,
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: Container(
                            key: ValueKey(
                              'seasonality-bar-${profile.months[i].month}',
                            ),
                            width: double.infinity,
                            height: math.max(
                              8.0,
                              profile.months[i].score * 46.0,
                            ),
                            decoration: BoxDecoration(
                              color: _barColor(
                                profile.months[i].popularity,
                                tokens,
                                isDark,
                              ),
                              borderRadius: BorderRadius.circular(5),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        initials[i],
                        style: tabularMetricStyle(
                          theme.textTheme.labelSmall!.copyWith(
                            color: profile.months[i].popularity ==
                                    SeasonPopularity.high
                                ? tokens.inkPrimary
                                : tokens.inkSecondary,
                            fontWeight: profile.months[i].popularity ==
                                    SeasonPopularity.high
                                ? FontWeight.w800
                                : FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          if (profile.alpineWinterAdvisory) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('trail-seasonality-winter-advisory'),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: tokens.isSunMode
                    ? tokens.canvas
                    : tokens.statusWarning.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: tokens.isSunMode
                      ? tokens.statusWarning
                      : tokens.statusWarning.withValues(alpha: 0.45),
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.ac_unit_rounded,
                    size: 16,
                    color: tokens.statusWarning,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      l10n.seasonalityWinterAdvisory,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: tokens.isSunMode
                            ? tokens.inkPrimary
                            : tokens.statusWarning,
                        fontWeight: FontWeight.w700,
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
