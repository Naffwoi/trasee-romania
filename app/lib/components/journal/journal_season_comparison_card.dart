import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:hiiko/components/journal/tug_of_war_stat_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/journal/season_comparison_calculator.dart';

/// Terracotta comparison accent for previous-season series and streak icon
/// (hue ~21.6°, safely outside the forbidden 35°–60° yellow/gold band).
const Color _kPreviousSeasonTerracotta = Color(0xFFD98B5F);

/// Year-over-year season comparison card (`K4-3`) with YTD / Full season toggle,
/// bidirectional [TugOfWarStatBar] readouts, streak & winter-day badges, optional
/// companion chips, and navigation to `/journal/compare`.
class JournalSeasonComparisonCard extends StatefulWidget {
  const JournalSeasonComparisonCard({
    super.key,
    required this.hikes,
    this.unit = 'metric',
    this.referenceDate,
    this.initialMode = SeasonCompareMode.yearToDate,
    this.winterHikeKeys,
    this.companionsByHikeKey,
    this.onCompareTap,
  });

  final List<HikeSummary> hikes;
  final String unit;
  final DateTime? referenceDate;
  final SeasonCompareMode initialMode;
  final Set<String>? winterHikeKeys;
  final Map<String, Iterable<String>>? companionsByHikeKey;
  final VoidCallback? onCompareTap;

  @override
  State<JournalSeasonComparisonCard> createState() =>
      _JournalSeasonComparisonCardState();
}

class _JournalSeasonComparisonCardState
    extends State<JournalSeasonComparisonCard> {
  late SeasonCompareMode _mode = widget.initialMode;

  String _formatShortDate(DateTime date, String localeTag) {
    try {
      return DateFormat.MMMd(localeTag).format(date);
    } catch (_) {
      final dd = date.day.toString().padLeft(2, '0');
      final mm = date.month.toString().padLeft(2, '0');
      return '$dd.$mm';
    }
  }

  String _formatDistanceValue(double km, {String? locale}) {
    final meters = km * 1000.0;
    final digits = km >= 100.0 ? 0 : 1;
    return formatDistance(
      meters,
      unit: widget.unit,
      fractionDigits: digits,
      locale: locale,
    );
  }

  String? _distanceDeltaBadge(
    double currentKm,
    double previousKm, {
    String? locale,
  }) {
    final diffKm = currentKm - previousKm;
    if (!diffKm.isFinite || diffKm.abs() < 0.05) return null;
    final sign = diffKm > 0 ? '+' : '-';
    return '$sign${_formatDistanceValue(diffKm.abs(), locale: locale)}';
  }

  String? _elevationDeltaBadge(double currentGainM, double previousGainM) {
    final diffM = currentGainM - previousGainM;
    if (!diffM.isFinite || diffM.abs() < 1.0) return null;
    final sign = diffM > 0 ? '+' : '-';
    return '$sign${formatElevation(diffM.abs(), unit: widget.unit)}';
  }

  void _openCompare(BuildContext context) {
    if (widget.onCompareTap != null) {
      widget.onCompareTap!();
      return;
    }
    context.push('/journal/compare');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final l10n = AppLocalizations.of(context)!;
    final localeTag = Localizations.localeOf(context).toLanguageTag();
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
    final inkSecondary = tokens.isSunMode
        ? Colors.black
        : (isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary);
    final colorCurrent = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final onColorCurrent = tokens.isSunMode
        ? Colors.white
        : (isDark ? HiikoTokens.darkOnPrimary : Colors.white);
    const colorPrevious = _kPreviousSeasonTerracotta;
    final winterIconColor = tokens.isSunMode
        ? HiikoTokens.sunPrimary
        : (isDark ? HiikoTokens.darkPrimary : HiikoTokens.cabinet);

    final referenceDate = (widget.referenceDate ?? DateTime.now()).toLocal();
    final summary = SeasonComparisonCalculator.calculate(
      widget.hikes,
      referenceDate: referenceDate,
      mode: _mode,
      winterHikeKeys: widget.winterHikeKeys,
      companionsByHikeKey: widget.companionsByHikeKey,
    );

    final current = summary.currentSeason;
    final previous = summary.previousSeason;
    final shortRefDate = _formatShortDate(referenceDate, localeTag);

    return Container(
      decoration: BoxDecoration(
        color: cardSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: borderColor,
          width: tokens.borderWidth,
        ),
      ),
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                l10n.seasonCompareTitle,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  color: inkPrimary,
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  _YearLegendChip(
                    color: colorCurrent,
                    label: '${current.year} (${current.activityCount})',
                    inkSecondary: inkSecondary,
                  ),
                  _YearLegendChip(
                    color: colorPrevious,
                    label: '${previous.year} (${previous.activityCount})',
                    inkSecondary: inkSecondary,
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ModeChip(
                chipKey: const ValueKey('season-compare-mode-ytd'),
                label: l10n.seasonCompareYtdLabel(shortRefDate),
                selected: _mode == SeasonCompareMode.yearToDate,
                accentColor: colorCurrent,
                onAccentColor: onColorCurrent,
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                inkPrimary: inkPrimary,
                onTap: () {
                  if (_mode != SeasonCompareMode.yearToDate) {
                    setState(() => _mode = SeasonCompareMode.yearToDate);
                  }
                },
              ),
              _ModeChip(
                chipKey: const ValueKey('season-compare-mode-full'),
                label: l10n.seasonCompareFullSeasonLabel,
                selected: _mode == SeasonCompareMode.fullSeason,
                accentColor: colorCurrent,
                onAccentColor: onColorCurrent,
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                inkPrimary: inkPrimary,
                onTap: () {
                  if (_mode != SeasonCompareMode.fullSeason) {
                    setState(() => _mode = SeasonCompareMode.fullSeason);
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 14),
          TugOfWarStatBar(
            metricLabel: l10n.compareDistanceMetric,
            valueALabel: _formatDistanceValue(
              current.distanceKm,
              locale: localeTag,
            ),
            valueBLabel: _formatDistanceValue(
              previous.distanceKm,
              locale: localeTag,
            ),
            valueA: current.distanceKm,
            valueB: previous.distanceKm,
            deltaBadge: _distanceDeltaBadge(
              current.distanceKm,
              previous.distanceKm,
              locale: localeTag,
            ),
            colorA: colorCurrent,
            colorB: colorPrevious,
          ),
          const SizedBox(height: 14),
          TugOfWarStatBar(
            metricLabel: l10n.compareVerticalGainMetric,
            valueALabel:
                '+${formatElevation(current.elevationGainM, unit: widget.unit)}',
            valueBLabel:
                '+${formatElevation(previous.elevationGainM, unit: widget.unit)}',
            valueA: current.elevationGainM,
            valueB: previous.elevationGainM,
            deltaBadge: _elevationDeltaBadge(
              current.elevationGainM,
              previous.elevationGainM,
            ),
            colorA: colorCurrent,
            colorB: colorPrevious,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _StatBadge(
                icon: Icons.local_fire_department_rounded,
                iconColor: _kPreviousSeasonTerracotta,
                label: l10n.seasonCompareStreakDays(current.longestStreakDays),
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                inkPrimary: inkPrimary,
              ),
              _StatBadge(
                icon: Icons.ac_unit_rounded,
                iconColor: winterIconColor,
                label: l10n.seasonCompareWinterDays(current.winterDays),
                surfaceColor: pillSurface,
                borderColor: borderColor,
                borderWidth: tokens.borderWidth,
                inkPrimary: inkPrimary,
              ),
            ],
          ),
          if (summary.recentCompanions.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              l10n.seasonCompareRodeWithTitle,
              style: theme.textTheme.labelMedium?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w600,
                color: inkSecondary,
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final companion in summary.recentCompanions)
                  _CompanionChip(
                    name: companion.name,
                    daysCount: companion.daysCount,
                    surfaceColor: pillSurface,
                    borderColor: borderColor,
                    borderWidth: tokens.borderWidth,
                    inkPrimary: inkPrimary,
                  ),
              ],
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              key: const ValueKey('season-compare-open-button'),
              onPressed: () => _openCompare(context),
              style: OutlinedButton.styleFrom(
                foregroundColor: colorCurrent,
                minimumSize: const Size(0, 44),
                side: BorderSide(
                  color: borderColor,
                  width: tokens.borderWidth,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
              ),
              icon: const Icon(Icons.compare_arrows_rounded, size: 18),
              label: Text(
                l10n.compareOpenButton,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _YearLegendChip extends StatelessWidget {
  const _YearLegendChip({
    required this.color,
    required this.label,
    required this.inkSecondary,
  });

  final Color color;
  final String label;
  final Color inkSecondary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: HiikoTokens.numbers.merge(
            (theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11))
                .copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: inkSecondary,
                  fontWeight: FontWeight.w600,
                ),
          ),
        ),
      ],
    );
  }
}

class _ModeChip extends StatelessWidget {
  const _ModeChip({
    required this.chipKey,
    required this.label,
    required this.selected,
    required this.accentColor,
    required this.onAccentColor,
    required this.surfaceColor,
    required this.borderColor,
    required this.borderWidth,
    required this.inkPrimary,
    required this.onTap,
  });

  final Key chipKey;
  final String label;
  final bool selected;
  final Color accentColor;
  final Color onAccentColor;
  final Color surfaceColor;
  final Color borderColor;
  final double borderWidth;
  final Color inkPrimary;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        key: chipKey,
        color: selected ? accentColor : surfaceColor,
        borderRadius: BorderRadius.circular(999),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: selected ? accentColor : borderColor,
                width: borderWidth,
              ),
            ),
            child: Text(
              label,
              style: HiikoTokens.numbers.merge(
                (theme.textTheme.labelMedium ?? const TextStyle(fontSize: 12))
                    .copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: selected ? onAccentColor : inkPrimary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _StatBadge extends StatelessWidget {
  const _StatBadge({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.surfaceColor,
    required this.borderColor,
    required this.borderWidth,
    required this.inkPrimary,
  });

  final IconData icon;
  final Color iconColor;
  final String label;
  final Color surfaceColor;
  final Color borderColor;
  final double borderWidth;
  final Color inkPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
          Icon(icon, size: 15, color: iconColor),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: HiikoTokens.numbers.merge(
                (theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11))
                    .copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: inkPrimary,
                      fontWeight: FontWeight.w600,
                    ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompanionChip extends StatelessWidget {
  const _CompanionChip({
    required this.name,
    required this.daysCount,
    required this.surfaceColor,
    required this.borderColor,
    required this.borderWidth,
    required this.inkPrimary,
  });

  final String name;
  final int daysCount;
  final Color surfaceColor;
  final Color borderColor;
  final double borderWidth;
  final Color inkPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: borderColor,
          width: borderWidth,
        ),
      ),
      child: Text(
        '$name · $daysCount',
        style: HiikoTokens.numbers.merge(
          (theme.textTheme.labelSmall ?? const TextStyle(fontSize: 11))
              .copyWith(
                fontFamily: HiikoTokens.fontFamily,
                color: inkPrimary,
                fontWeight: FontWeight.w600,
              ),
        ),
      ),
    );
  }
}
