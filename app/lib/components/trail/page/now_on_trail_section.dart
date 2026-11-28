import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart'
    show TrailLivePollScope;
import 'package:hiiko/components/trail/page/now_on_trail_crowd_chart.dart';
import 'package:hiiko/components/trail/page/now_on_trail_report_widgets.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

typedef NowOnTrailVoteCallback =
    Future<TrailReportModel?> Function(
      TrailReportModel report,
      TrailReportVoteType vote,
    );

AppLocalizations _resolveL10n(BuildContext context) {
  final existing = AppLocalizations.of(context);
  if (existing != null) return existing;
  final locale = Localizations.maybeLocaleOf(context) ?? const Locale('ro');
  final supported = AppLocalizations.supportedLocales.any(
    (l) => l.languageCode == locale.languageCode,
  );
  return lookupAppLocalizations(
    supported ? Locale(locale.languageCode) : const Locale('ro'),
  );
}

/// RD11-4 "Acum pe traseu" section on the trail detail page:
/// anonymous active-hiker count, privacy-floored 14-day busy hours bar chart,
/// active temporary trail alerts with vote confirmation/dismissal, and
/// permanent mountain landmarks.
class NowOnTrailSection extends ConsumerStatefulWidget {
  const NowOnTrailSection({
    super.key,
    required this.trail,
    this.summaryOverride,
    this.poll = false,
    this.now,
    this.onVoteReport,
  });

  final Trail trail;
  final TrailLiveSummary? summaryOverride;
  final bool poll;
  final DateTime Function()? now;
  final NowOnTrailVoteCallback? onVoteReport;

  @override
  ConsumerState<NowOnTrailSection> createState() => _NowOnTrailSectionState();
}

class _NowOnTrailSectionState extends ConsumerState<NowOnTrailSection> {
  final Map<String, TrailReportModel> _localReports =
      <String, TrailReportModel>{};
  final Set<String> _votedReportIds = <String>{};
  final Set<String> _votingReportIds = <String>{};

  @override
  void didUpdateWidget(covariant NowOnTrailSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.trail.id != widget.trail.id) {
      _localReports.clear();
      _votedReportIds.clear();
      _votingReportIds.clear();
    }
  }

  Future<void> _handleVote(
    TrailReportModel report,
    TrailReportVoteType vote,
    DateTime now,
  ) async {
    if (_votingReportIds.contains(report.id) ||
        _votedReportIds.contains(report.id)) {
      return;
    }

    final customVote = widget.onVoteReport;
    final liveService = customVote == null
        ? ref.read(trailLiveServiceProvider)
        : null;
    if (customVote == null &&
        (liveService == null || !liveService.isConfigured)) {
      return;
    }

    final optimistic = report.applyLocalVote(vote, now: now);
    setState(() {
      _votingReportIds.add(report.id);
      _localReports[report.id] = optimistic;
      _votedReportIds.add(report.id);
    });

    try {
      final updated = customVote != null
          ? await customVote(report, vote)
          : await liveService!.voteReport(reportId: report.id, vote: vote);
      if (!mounted) return;
      setState(() {
        if (updated != null) {
          _localReports[report.id] = updated;
        }
        _votingReportIds.remove(report.id);
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _votingReportIds.remove(report.id);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final liveKey =
        widget.summaryOverride == null && isLiveSummaryTrailId(widget.trail.id)
        ? TrailLiveKey(
            widget.trail.id,
            lat: widget.trail.lat,
            lon: widget.trail.lon,
          )
        : null;

    Widget withPoll(Widget child) => (widget.poll && liveKey != null)
        ? TrailLivePollScope(liveKey: liveKey, child: child)
        : child;

    final summary =
        widget.summaryOverride ??
        (liveKey == null
            ? null
            : ref.watch(trailLiveSummaryProvider(liveKey)).value);

    if (summary == null) {
      return withPoll(const SizedBox.shrink());
    }

    final DateTime Function() clock =
        widget.now ?? ref.watch(trailLiveClockProvider);
    final now = clock();
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n = _resolveL10n(context);
    final isRo = l10n.localeName.toLowerCase().startsWith('ro');

    final canVote =
        widget.onVoteReport != null ||
        (ref.watch(trailLiveServiceProvider)?.isConfigured ?? false);

    final mergedReports = <TrailReportModel>[
      for (final r in summary.reports) _localReports[r.id] ?? r,
    ];
    final visibleTempReports = mergedReports
        .where((r) => !r.isPermanent && r.isVisibleAt(now))
        .toList(growable: false);
    final visiblePermanentReports = mergedReports
        .where((r) => r.isPermanent && r.isVisibleAt(now))
        .toList(growable: false);

    final hasBusyHours = summary.hourlyCrowd.any(
      (p) => p.avgHikers >= kHourlyCrowdPrivacyFloor,
    );

    final surfaceColor = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final borderColor = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final inkColor = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final secondaryColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primaryAccent = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final subtleWell = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.sage;
    final activeWell = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;

    final hikers = summary.activeHikers30m;

    return withPoll(
      Container(
        key: const ValueKey('now-on-trail-section'),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: surfaceColor,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: hikers > 0
                        ? primaryAccent
                        : secondaryColor.withValues(alpha: 0.45),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.now_on_trail_title,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      color: inkColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: hikers > 0 ? activeWell : subtleWell,
                borderRadius: BorderRadius.circular(12),
              ),
              child: hikers > 0
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Text(
                          '$hikers',
                          style: HiikoTokens.numbers.copyWith(
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            color: primaryAccent,
                            height: 1.0,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            l10n.active_hikers_count(hikers),
                            style: HiikoTokens.numbers.copyWith(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: inkColor,
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text(
                      l10n.active_hikers_none,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontWeight: FontWeight.w700,
                        color: inkColor,
                      ),
                    ),
            ),
            if (hasBusyHours) ...[
              const SizedBox(height: 16),
              NowOnTrailCrowdChart(
                points: summary.hourlyCrowd,
                l10n: l10n,
                isDark: isDark,
                currentHour: now.hour,
                activeHikers30m: hikers,
              ),
            ],
            const SizedBox(height: 16),
            Text(
              l10n.now_on_trail_active_reports,
              style: theme.textTheme.labelLarge?.copyWith(
                fontFamily: HiikoTokens.fontFamily,
                fontWeight: FontWeight.w700,
                color: inkColor,
              ),
            ),
            const SizedBox(height: 8),
            if (visibleTempReports.isEmpty)
              Text(
                l10n.now_on_trail_no_reports,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: secondaryColor,
                ),
              )
            else
              Column(
                children: [
                  for (var i = 0; i < visibleTempReports.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    NowOnTrailActiveReportRow(
                      report: visibleTempReports[i],
                      now: now,
                      l10n: l10n,
                      isRo: isRo,
                      isDark: isDark,
                      canVote: canVote,
                      hasVoted: _votedReportIds.contains(
                        visibleTempReports[i].id,
                      ),
                      isVoting: _votingReportIds.contains(
                        visibleTempReports[i].id,
                      ),
                      onVote: (vote) =>
                          _handleVote(visibleTempReports[i], vote, now),
                    ),
                  ],
                ],
              ),
            if (visiblePermanentReports.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                l10n.now_on_trail_permanent_points,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  fontWeight: FontWeight.w700,
                  color: inkColor,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final point in visiblePermanentReports)
                    NowOnTrailPermanentPointChip(
                      report: point,
                      l10n: l10n,
                      isDark: isDark,
                    ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
