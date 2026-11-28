import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Aggregated statistics for hikes recorded on the current local calendar day
/// (Wave RD8-4 S6 "Statistici azi").
@immutable
class TodayHikeStats {
  const TodayHikeStats({
    required this.hikeCount,
    required this.distanceM,
    required this.gainM,
    required this.durationS,
  });

  final int hikeCount;
  final double distanceM;
  final double gainM;
  final double durationS;

  bool get isEmpty => hikeCount == 0;
}

/// Pure aggregator computing today's local-date hike count, distance,
/// elevation gain, and duration from [hikes] relative to [now].
TodayHikeStats computeTodayHikeStats(List<HikeSummary> hikes, DateTime now) {
  final localNow = now.toLocal();
  var count = 0;
  var distanceM = 0.0;
  var gainM = 0.0;
  var durationS = 0.0;

  for (final hike in hikes) {
    final localDate = hike.date.toLocal();
    if (localDate.year != localNow.year ||
        localDate.month != localNow.month ||
        localDate.day != localNow.day) {
      continue;
    }
    count += 1;
    if (hike.distanceM.isFinite && hike.distanceM > 0) {
      distanceM += hike.distanceM;
    }
    if (hike.elevationGainM.isFinite && hike.elevationGainM > 0) {
      gainM += hike.elevationGainM;
    }
    final dur = hike.durationS;
    if (dur != null && dur.isFinite && dur > 0) {
      durationS += dur;
    }
  }

  return TodayHikeStats(
    hikeCount: count,
    distanceM: distanceM,
    gainM: gainM,
    durationS: durationS,
  );
}

/// Today's hiking summary card ("Statistici azi", Wave RD8-4 S6).
class JournalTodayStatsCard extends StatelessWidget {
  const JournalTodayStatsCard({
    super.key,
    required this.hikes,
    required this.now,
    this.unit = 'metric',
  });

  final List<HikeSummary> hikes;
  final DateTime now;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final today = computeTodayHikeStats(hikes, now);

    return Container(
      key: const ValueKey('journal-today-stats-card'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: tokens.hairlineBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            l10n.journal_today_title,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: tokens.inkPrimary,
            ),
          ),
          const SizedBox(height: 12),
          if (today.isEmpty)
            Text(
              l10n.journal_today_empty,
              key: const ValueKey('journal-today-empty'),
              style: TextStyle(
                fontFamily: HiikoTokens.fontFamily,
                fontSize: 13,
                color: tokens.inkSecondary,
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _TodayMetric(
                    label: l10n.vf45_journal_walked,
                    value: formatDistance(today.distanceM, unit: unit),
                  ),
                ),
                Expanded(
                  child: _TodayMetric(
                    label: l10n.vf45_journal_ascent,
                    value: formatElevation(today.gainM, unit: unit),
                  ),
                ),
                Expanded(
                  child: _TodayMetric(
                    label: l10n.vf45_snow_day_time,
                    value: today.durationS > 0
                        ? formatDuration(
                            Duration(seconds: today.durationS.round()),
                          )
                        : '—',
                  ),
                ),
                Expanded(
                  child: _TodayMetric(
                    label: l10n.vf45_journal_days,
                    value: '${today.hikeCount}',
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _TodayMetric extends StatelessWidget {
  const _TodayMetric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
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
          label,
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
