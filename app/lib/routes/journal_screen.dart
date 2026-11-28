import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/base/trail_collection_map.dart';
import 'package:hiiko/components/journal/journal_today_stats_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

export 'package:hiiko/components/journal/journal_today_stats_card.dart';

/// Journal screen (S01): Romania massif map on top with a floating sheet
/// showing search, title, "+", season summary, and hike day rows.
class JournalScreen extends ConsumerWidget {
  const JournalScreen({
    super.key,
    this.initialFocus,
    this.mapBuilder,
    this.now,
  });

  final String? initialFocus;
  final Widget Function(BuildContext context, List<HikeSummary> hikes)?
      mapBuilder;
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final hikesAsync = ref.watch(myHikesProvider);
    final statsAsync = ref.watch(journalStatsProvider);
    const unit = 'metric';
    final localeTag = Localizations.localeOf(context).toLanguageTag();

    final hikes = hikesAsync.value;
    final stats = statsAsync.value;
    final isLoading =
        (hikesAsync.isLoading && !hikesAsync.hasValue) ||
        (statsAsync.isLoading && !statsAsync.hasValue);
    final currentNow = now ?? DateTime.now();

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Stack(
        children: [
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            height: 300,
            child: mapBuilder != null
                ? mapBuilder!(context, hikes ?? const [])
                : _JournalTracksMap(hikes: hikes ?? const []),
          ),
          Positioned(
            top: MediaQuery.of(context).padding.top + 8,
            left: 12,
            child: _CircleActionButton(
              key: const ValueKey('journal-back-button'),
              icon: Icons.arrow_back_rounded,
              tooltip: l10n.trail_action_back,
              onPressed: () {
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go('/me');
                }
              },
            ),
          ),
          Positioned.fill(
            top: 210,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(8, 0, 8, 0),
              child: Container(
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(24),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: tokens.inkPrimary.withValues(alpha: 0.08),
                      blurRadius: 18,
                      offset: const Offset(0, -4),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
                      child: Row(
                        children: [
                          _CircleActionButton(
                            icon: Icons.search_rounded,
                            tooltip: l10n.vf45_journal_title,
                            onPressed: () => context.push('/search'),
                          ),
                          Expanded(
                            child: Text(
                              l10n.vf45_journal_title,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                                color: tokens.inkPrimary,
                              ),
                            ),
                          ),
                          _CircleActionButton(
                            icon: Icons.add_rounded,
                            tooltip: l10n.vf45_journal_upcoming,
                            onPressed: () => context.push('/trips'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: isLoading
                          ? Center(
                              child: CircularProgressIndicator(
                                color: tokens.actionPrimary,
                              ),
                            )
                          : (hikes == null || hikes.isEmpty)
                          ? Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  l10n.journal_empty,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontSize: 15,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                              children: [
                                _ProfileSummaryRow(
                                  hikes: hikes,
                                  stats: stats,
                                  unit: unit,
                                ),
                                const SizedBox(height: 16),
                                _SeasonCard(
                                  year: currentNow.year,
                                  hikes: hikes,
                                  stats: stats,
                                  unit: unit,
                                ),
                                const SizedBox(height: 16),
                                JournalTodayStatsCard(
                                  hikes: hikes,
                                  now: currentNow,
                                  unit: unit,
                                ),
                                const SizedBox(height: 14),
                                for (final hike in hikes) ...[
                                  _DayRow(
                                    hike: hike,
                                    unit: unit,
                                    localeTag: localeTag,
                                  ),
                                  const SizedBox(height: 10),
                                ],
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CircleActionButton extends StatelessWidget {
  const _CircleActionButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Material(
      color: tokens.surfaceCard,
      shape: CircleBorder(side: BorderSide(color: tokens.hairlineBorder)),
      elevation: 1,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        icon: Icon(icon, size: 20, color: tokens.inkPrimary),
      ),
    );
  }
}

class _ProfileSummaryRow extends StatelessWidget {
  const _ProfileSummaryRow({
    required this.hikes,
    required this.stats,
    required this.unit,
  });

  final List<HikeSummary> hikes;
  final JournalStats? stats;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final totalGain = hikes.fold<double>(
      0,
      (sum, h) => sum + (h.elevationGainM.isFinite ? h.elevationGainM : 0),
    );
    final days = hikes.length;
    final gainStr = formatElevation(totalGain, unit: unit);

    return Row(
      children: [
        CircleAvatar(
          radius: 18,
          backgroundColor: tokens.actionPrimary,
          child: Text(
            'G',
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 15,
              fontWeight: FontWeight.w800,
              color: tokens.onActionPrimary,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            l10n.vf45_journal_summary_line(gainStr, days),
            style: HiikoTokens.numbers.copyWith(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: tokens.inkPrimary,
            ),
          ),
        ),
      ],
    );
  }
}

class _SeasonCard extends StatelessWidget {
  const _SeasonCard({
    required this.year,
    required this.hikes,
    required this.stats,
    required this.unit,
  });

  final int year;
  final List<HikeSummary> hikes;
  final JournalStats? stats;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final totalDistM = hikes.fold<double>(
      0,
      (sum, h) => sum + (h.distanceM.isFinite ? h.distanceM : 0),
    );
    final totalGainM = hikes.fold<double>(
      0,
      (sum, h) => sum + (h.elevationGainM.isFinite ? h.elevationGainM : 0),
    );
    final peaksCount = stats?.peaks.length ?? 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.vf45_journal_season(year),
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: tokens.inkSecondary,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          decoration: BoxDecoration(
            color: tokens.surfaceCard,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: tokens.hairlineBorder),
          ),
          child: Row(
            children: [
              Expanded(
                child: _SeasonStat(
                  value: '${hikes.length}',
                  unitLabel: l10n.vf45_journal_days,
                  caption: l10n.vf45_journal_on_mountain,
                ),
              ),
              Expanded(
                child: _SeasonStat(
                  value: formatDistance(totalDistM, unit: unit),
                  unitLabel: '',
                  caption: l10n.vf45_journal_walked,
                ),
              ),
              Expanded(
                child: _SeasonStat(
                  value: formatElevation(totalGainM, unit: unit),
                  unitLabel: '',
                  caption: l10n.vf45_journal_ascent,
                ),
              ),
              Expanded(
                child: _SeasonStat(
                  value: '$peaksCount',
                  unitLabel: '',
                  caption: l10n.vf45_journal_peaks,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _SeasonStat extends StatelessWidget {
  const _SeasonStat({
    required this.value,
    required this.unitLabel,
    required this.caption,
  });

  final String value;
  final String unitLabel;
  final String caption;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          unitLabel.isEmpty ? value : '$value $unitLabel',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: HiikoTokens.numbers.copyWith(
            fontSize: 16,
            fontWeight: FontWeight.w800,
            color: tokens.inkPrimary,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          caption,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 11,
            color: tokens.inkSecondary,
          ),
        ),
      ],
    );
  }
}

class _DayRow extends StatelessWidget {
  const _DayRow({
    required this.hike,
    required this.unit,
    required this.localeTag,
  });

  final HikeSummary hike;
  final String unit;
  final String localeTag;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final local = hike.date.toLocal();
    const monthsRo = [
      'ian', 'feb', 'mar', 'apr', 'mai', 'iun',
      'iul', 'aug', 'sep', 'oct', 'noi', 'dec',
    ];
    final monthStr = monthsRo[(local.month - 1).clamp(0, 11)];

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 52,
            height: 52,
            decoration: BoxDecoration(
              color: tokens.surfaceElevated,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  '${local.day}',
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
                Text(
                  monthStr,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  hike.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 15,
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '↑ ${formatElevation(hike.elevationGainM, unit: unit)} · ${formatDistance(hike.distanceM, unit: unit)}',
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 13,
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _JournalTracksMap extends StatelessWidget {
  const _JournalTracksMap({required this.hikes});

  final List<HikeSummary> hikes;

  @override
  Widget build(BuildContext context) {
    return TrailCollectionMap(
      initCenter: ml.Geographic(lat: 45.6, lon: 24.8),
      initZoom: 6.0,
    );
  }
}
