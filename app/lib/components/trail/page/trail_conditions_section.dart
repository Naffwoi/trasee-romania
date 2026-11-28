import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/components/navigation/waze_report_sheet.dart';
import 'package:hiiko/components/trail/trail_conditions_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/live/trail_conditions.dart';
import 'package:hiiko/util/trail/trail_conditions_tally.dart';

String _formatAlongTrackKm(double meters, {String? locale}) {
  return formatDecimal(meters / 1000.0, maxDecimals: 1, locale: locale);
}

class TrailConditionsSection extends ConsumerWidget {
  final Trail trail;

  const TrailConditionsSection({super.key, required this.trail});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final comments =
        ref.watch(commentProvider(trail.id)).value ?? const <Comment>[];
    final liveKey = TrailLiveKey(trail.id, lat: trail.lat, lon: trail.lon);
    final liveSummary = ref.watch(trailLiveSummaryProvider(liveKey)).value;
    final now = ref.watch(trailLiveClockProvider)();

    final reports =
        liveSummary?.visibleReports(now: now) ?? const <TrailReportModel>[];
    final envHazards =
        liveSummary?.envHazards ?? const <TrailEnvHazardModel>[];

    final tally = tallyConditions(comments, reports, now);
    final liveStripSummary = summarizeTrailConditions(reports, now);
    if (tally.chips.isEmpty &&
        tally.located.isEmpty &&
        envHazards.isEmpty &&
        !liveStripSummary.hasAny) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));

    return Container(
      key: const ValueKey('trail-conditions-today'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: theme.colorScheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.trail_conditions_today,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (tally.hikers > 0)
                Text(
                  l10n.trail_conditions_from(tally.hikers),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          TrailConditionsStrip(reports: reports, now: now),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final hz in envHazards) _HazardChip(hazard: hz),
              for (final (condition, count) in tally.chips)
                _ConditionChip(
                  label: '${trailConditionLabel(l10n, condition)} · $count',
                ),
              for (final report in tally.located)
                _LocatedReportChip(
                  report: report,
                  l10n: l10n,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ConditionChip extends StatelessWidget {
  const _ConditionChip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: theme.textTheme.labelMedium?.copyWith(
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _LocatedReportChip extends StatelessWidget {
  const _LocatedReportChip({
    required this.report,
    required this.l10n,
  });

  final TrailReportModel report;
  final AppLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final palette = reportCategoryPalette(report.category, isDark: isDark);
    final catLabel = reportCategoryLabel(l10n, report.category);
    final count = report.confirmCount < 1 ? 1 : report.confirmCount;
    final alongM = report.alongTrackM;
    final text = alongM != null
        ? '${l10n.trail_condition_at_km(catLabel, _formatAlongTrackKm(alongM, locale: l10n.localeName))} · $count'
        : '$catLabel · $count';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: palette.bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ReportCategoryIcon(
            category: report.category,
            size: 14,
            withWell: false,
            isDark: isDark,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              text,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: palette.fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _HazardChip extends StatelessWidget {
  const _HazardChip({required this.hazard});

  final TrailEnvHazardModel hazard;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final danger = hazard.severity == 'danger';
    final bg = danger
        ? (isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg)
        : (isDark
              ? HiikoTokens.darkSurfaceElevated
              : HiikoTokens.warning.withValues(alpha: 0.14));
    final fg = danger
        ? (isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText)
        : (isDark ? HiikoTokens.darkWarning : HiikoTokens.warning);
    final icon = switch (hazard.hazardType) {
      'wildfire' => FontAwesomeIcons.fire,
      'flood' => FontAwesomeIcons.water,
      _ => FontAwesomeIcons.triangleExclamation,
    };
    final label = hazard.title.isNotEmpty ? hazard.title : hazard.hazardType;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FaIcon(icon, size: 12, color: fg),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
