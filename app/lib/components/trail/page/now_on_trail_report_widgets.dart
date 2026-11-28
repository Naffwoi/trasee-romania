import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

String _categoryLabel(AppLocalizations l10n, TrailReportCategory category) =>
    switch (category) {
      TrailReportCategory.bear => l10n.report_kind_bear,
      TrailReportCategory.deer => l10n.report_kind_deer,
      TrailReportCategory.shepherdDogs => l10n.report_kind_dogs,
      TrailReportCategory.iceMud => l10n.report_kind_ice_mud,
      TrailReportCategory.fallenTreeTerrain => l10n.report_kind_fallen_tree,
      TrailReportCategory.snow => l10n.report_kind_snow,
      TrailReportCategory.spring => l10n.report_kind_spring,
      TrailReportCategory.viewpoint => l10n.report_kind_viewpoint,
      TrailReportCategory.shelter => l10n.report_kind_shelter,
    };

String _formatRemainingTime(
  DateTime expiresAt,
  DateTime now, {
  required bool isRo,
}) {
  final diff = expiresAt.toUtc().difference(now.toUtc());
  final totalMin = diff.inMinutes;
  if (totalMin <= 1) return '1 min';
  if (totalMin < 60) return '$totalMin min';
  final hours = diff.inHours;
  if (hours < 24) {
    final remMin = totalMin % 60;
    return remMin > 0 ? '${hours}h ${remMin}m' : '${hours}h';
  }
  final days = diff.inDays;
  if (isRo) {
    return days == 1 ? '1 zi' : '$days zile';
  }
  return '${days}d';
}

/// Temporary trail report row with confirmation/dismissal voting controls.
class NowOnTrailActiveReportRow extends StatelessWidget {
  const NowOnTrailActiveReportRow({
    super.key,
    required this.report,
    required this.now,
    required this.l10n,
    required this.isRo,
    required this.isDark,
    required this.canVote,
    required this.hasVoted,
    required this.isVoting,
    required this.onVote,
  });

  final TrailReportModel report;
  final DateTime now;
  final AppLocalizations l10n;
  final bool isRo;
  final bool isDark;
  final bool canVote;
  final bool hasVoted;
  final bool isVoting;
  final ValueChanged<TrailReportVoteType> onVote;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final cardBg = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final primaryAccent = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    final title = _categoryLabel(l10n, report.category);
    final note = report.note.trim();
    final expiresLabel = report.expiresAt != null
        ? l10n.now_on_trail_expires_in(
            _formatRemainingTime(report.expiresAt!, now, isRo: isRo),
          )
        : null;
    final votesLabel = l10n.now_on_trail_votes_summary(
      report.confirmCount < 1 ? 1 : report.confirmCount,
      math.max(0, report.dismissCount),
    );

    return Container(
      key: ValueKey('now-on-trail-report-${report.id}'),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ReportCategoryIcon(
                category: report.category,
                size: 18,
                wellSize: 34,
                isDark: isDark,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: inkColor,
                      ),
                    ),
                    if (note.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        note,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: inkColor,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      children: [
                        if (expiresLabel != null)
                          Text(
                            expiresLabel,
                            style: HiikoTokens.numbers.copyWith(
                              fontSize: 12,
                              color: secondaryColor,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        Text(
                          votesLabel,
                          style: HiikoTokens.numbers.copyWith(
                            fontSize: 12,
                            color: secondaryColor,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (canVote) ...[
            const SizedBox(height: 10),
            if (hasVoted)
              Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 15,
                    color: primaryAccent,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      l10n.report_vote_thanks,
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        color: primaryAccent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton(
                    key: ValueKey('now-on-trail-vote-confirm-${report.id}'),
                    onPressed: isVoting
                        ? null
                        : () => onVote(TrailReportVoteType.confirm),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      side: BorderSide(color: primaryAccent),
                      foregroundColor: primaryAccent,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      l10n.report_still_there,
                      style: const TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  OutlinedButton(
                    key: ValueKey('now-on-trail-vote-dismiss-${report.id}'),
                    onPressed: isVoting
                        ? null
                        : () => onVote(TrailReportVoteType.dismiss),
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 6,
                      ),
                      side: BorderSide(color: borderColor),
                      foregroundColor: secondaryColor,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                    ),
                    child: Text(
                      l10n.report_gone,
                      style: const TextStyle(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
          ],
        ],
      ),
    );
  }
}

/// Chip displaying a permanent mountain landmark along the trail.
class NowOnTrailPermanentPointChip extends StatelessWidget {
  const NowOnTrailPermanentPointChip({
    super.key,
    required this.report,
    required this.l10n,
    required this.isDark,
  });

  final TrailReportModel report;
  final AppLocalizations l10n;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final palette = reportCategoryPalette(report.category, isDark: isDark);
    final label = _categoryLabel(l10n, report.category);
    final note = report.note.trim();
    final statusSuffix =
        (report.category == TrailReportCategory.spring && report.isDryOrClosed)
        ? ' · ${l10n.report_spring_dry}'
        : '';
    final fullText = note.isNotEmpty
        ? '$label$statusSuffix · $note'
        : '$label$statusSuffix';

    return Container(
      key: ValueKey('now-on-trail-permanent-${report.id}'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: palette.bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          ReportCategoryIcon(
            category: report.category,
            size: 15,
            withWell: false,
            isDark: isDark,
          ),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              fullText,
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 12.5,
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
