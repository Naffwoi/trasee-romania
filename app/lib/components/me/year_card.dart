import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';

const double _kEverestMeters = 8849.0;

/// Breaks [gainM] into the localized Everest comparison parameters.
({bool belowEverest, int pct, int whole, String frac}) everestPhraseParts(
  double gainM,
) {
  if (gainM < _kEverestMeters) {
    final pct = (gainM / _kEverestMeters * 100).round().clamp(0, 99);
    return (belowEverest: true, pct: pct, whole: 0, frac: 'none');
  }
  final ratio = gainM / _kEverestMeters;
  final whole = ratio.floor();
  final rem = ratio - whole;
  if (rem < 0.15) {
    return (belowEverest: false, pct: 100, whole: whole, frac: 'none');
  }
  if (rem < 0.42) {
    return (belowEverest: false, pct: 100, whole: whole, frac: 'third');
  }
  if (rem < 0.58) {
    return (belowEverest: false, pct: 100, whole: whole, frac: 'half');
  }
  if (rem < 0.85) {
    return (belowEverest: false, pct: 100, whole: whole, frac: 'twothirds');
  }
  return (belowEverest: false, pct: 100, whole: whole + 1, frac: 'none');
}

/// Formats the localized Everest elevation comparison phrase for [gainM].
String formatEverestPhrase(AppLocalizations l10n, double gainM) {
  final parts = everestPhraseParts(gainM);
  if (parts.belowEverest) {
    return l10n.me_everest_pct(parts.pct);
  }
  return l10n.me_everest(parts.whole, parts.frac);
}

/// Current-year summary card on the Eu tab.
class YearCard extends ConsumerWidget {
  const YearCard({super.key, required this.stats});

  final JournalStats stats;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    String unit;
    try {
      unit = ref.watch(unitProvider);
    } catch (_) {
      unit = 'metric';
    }
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final textSecondary = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final accentGreen = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    return Material(
      color: surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              l10n.me_year_title(stats.year),
              style: theme.textTheme.titleMedium?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: ink,
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _YearMetric(
                    value: '${stats.hikesThisYear}',
                    label: l10n.me_year_hikes,
                    ink: ink,
                    textSecondary: textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _YearMetric(
                    value: formatDistance(
                      stats.kmThisYear * 1000,
                      unit: unit,
                      fractionDigits: 0,
                    ),
                    label: l10n.me_year_walked,
                    ink: ink,
                    textSecondary: textSecondary,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _YearMetric(
                    value: formatElevation(stats.gainThisYear, unit: unit),
                    label: l10n.me_year_climbed,
                    ink: ink,
                    textSecondary: textSecondary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              stats.hikesThisYear == 0
                  ? l10n.me_year_none
                  : formatEverestPhrase(l10n, stats.gainThisYear),
              style: theme.textTheme.bodyMedium?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: stats.hikesThisYear == 0 ? textSecondary : accentGreen,
                fontWeight: stats.hikesThisYear == 0
                    ? FontWeight.w400
                    : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _YearMetric extends StatelessWidget {
  const _YearMetric({
    required this.value,
    required this.label,
    required this.ink,
    required this.textSecondary,
  });

  final String value;
  final String label;
  final Color ink;
  final Color textSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: HiikoTokens.numbers.copyWith(
            fontSize: 22,
            fontWeight: FontWeight.w700,
            color: ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            fontFamily: HiikoTokens.fontFamily,
            color: textSecondary,
          ),
        ),
      ],
    );
  }
}
