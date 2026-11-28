import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/trail/page/before_you_go_sheet.dart'
    show hasReportedWaterOnTrail;
import 'package:hiiko/components/trail/page/trail_marking_badge.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/trail/trail_marking.dart';

final RegExp _waterFactPattern = RegExp(
  r'izvor|water|spring|cascad|(?:^|[^a-zA-ZăâîșțĂÂÎȘȚ])ap[aă](?:$|[^a-zA-ZăâîșțĂÂÎȘȚ])',
  caseSensitive: false,
);

/// Resolves the primary tourist marking from a trail's tags, or null if none.
TrailMarking? resolveTrailMarking(Trail trail) {
  final candidates = <String>[
    ...?trail.summaryTags,
    ...trail.tags,
    if (trail.expand?.tags != null)
      for (final tag in trail.expand!.tags!) tag.name,
  ].where((t) => t.trim().isNotEmpty).toList(growable: false);
  if (candidates.isEmpty) return null;
  try {
    return trailMarkingFromTags(candidates);
  } on UnimplementedError {
    return null;
  }
}

/// Resolves real water-related fact text from [trail] metadata or waypoints,
/// returning `null` when no backing water data exists.
String? resolveTrailWaterFact(Trail trail, AppLocalizations l10n) {
  final waypoints = trail.expand?.waypointsViaTrail ?? const <Waypoint>[];
  for (final wp in waypoints) {
    final name = (wp.name ?? '').trim();
    if (name.isNotEmpty && _waterFactPattern.hasMatch(name)) {
      return l10n.trail_fact_water_named(name);
    }
  }
  if (hasReportedWaterOnTrail(trail)) {
    return l10n.trail_fact_water_reported;
  }
  return null;
}

/// Three concise fact rows (train access, tourist marking, water) shown directly
/// below `TrailStatsRow` on the trail page. Each row renders only when real
/// backing data exists on the trail.
class TrailFactRows extends ConsumerWidget {
  const TrailFactRows({super.key, required this.trail});

  final Trail trail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final localeStr = Localizations.localeOf(context).toString();
    final unit = _resolveUnit(ref);
    final tokens = OutdoorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    final stationName = trail.railStationName.trim();
    final hasTrain = trail.trainAccessible && stationName.isNotEmpty;
    final trainText = hasTrain
        ? (trail.railStationDistanceM > 0
              ? l10n.trail_fact_train(
                  stationName,
                  formatDistance(
                    trail.railStationDistanceM,
                    unit: unit,
                    locale: localeStr,
                  ),
                )
              : l10n.trail_fact_train_near(stationName))
        : null;

    final marking = resolveTrailMarking(trail);
    final waterText = resolveTrailWaterFact(trail, l10n);

    final rows = <Widget>[
      if (trainText != null)
        _FactRow(
          key: const ValueKey('trail-fact-train'),
          icon: Icon(
            Icons.train_outlined,
            size: 16,
            color: tokens.actionPrimary,
          ),
          text: trainText,
          tokens: tokens,
          isDark: isDark,
        ),
      if (marking != null)
        _FactRow(
          key: const ValueKey('trail-fact-marking'),
          icon: TrailMarkingBadge(marking: marking, size: 18),
          text: l10n.trail_fact_marking(
            markingLabel(l10n, marking).toLowerCase(),
          ),
          tokens: tokens,
          isDark: isDark,
        ),
      if (waterText != null)
        _FactRow(
          key: const ValueKey('trail-fact-water'),
          icon: Icon(
            Icons.water_drop_outlined,
            size: 16,
            color: tokens.actionPrimary,
          ),
          text: waterText,
          tokens: tokens,
          isDark: isDark,
        ),
    ];

    if (rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      key: const ValueKey('trail-fact-rows'),
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < rows.length; i++) ...[
            if (i > 0) const SizedBox(height: 10),
            rows[i],
          ],
        ],
      ),
    );
  }

  String _resolveUnit(WidgetRef ref) {
    try {
      return ref.watch(unitProvider);
    } catch (e) {
      if (!e.toString().contains('UnimplementedError')) rethrow;
      return 'metric';
    }
  }
}

class _FactRow extends StatelessWidget {
  const _FactRow({
    super.key,
    required this.icon,
    required this.text,
    required this.tokens,
    required this.isDark,
  });

  final Widget icon;
  final String text;
  final OutdoorTokens tokens;
  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final circleColor = tokens.isSunMode
        ? tokens.surfaceElevated
        : (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);

    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: circleColor,
            shape: BoxShape.circle,
            border: tokens.isSunMode
                ? Border.all(
                    color: tokens.hairlineBorder,
                    width: tokens.borderWidth,
                  )
                : null,
          ),
          alignment: Alignment.center,
          child: icon,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              color: tokens.inkPrimary,
              height: 1.3,
            ),
          ),
        ),
      ],
    );
  }
}
