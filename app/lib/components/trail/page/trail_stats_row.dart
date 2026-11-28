import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gpx/gpx.dart' show Gpx, Wpt;
import 'package:skeletonizer/skeletonizer.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart'
    show fitnessPaceProvider;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart' show CategoryValhallaProfile;
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show kMockTrailId;
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/gpx/conversion.dart'
    show computeTrailMetrics, hasUsablePosition, parseGpxElevation;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel, SacHikingGrade;
import 'package:hiiko/util/route/route_surface_waytype_analyzer.dart';
import 'package:hiiko/util/trail/trail_shape.dart';

typedef TrailDualDifficultyResult = ({
  DualRouteDifficulty difficulty,
  bool isCycling,
  String techCode,
});

class TrailStatsRow extends ConsumerWidget {
  const TrailStatsRow({
    super.key,
    required this.trail,
    this.gpx,
    this.isLoopOverride,
    this.showDualDifficultyPill = true,
    this.showPaceSwitcher = true,
    this.showLoopChip = true,
  });

  final Trail trail;
  final Gpx? gpx;
  final bool? isLoopOverride;
  final bool showDualDifficultyPill;
  final bool showPaceSwitcher;
  final bool showLoopChip;

  static String formatEstimatedDuration(double? seconds) =>
      formatDurationSeconds(seconds);

  static String localizedPaceLabel(
    AppLocalizations l10n,
    FitnessPaceLevel level,
  ) {
    return switch (level) {
      FitnessPaceLevel.relaxed => l10n.plannerFitnessRelaxed,
      FitnessPaceLevel.steady => l10n.plannerFitnessSteady,
      FitnessPaceLevel.moderate => l10n.plannerFitnessModerate,
      FitnessPaceLevel.fast => l10n.plannerFitnessFast,
      FitnessPaceLevel.veryFast => l10n.plannerFitnessVeryFast,
    };
  }

  static bool _isCyclingTrail(Trail trail, Gpx? gpx) {
    if (trail.expand?.category?.valhallaProfile?.costing == 'bicycle') {
      return true;
    }
    final hints = <String>[
      trail.category ?? '',
      trail.expand?.category?.name ?? '',
      trail.expand?.category?.icon ?? '',
      ...?trail.summaryTags,
      ...trail.tags,
    ];
    for (final raw in hints) {
      final lower = raw.trim().toLowerCase();
      if (lower.isEmpty) continue;
      if (lower.contains('bicycl') ||
          lower.contains('biking') ||
          lower.contains('cycling') ||
          lower.contains('biciclet') ||
          lower.contains('ciclism') ||
          lower.contains('mtb') ||
          lower.contains('gravel') ||
          lower.contains('bike')) {
        return true;
      }
    }
    if (gpx != null) {
      for (final trk in gpx.trks) {
        if (trk.extensions.containsKey('mtb_scale')) return true;
        for (final seg in trk.trksegs) {
          for (final pt in seg.trkpts) {
            if (pt.extensions.containsKey('mtb_scale')) return true;
          }
        }
      }
    }
    return false;
  }

  static SacHikingGrade? _parseSacFromTags(Trail trail) {
    final tags = <String>[...?trail.summaryTags, ...trail.tags];
    for (final raw in tags) {
      final lower = raw.trim().toLowerCase();
      for (final grade in SacHikingGrade.values.reversed) {
        if (lower == grade.name ||
            lower == 'sac:${grade.name}' ||
            lower == 'sac_scale:${grade.name}') {
          return grade;
        }
      }
    }
    return null;
  }

  static MtbSingletrackGrade? _parseMtbFromTags(Trail trail) {
    final tags = <String>[...?trail.summaryTags, ...trail.tags];
    for (final raw in tags) {
      final lower = raw.trim().toLowerCase();
      for (final grade in MtbSingletrackGrade.values.reversed) {
        if (lower == grade.name ||
            lower == 'mtb:${grade.name}' ||
            lower == 'mtb_scale:${grade.name}') {
          return grade;
        }
      }
    }
    return null;
  }

  static final Expando<({Gpx? gpx, TrailDualDifficultyResult? result})>
  _dualDifficultyMemo =
      Expando<({Gpx? gpx, TrailDualDifficultyResult? result})>();

  static TrailDualDifficultyResult? computeDualDifficulty(
    Trail trail, {
    Gpx? gpx,
  }) {
    final cached = _dualDifficultyMemo[trail];
    if (cached != null && identical(cached.gpx, gpx)) {
      return cached.result;
    }
    final computed = _computeDualDifficultyUncached(trail, gpx: gpx);
    _dualDifficultyMemo[trail] = (gpx: gpx, result: computed);
    return computed;
  }

  static TrailDualDifficultyResult? _computeDualDifficultyUncached(
    Trail trail, {
    Gpx? gpx,
  }) {
    if (trail.id == kMockTrailId) return null;
    final effectiveGpx = gpx ?? trail.expand?.gpx;
    final isCycling = _isCyclingTrail(trail, effectiveGpx);

    final gpxPoints = <({double lat, double lon, double? ele})>[];
    if (effectiveGpx != null) {
      for (final trk in effectiveGpx.trks) {
        for (final seg in trk.trksegs) {
          for (final pt in seg.trkpts) {
            if (hasUsablePosition(pt)) {
              gpxPoints.add((
                lat: pt.lat!,
                lon: pt.lon!,
                ele: parseGpxElevation(pt.ele),
              ));
            }
          }
        }
      }
      if (gpxPoints.isEmpty) {
        for (final rte in effectiveGpx.rtes) {
          for (final pt in rte.rtepts) {
            if (hasUsablePosition(pt)) {
              gpxPoints.add((
                lat: pt.lat!,
                lon: pt.lon!,
                ele: parseGpxElevation(pt.ele),
              ));
            }
          }
        }
      }
    }

    var spans = gpxPoints.length >= 2
        ? RouteSurfaceWaytypeAnalyzer.inferFromGeometry(
            gpxPoints,
            isCycling: isCycling,
          )
        : const <RouteTypedSpan>[];

    var distanceM = trail.distance;
    if (distanceM <= 0 && spans.isNotEmpty) {
      distanceM = spans.fold<double>(0.0, (acc, s) => acc + s.lengthM);
    }

    var elevationGainM = trail.elevationGain;
    if (elevationGainM <= 0 && effectiveGpx != null && gpxPoints.length >= 2) {
      try {
        elevationGainM = computeTrailMetrics(effectiveGpx).elevationGain;
      } on UnimplementedError {
        // Ignore stubbed GPX metrics when computing fallback.
      }
    }

    if (spans.isEmpty && distanceM > 0) {
      final tagSac = _parseSacFromTags(trail);
      final tagMtb = _parseMtbFromTags(trail);
      final fallbackSac =
          tagSac ??
          switch (trail.difficulty) {
            TrailDifficulty.easy => SacHikingGrade.t1,
            TrailDifficulty.moderate => SacHikingGrade.t2,
            TrailDifficulty.difficult => SacHikingGrade.t3,
            null => null,
          };
      final fallbackMtb =
          tagMtb ??
          switch (trail.difficulty) {
            TrailDifficulty.easy => MtbSingletrackGrade.s1,
            TrailDifficulty.moderate => MtbSingletrackGrade.s2,
            TrailDifficulty.difficult => MtbSingletrackGrade.s3,
            null => null,
          };
      if ((isCycling && fallbackMtb != null) ||
          (!isCycling && fallbackSac != null)) {
        spans = [
          RouteTypedSpan(
            startDistanceM: 0.0,
            endDistanceM: distanceM,
            surface: isCycling
                ? RouteSurfaceKind.singletrack
                : RouteSurfaceKind.singletrack,
            wayType: isCycling
                ? RouteWayType.cycleway
                : RouteWayType.hikingPath,
            sacGrade: isCycling ? null : fallbackSac,
            mtbGrade: isCycling ? fallbackMtb : null,
          ),
        ];
      }
    }

    if (distanceM <= 0 && spans.isEmpty) return null;

    final difficulty = RouteSurfaceWaytypeAnalyzer.classifyDualDifficulty(
      distanceM: distanceM,
      elevationGainM: elevationGainM,
      spans: spans,
      isCycling: isCycling,
    );
    final techCode = isCycling
        ? difficulty.maxMtbGrade?.code
        : difficulty.maxSacGrade?.code;
    if (techCode == null) return null;

    return (difficulty: difficulty, isCycling: isCycling, techCode: techCode);
  }

  static Future<void> showPacePickerSheet(
    BuildContext context,
    WidgetRef ref, {
    double? baseDurationSeconds,
  }) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final currentPace = ref.read(fitnessPaceProvider);

    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        final theme = Theme.of(sheetContext);
        return SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.plannerFitnessLabel,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final level in FitnessPaceLevel.values) ...[
                  ListTile(
                    key: ValueKey('trail-pace-option-${level.name}'),
                    dense: true,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    selected: level == currentPace,
                    selectedTileColor: tokens.actionPrimary.withValues(
                      alpha: 0.1,
                    ),
                    title: Text(
                      localizedPaceLabel(l10n, level),
                      style: theme.textTheme.bodyLarge?.copyWith(
                        fontWeight: level == currentPace
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: tokens.inkPrimary,
                      ),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (baseDurationSeconds != null &&
                            baseDurationSeconds > 0)
                          Text(
                            formatEstimatedDuration(
                              baseDurationSeconds * level.durationMultiplier,
                            ),
                            style: tabularMetricStyle(
                              theme.textTheme.labelMedium!.copyWith(
                                color: tokens.inkSecondary,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        if (level == currentPace) ...[
                          const SizedBox(width: 8),
                          Icon(
                            Icons.check_circle_rounded,
                            size: 20,
                            color: tokens.actionPrimary,
                          ),
                        ],
                      ],
                    ),
                    onTap: () {
                      ref.read(fitnessPaceProvider.notifier).setPaceLevel(level);
                      Navigator.of(sheetContext).pop();
                    },
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  l10n.duration_explainer,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: tokens.inkSecondary,
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  static bool _resolveIsLoop(Gpx? gpx, bool? override) {
    if (override != null) return override;
    if (gpx == null) return false;
    try {
      return isLoop(gpx);
    } on UnimplementedError {
      final pts = <Wpt>[
        for (final t in gpx.trks)
          for (final s in t.trksegs) ...s.trkpts,
        for (final r in gpx.rtes) ...r.rtepts,
      ].where((p) => p.lat != null && p.lon != null).toList(growable: false);
      if (pts.length < 2) return false;
      final a = pts.first;
      final b = pts.last;
      return haversineMeters(a.lat!, a.lon!, b.lat!, b.lon!) <= 200.0;
    }
  }

  String _resolveUnit(WidgetRef ref) {
    try {
      return ref.watch(unitProvider);
    } catch (e) {
      if (!e.toString().contains('UnimplementedError')) rethrow;
      return 'metric';
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final localeStr = Localizations.localeOf(context).toString();
    final unit = _resolveUnit(ref);
    final paceLevel = ref.watch(fitnessPaceProvider);
    final baseDuration = trailDisplayDuration(trail);
    final displayDuration = (baseDuration != null && baseDuration > 0)
        ? baseDuration * paceLevel.durationMultiplier
        : baseDuration;
    final effectiveGpx = gpx ?? trail.expand?.gpx;
    final loop = trail.isLoop || _resolveIsLoop(effectiveGpx, isLoopOverride);
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isSkeleton =
        (Skeletonizer.maybeOf(context)?.enabled ?? false) ||
        trail.id == kMockTrailId;

    final dualResult = (showDualDifficultyPill && !isSkeleton)
        ? computeDualDifficulty(trail, gpx: effectiveGpx)
        : null;
    final hasPaceTarget =
        (displayDuration != null && displayDuration > 0) ||
        effectiveGpx != null;
    final showLoopBadge = showLoopChip && loop;
    final showActionsRow =
        !isSkeleton && (dualResult != null || showLoopBadge);

    final columns = <({String label, String value, bool isTime})>[
      (
        label: l10n.trail_stat_distance_label,
        value: formatDistance(trail.distance, unit: unit, locale: localeStr),
        isTime: false,
      ),
      (
        label: l10n.trail_stat_climb_label,
        value: formatElevation(trail.elevationGain, unit: unit),
        isTime: false,
      ),
      (
        label: l10n.trail_stat_time_label,
        value: formatEstimatedDuration(displayDuration),
        isTime: true,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Skeleton.unite(
          borderRadius: BorderRadius.circular(14),
          child: Container(
            decoration: BoxDecoration(
              color: tokens.surfaceCard,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: tokens.hairlineBorder,
                width: tokens.borderWidth,
              ),
            ),
            child: IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < columns.length; i++) ...[
                    if (i > 0)
                      VerticalDivider(
                        width: tokens.borderWidth,
                        thickness: tokens.borderWidth,
                        color: tokens.hairlineBorder,
                        indent: 10,
                        endIndent: 10,
                      ),
                    Expanded(
                      child: InkWell(
                        key: columns[i].isTime
                            ? const ValueKey('trail-stats-time-cell')
                            : null,
                        borderRadius: BorderRadius.horizontal(
                          left: i == 0
                              ? const Radius.circular(14)
                              : Radius.zero,
                          right: i == columns.length - 1
                              ? const Radius.circular(14)
                              : Radius.zero,
                        ),
                        onTap: (columns[i].isTime &&
                                showPaceSwitcher &&
                                hasPaceTarget &&
                                !isSkeleton)
                            ? () => showPacePickerSheet(
                                context,
                                ref,
                                baseDurationSeconds: baseDuration,
                              )
                            : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 12,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                columns[i].label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.left,
                                style: (theme.textTheme.labelSmall ??
                                        const TextStyle())
                                    .copyWith(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontSize: 12,
                                      color: tokens.inkSecondary,
                                      fontWeight: FontWeight.w500,
                                    ),
                              ),
                              const SizedBox(height: 3),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  columns[i].value,
                                  maxLines: 1,
                                  textAlign: TextAlign.left,
                                  style: tabularMetricStyle(
                                    (theme.textTheme.titleMedium ??
                                            const TextStyle())
                                        .copyWith(
                                          fontFamily: HiikoTokens.fontFamily,
                                          color: tokens.inkPrimary,
                                          fontWeight: FontWeight.w700,
                                          fontSize: 18,
                                        ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (showActionsRow) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (dualResult != null)
                TrailDualDifficultyPill(
                  key: const ValueKey('trail-dual-difficulty-pill'),
                  result: dualResult,
                ),
              if (showLoopBadge)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: tokens.surfaceElevated,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.loop_rounded,
                        size: 14,
                        color: tokens.actionPrimary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        l10n.trail_type_loop,
                        style: (theme.textTheme.labelSmall ?? const TextStyle())
                            .copyWith(
                              fontFamily: HiikoTokens.fontFamily,
                              color: tokens.inkPrimary,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// Compact pill showing complementary effort (`F1`..`F3`) and technical grade
/// (`SAC T1`..`T6` or `MTB S0`..`S5`) computed from GPX/metadata (`J4-4`).
class TrailDualDifficultyPill extends StatelessWidget {
  const TrailDualDifficultyPill({super.key, required this.result});

  final TrailDualDifficultyResult result;

  Color _accent(OutdoorTokens tokens) {
    return switch (result.difficulty.fitnessLevel) {
      FitnessEffortLevel.f1 => tokens.statusSafe,
      FitnessEffortLevel.f2 => tokens.statusWarning,
      FitnessEffortLevel.f3 => tokens.statusDanger,
    };
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final accent = _accent(tokens);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tokens.isSunMode
            ? tokens.surfaceElevated
            : accent.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: tokens.isSunMode
              ? tokens.hairlineBorder
              : accent.withValues(alpha: 0.4),
          width: tokens.borderWidth,
        ),
      ),
      child: Text(
        l10n.plannerDifficultyDualBadge(
          result.difficulty.fitnessLevel.code,
          result.techCode,
        ),
        style: tabularMetricStyle(
          theme.textTheme.labelSmall!.copyWith(
            color: tokens.isSunMode ? tokens.inkPrimary : accent,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}
