import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

enum _ToursPeriod { week, month, year }

class MyToursScreen extends ConsumerStatefulWidget {
  const MyToursScreen({super.key});

  @override
  ConsumerState<MyToursScreen> createState() => _MyToursScreenState();
}

class _MyToursScreenState extends ConsumerState<MyToursScreen> {
  _ToursPeriod _period = _ToursPeriod.year;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final canvas = isDark ? HiikoTokens.darkBackground : HiikoTokens.sage;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final primary = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final barMuted = isDark
        ? HiikoTokens.darkSurfaceElevated
        : HiikoTokens.mint;

    return Scaffold(
      backgroundColor: canvas,
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
          children: [
            Row(
              children: [
                Material(
                  color: surface,
                  shape: const CircleBorder(),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.of(context).pop(),
                    child: SizedBox(
                      width: 40,
                      height: 40,
                      child: Icon(
                        Icons.arrow_back_ios_new_rounded,
                        size: 18,
                        color: ink,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Text(
                    l10n.my_tours_title,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      fontWeight: FontWeight.w800,
                      color: ink,
                    ),
                  ),
                ),
                const SizedBox(width: 40),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(24),
              ),
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  _PeriodPill(
                    label: l10n.my_tours_period_week,
                    selected: _period == _ToursPeriod.week,
                    primary: primary,
                    ink: ink,
                    onTap: () => setState(() => _period = _ToursPeriod.week),
                  ),
                  _PeriodPill(
                    label: l10n.my_tours_period_month,
                    selected: _period == _ToursPeriod.month,
                    primary: primary,
                    ink: ink,
                    onTap: () => setState(() => _period = _ToursPeriod.month),
                  ),
                  _PeriodPill(
                    label: l10n.my_tours_period_year,
                    selected: _period == _ToursPeriod.year,
                    primary: primary,
                    ink: ink,
                    onTap: () => setState(() => _period = _ToursPeriod.year),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                Expanded(
                  child: _BigStat(
                    value: '0 km',
                    label: l10n.my_tours_stat_distance,
                    ink: ink,
                    muted: muted,
                  ),
                ),
                Expanded(
                  child: _BigStat(
                    value: '↑ 0 m',
                    label: l10n.my_tours_stat_ascent,
                    ink: ink,
                    muted: muted,
                  ),
                ),
                Expanded(
                  child: _BigStat(
                    value: '0 h',
                    label: l10n.my_tours_stat_time,
                    ink: ink,
                    muted: muted,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n.my_tours_km_per_month,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      Text(
                        l10n.my_tours_count_in_year(0, DateTime.now().year),
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          color: muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 92,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: const [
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
                      ]
                          .map(
                            (m) => Expanded(
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.end,
                                children: [
                                  Container(
                                    height: 6,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: barMuted,
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    m,
                                    style: TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontSize: 11,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        l10n.my_tours_peaks_title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w700,
                          color: ink,
                        ),
                      ),
                      GestureDetector(
                        onTap: () => context.push('/journal'),
                        child: Text(
                          l10n.my_tours_see_list,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            fontWeight: FontWeight.w700,
                            color: primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    l10n.my_tours_peaks_empty,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontFamily: HiikoTokens.fontFamily,
                      color: muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Container(
              decoration: BoxDecoration(
                color: surface,
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.all(16),
              child: Text(
                l10n.my_tours_empty,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontFamily: HiikoTokens.fontFamily,
                  color: muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PeriodPill extends StatelessWidget {
  const _PeriodPill({
    required this.label,
    required this.selected,
    required this.primary,
    required this.ink,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color primary;
  final Color ink;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? primary : Colors.transparent,
            borderRadius: BorderRadius.circular(20),
          ),
          alignment: Alignment.center,
          child: Text(
            label,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: selected ? HiikoTokens.surface : ink,
            ),
          ),
        ),
      ),
    );
  }
}

class _BigStat extends StatelessWidget {
  const _BigStat({
    required this.value,
    required this.label,
    required this.ink,
    required this.muted,
  });

  final String value;
  final String label;
  final Color ink;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: ink,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          label,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 12,
            color: muted,
          ),
        ),
      ],
    );
  }
}
