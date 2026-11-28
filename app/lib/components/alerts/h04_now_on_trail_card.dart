import 'package:flutter/material.dart';

import '../../i18n/app_localizations.dart';
import '../../theme/hiiko_tokens.dart';

/// H04 — Acum pe traseu summary + hourly crowd card.
class H04NowOnTrailCard extends StatelessWidget {
  const H04NowOnTrailCard({
    super.key,
    required this.hikersCount,
    required this.hourlyCounts,
    required this.currentHourIndex,
    this.onReportTap,
  });

  final int hikersCount;
  final List<double> hourlyCounts;
  final int currentHourIndex;
  final VoidCallback? onReportTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textMuted;
    final forest = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final mint = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final safe = isDark ? HiikoTokens.darkSafe : HiikoTokens.safe;
    final barIdle = isDark ? HiikoTokens.darkBorder : HiikoTokens.borderStrong;

    final maxVal = hourlyCounts.isEmpty
        ? 1.0
        : hourlyCounts.reduce((a, b) => a > b ? a : b).clamp(1.0, 9999.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            children: [
              Text(
                '$hikersCount',
                style: HiikoTokens.numbers.copyWith(
                  fontSize: 56,
                  fontWeight: FontWeight.w800,
                  color: forest,
                  height: 1.0,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  l10n.alert_hikers_half_hour,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    height: 1.25,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: mint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: safe,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      l10n.alert_now_pill,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: forest,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.alert_when_busy,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: ink,
                    ),
                  ),
                  Text(
                    l10n.alert_today,
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              SizedBox(
                height: 64,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: List.generate(hourlyCounts.length, (i) {
                    final ratio = (hourlyCounts[i] / maxVal).clamp(0.12, 1.0);
                    final isCurrent = i == currentHourIndex;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        child: Container(
                          height: 64 * ratio,
                          decoration: BoxDecoration(
                            color: isCurrent ? forest : barIdle,
                            borderRadius: BorderRadius.circular(4),
                          ),
                        ),
                      ),
                    );
                  }),
                ),
              ),
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('7', style: TextStyle(fontSize: 12, color: muted)),
                  Text('13', style: TextStyle(fontSize: 12, color: muted)),
                  Text('19', style: TextStyle(fontSize: 12, color: muted)),
                ],
              ),
            ],
          ),
        ),
        if (onReportTap != null) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            height: 48,
            child: FilledButton.icon(
              onPressed: onReportTap,
              icon: const Icon(Icons.add, size: 18),
              label: Text(
                l10n.alert_report_something,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              style: FilledButton.styleFrom(
                backgroundColor: forest,
                foregroundColor:
                    isDark ? HiikoTokens.darkOnPrimary : HiikoTokens.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}
