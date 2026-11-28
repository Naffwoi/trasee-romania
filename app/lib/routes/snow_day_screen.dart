import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

enum _SnowSegmentKind { ascent, descent, lift }

class _SnowSegment {
  const _SnowSegment({
    required this.time,
    required this.title,
    required this.subtitle,
    required this.kind,
  });

  final String time;
  final String title;
  final String subtitle;
  final _SnowSegmentKind kind;

  _SnowSegment copyWith({_SnowSegmentKind? kind, String? title}) =>
      _SnowSegment(
        time: time,
        title: title ?? this.title,
        subtitle: subtitle,
        kind: kind ?? this.kind,
      );
}

/// Snow day auto-split segments editor screen (I04 Ziua pe zăpadă).
class SnowDayScreen extends StatefulWidget {
  const SnowDayScreen({super.key});

  @override
  State<SnowDayScreen> createState() => _SnowDayScreenState();
}

class _SnowDayScreenState extends State<SnowDayScreen> {
  final List<_SnowSegment> _segments = [
    const _SnowSegment(
      time: '09:10',
      title: 'Urcare pe schiuri',
      subtitle: '1 h 40 · ↑ 620 m',
      kind: _SnowSegmentKind.ascent,
    ),
    const _SnowSegment(
      time: '10:58',
      title: 'Coborâre',
      subtitle: '12 min · 18 km/h medie',
      kind: _SnowSegmentKind.descent,
    ),
    const _SnowSegment(
      time: '11:20',
      title: 'Urcare',
      subtitle: '50 min · ↑ 220 m',
      kind: _SnowSegmentKind.ascent,
    ),
    const _SnowSegment(
      time: '12:16',
      title: 'Coborâre',
      subtitle: '9 min · 22 km/h medie',
      kind: _SnowSegmentKind.descent,
    ),
    const _SnowSegment(
      time: '12:40',
      title: 'Telescaun',
      subtitle: '14 min · ↑ 340 m',
      kind: _SnowSegmentKind.lift,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: SafeArea(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Row(
                children: [
                  Material(
                    color: tokens.surfaceCard,
                    shape: CircleBorder(side: BorderSide(color: tokens.hairlineBorder)),
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: () => context.canPop()
                          ? context.pop()
                          : context.go('/journal'),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: Icon(
                          Icons.chevron_left_rounded,
                          color: tokens.inkPrimary,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      children: [
                        Text(
                          l10n.vf45_snow_day_title,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: tokens.inkPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Joi, 26 noiembrie · Bâlea Lac',
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 12,
                            color: tokens.inkSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 40),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 14,
                ),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: Row(
                  children: [
                    _SnowStat(
                      value: '840 m',
                      label: '↑ ${l10n.vf45_journal_ascent}',
                    ),
                    _SnowStat(
                      value: '2',
                      label: '↓ ${l10n.vf45_snow_day_descents}',
                    ),
                    _SnowStat(
                      value: '46 km/h',
                      label: l10n.vf45_snow_day_max_speed,
                    ),
                    _SnowStat(
                      value: '3 h 12',
                      label: l10n.vf45_snow_day_time,
                    ),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    l10n.vf45_snow_day_segments,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 14,
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  Text(
                    l10n.vf45_snow_day_tap_hint,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Container(
                margin: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: tokens.surfaceCard,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: tokens.hairlineBorder),
                ),
                child: ListView.separated(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _segments.length,
                  separatorBuilder: (_, _) =>
                      Divider(height: 1, color: tokens.hairlineBorder),
                  itemBuilder: (context, index) {
                    final seg = _segments[index];
                    final barColor = switch (seg.kind) {
                      _SnowSegmentKind.ascent => tokens.actionPrimary,
                      _SnowSegmentKind.descent => HiikoTokens.warning,
                      _SnowSegmentKind.lift => tokens.hairlineBorder,
                    };
                    final icon = switch (seg.kind) {
                      _SnowSegmentKind.ascent => Icons.arrow_upward_rounded,
                      _SnowSegmentKind.descent => Icons.arrow_downward_rounded,
                      _SnowSegmentKind.lift => Icons.directions_car_outlined,
                    };

                    return Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 44,
                            child: Text(
                              seg.time,
                              style: HiikoTokens.numbers.copyWith(
                                fontSize: 12,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ),
                          Container(
                            width: 3,
                            height: 36,
                            decoration: BoxDecoration(
                              color: barColor,
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                          const SizedBox(width: 10),
                          CircleAvatar(
                            radius: 16,
                            backgroundColor: barColor.withValues(alpha: 0.14),
                            child: Icon(icon, size: 16, color: barColor),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  seg.title,
                                  style: TextStyle(
                                    fontFamily: HiikoTokens.fontFamily,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: tokens.inkPrimary,
                                  ),
                                ),
                                Text(
                                  seg.subtitle,
                                  style: HiikoTokens.numbers.copyWith(
                                    fontSize: 12,
                                    color: tokens.inkSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            icon: Icon(
                              Icons.more_horiz_rounded,
                              color: tokens.inkSecondary,
                            ),
                            onSelected: (action) {
                              setState(() {
                                if (action == 'ascent') {
                                  _segments[index] = seg.copyWith(
                                    kind: _SnowSegmentKind.ascent,
                                    title: l10n.vf45_snow_day_is_ascent,
                                  );
                                } else if (action == 'descent') {
                                  _segments[index] = seg.copyWith(
                                    kind: _SnowSegmentKind.descent,
                                    title: l10n.vf45_snow_day_is_descent,
                                  );
                                } else if (action == 'delete') {
                                  _segments.removeAt(index);
                                }
                              });
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'split',
                                child: Text(l10n.vf45_snow_day_split_here),
                              ),
                              PopupMenuItem(
                                value: 'ascent',
                                child: Text(l10n.vf45_snow_day_is_ascent),
                              ),
                              PopupMenuItem(
                                value: 'descent',
                                child: Text(l10n.vf45_snow_day_is_descent),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(
                                  l10n.vf45_snow_day_delete_segment,
                                  style: TextStyle(color: HiikoTokens.sos),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
              child: SizedBox(
                width: double.infinity,
                height: 50,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () => context.canPop()
                      ? context.pop()
                      : context.go('/journal'),
                  icon: const Icon(Icons.check_rounded),
                  label: Text(
                    l10n.vf45_snow_day_save,
                    style: const TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 15,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SnowStat extends StatelessWidget {
  const _SnowStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Expanded(
      child: Column(
        children: [
          Text(
            value,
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
      ),
    );
  }
}
