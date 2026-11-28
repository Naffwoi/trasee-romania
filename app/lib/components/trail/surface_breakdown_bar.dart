import 'package:flutter/material.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/gpx/conversion.dart';
import 'package:hiiko/util/route/route_surface_waytype_analyzer.dart';

Map<K, int> _largestRemainderPercentages<K>(
  Map<K, double> totals,
  double totalDistanceM,
) {
  if (totals.isEmpty || totalDistanceM <= 0) return const {};
  final exact = <K, double>{
    for (final e in totals.entries) e.key: (e.value / totalDistanceM) * 100.0,
  };
  final floored = <K, int>{
    for (final e in exact.entries) e.key: e.value.floor(),
  };
  var remainder = 100 - floored.values.fold<int>(0, (a, b) => a + b);
  final byRemainder = exact.entries.toList()
    ..sort(
      (a, b) => (b.value - b.value.floor()).compareTo(a.value - a.value.floor()),
    );
  for (var i = 0; i < byRemainder.length && remainder > 0; i++, remainder--) {
    final k = byRemainder[i].key;
    floored[k] = (floored[k] ?? 0) + 1;
  }
  return floored;
}

enum TrailSurfaceKind {
  trail,
  forestRoad,
  rock,
  asphalt,
}

@immutable
class SurfaceSegment {
  const SurfaceSegment({
    required this.kind,
    required this.distanceM,
  });

  final TrailSurfaceKind kind;
  final double distanceM;
}

@immutable
class SurfaceBreakdown {
  const SurfaceBreakdown._(this.segments, this.totalDistanceM);

  static const SurfaceBreakdown empty = SurfaceBreakdown._(
    <SurfaceSegment>[],
    0,
  );

  final List<SurfaceSegment> segments;
  final double totalDistanceM;

  bool get isEmpty => segments.isEmpty || totalDistanceM <= 0;

  double fractionOf(TrailSurfaceKind kind) {
    if (isEmpty) return 0;
    for (final s in segments) {
      if (s.kind == kind) return s.distanceM / totalDistanceM;
    }
    return 0;
  }

  /// Largest-remainder integer percentages summing to 100 across [segments].
  Map<TrailSurfaceKind, int> roundedPercentages() {
    if (isEmpty) return const {};
    return _largestRemainderPercentages(
      <TrailSurfaceKind, double>{
        for (final s in segments) s.kind: s.distanceM,
      },
      totalDistanceM,
    );
  }

  /// Builds a [SurfaceBreakdown] by aggregating [RouteTypedSpan] lengths into
  /// the four visual [TrailSurfaceKind] buckets (`J1-1`).
  factory SurfaceBreakdown.fromTypedSpans(List<RouteTypedSpan> spans) {
    if (spans.isEmpty) return SurfaceBreakdown.empty;
    return SurfaceBreakdown.fromSegments([
      for (final span in spans)
        if (span.lengthM > 0)
          SurfaceSegment(
            kind: _mapTypedSurface(span.surface),
            distanceM: span.lengthM,
          ),
    ]);
  }

  static TrailSurfaceKind _mapTypedSurface(RouteSurfaceKind surface) {
    return switch (surface) {
      RouteSurfaceKind.asphalt ||
      RouteSurfaceKind.paved => TrailSurfaceKind.asphalt,
      RouteSurfaceKind.gravel ||
      RouteSurfaceKind.forestRoad => TrailSurfaceKind.forestRoad,
      RouteSurfaceKind.screeRock => TrailSurfaceKind.rock,
      RouteSurfaceKind.singletrack ||
      RouteSurfaceKind.alpinePath ||
      RouteSurfaceKind.offGrid => TrailSurfaceKind.trail,
    };
  }

  factory SurfaceBreakdown.fromSegments(Iterable<SurfaceSegment> raw) {
    final totals = <TrailSurfaceKind, double>{};
    for (final s in raw) {
      if (!s.distanceM.isFinite || s.distanceM <= 0) continue;
      totals[s.kind] = (totals[s.kind] ?? 0) + s.distanceM;
    }
    if (totals.isEmpty) return SurfaceBreakdown.empty;

    final ordered = <SurfaceSegment>[
      for (final kind in TrailSurfaceKind.values)
        if ((totals[kind] ?? 0) > 0)
          SurfaceSegment(kind: kind, distanceM: totals[kind]!),
    ];
    final sum = ordered.fold<double>(0, (acc, s) => acc + s.distanceM);
    if (sum <= 0) return SurfaceBreakdown.empty;
    return SurfaceBreakdown._(ordered, sum);
  }

  /// Extracts real surface proportions from GPX point/track OSM extensions or
  /// explicit structured `surface:` tags. Returns [SurfaceBreakdown.empty] when
  /// no surface metadata exists (never fabricates breakdown values).
  factory SurfaceBreakdown.fromTrail({Trail? trail, Gpx? gpx}) {
    final segments = <SurfaceSegment>[];

    if (gpx != null) {
      for (final trk in gpx.trks) {
        final trkSurface = _classifyOsmSurface(
          trk.extensions['surface'] ??
              trk.extensions['osm:surface'] ??
              trk.extensions['highway'],
        );
        for (final seg in trk.trksegs) {
          Wpt? prev;
          for (final pt in seg.trkpts) {
            if (pt.lat == null || pt.lon == null) continue;
            if (prev != null) {
              final hop = haversineMeters(prev, pt);
              final ptSurface =
                  _classifyOsmSurface(
                    pt.extensions['surface'] ??
                        pt.extensions['osm:surface'] ??
                        pt.extensions['highway'],
                  ) ??
                  trkSurface;
              if (ptSurface != null && hop.isFinite && hop > 0) {
                segments.add(SurfaceSegment(kind: ptSurface, distanceM: hop));
              }
            }
            prev = pt;
          }
        }
      }
      if (segments.isNotEmpty) {
        return SurfaceBreakdown.fromSegments(segments);
      }
    }

    if (trail != null) {
      final tagCandidates = <String>[
        ...?trail.expand?.tags?.map((t) => t.name),
        ...trail.tags,
      ];
      for (final rawTag in tagCandidates) {
        final normalized = rawTag.trim().toLowerCase();
        if (!normalized.startsWith('surface:')) continue;
        final body = normalized.substring('surface:'.length);
        final parts = body.split('=');
        final kind = _classifyOsmSurface(parts.first);
        if (kind == null) continue;
        final weight = parts.length > 1 ? double.tryParse(parts[1]) : null;
        if (weight != null && weight > 0) {
          segments.add(SurfaceSegment(kind: kind, distanceM: weight));
        }
      }
      if (segments.isNotEmpty) {
        return SurfaceBreakdown.fromSegments(segments);
      }
    }

    return SurfaceBreakdown.empty;
  }

  static TrailSurfaceKind? _classifyOsmSurface(Object? raw) {
    if (raw is! String) return null;
    final value = raw.trim().toLowerCase();
    if (value.isEmpty) return null;
    return switch (value) {
      'asphalt' ||
      'paved' ||
      'concrete' ||
      'paving_stones' ||
      'cobblestone' ||
      'residential' ||
      'primary' ||
      'secondary' ||
      'tertiary' => TrailSurfaceKind.asphalt,
      'rock' ||
      'stone' ||
      'scree' ||
      'pebblestone' ||
      'bare_rock' => TrailSurfaceKind.rock,
      'gravel' ||
      'fine_gravel' ||
      'compacted' ||
      'track' ||
      'forest_road' ||
      'forest' ||
      'unpaved' => TrailSurfaceKind.forestRoad,
      'ground' ||
      'dirt' ||
      'earth' ||
      'grass' ||
      'mud' ||
      'wood' ||
      'path' ||
      'footway' ||
      'trail' => TrailSurfaceKind.trail,
      _ => null,
    };
  }
}

class _BreakdownEntry<T> {
  const _BreakdownEntry({
    required this.value,
    required this.keyPrefix,
    required this.label,
    required this.color,
    required this.fraction,
    required this.percent,
  });

  final T value;
  final String keyPrefix;
  final String label;
  final Color color;
  final double fraction;
  final int percent;
}

class _SegmentedBreakdownView<T> extends StatelessWidget {
  const _SegmentedBreakdownView({
    required this.title,
    required this.entries,
    required this.compact,
    required this.tokens,
    this.highlighted,
    this.onHighlight,
  });

  final String title;
  final List<_BreakdownEntry<T>> entries;
  final bool compact;
  final OutdoorTokens tokens;
  final T? highlighted;
  final ValueChanged<T?>? onHighlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final barHeight = compact ? 8.0 : 10.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!compact) ...[
          Text(
            title,
            style: theme.textTheme.labelMedium?.copyWith(
              color: tokens.inkSecondary,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
        ],
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            height: barHeight,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final totalWidth = constraints.maxWidth.isFinite
                    ? constraints.maxWidth
                    : 0.0;
                return Row(
                  children: [
                    for (final entry in entries)
                      SizedBox(
                        key: ValueKey('${entry.keyPrefix}-${(entry.value as Enum).name}'),
                        width: totalWidth * entry.fraction,
                        height: barHeight,
                        child: ColoredBox(
                          color: highlighted != null && highlighted != entry.value
                              ? entry.color.withValues(alpha: 0.35)
                              : entry.color,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 12,
          runSpacing: 4,
          children: [
            for (final entry in entries)
              _buildLegendItem(theme, entry),
          ],
        ),
      ],
    );
  }

  Widget _buildLegendItem(ThemeData theme, _BreakdownEntry<T> entry) {
    final isSelected = highlighted == entry.value;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: entry.color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 4),
        Text(
          '${entry.label} ${entry.percent}%',
          style: tabularMetricStyle(
            (theme.textTheme.labelSmall ?? const TextStyle()).copyWith(
              color: tokens.inkPrimary,
              fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ],
    );

    if (onHighlight == null) {
      return row;
    }

    return Semantics(
      button: true,
      selected: isSelected,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => onHighlight!(isSelected ? null : entry.value),
        child: isSelected
            ? Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: entry.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(
                    color: entry.color,
                    width: tokens.borderWidth,
                  ),
                ),
                child: row,
              )
            : row,
      ),
    );
  }
}

/// Proportional segmented bar (`8 dp` radius) + tabular legend showing trail
/// surface composition (`I2-4`). Renders [SizedBox.shrink] when surface data is
/// unavailable.
class SurfaceBreakdownBar extends StatelessWidget {
  const SurfaceBreakdownBar({
    super.key,
    this.breakdown,
    this.trail,
    this.gpx,
    this.compact = false,
    this.highlightedSurface,
    this.onHighlightSurface,
  });

  final SurfaceBreakdown? breakdown;
  final Trail? trail;
  final Gpx? gpx;
  final bool compact;
  final TrailSurfaceKind? highlightedSurface;
  final ValueChanged<TrailSurfaceKind?>? onHighlightSurface;

  static Color _colorForKind(TrailSurfaceKind kind, OutdoorTokens tokens) {
    return switch (kind) {
      TrailSurfaceKind.trail => tokens.statusSafe,
      TrailSurfaceKind.forestRoad => tokens.statusWarning,
      TrailSurfaceKind.rock => tokens.statusDanger,
      TrailSurfaceKind.asphalt => tokens.statusInfo,
    };
  }

  static String _labelForKind(TrailSurfaceKind kind, AppLocalizations l10n) {
    return switch (kind) {
      TrailSurfaceKind.trail => l10n.surfaceTrail,
      TrailSurfaceKind.forestRoad => l10n.surfaceForestRoad,
      TrailSurfaceKind.rock => l10n.surfaceRock,
      TrailSurfaceKind.asphalt => l10n.surfaceAsphalt,
    };
  }

  @override
  Widget build(BuildContext context) {
    final resolved =
        breakdown ?? SurfaceBreakdown.fromTrail(trail: trail, gpx: gpx);
    if (resolved.isEmpty) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final percentages = resolved.roundedPercentages();

    return _SegmentedBreakdownView<TrailSurfaceKind>(
      title: l10n.surfaceBreakdownTitle,
      compact: compact,
      tokens: tokens,
      highlighted: highlightedSurface,
      onHighlight: onHighlightSurface,
      entries: [
        for (final segment in resolved.segments)
          _BreakdownEntry<TrailSurfaceKind>(
            value: segment.kind,
            keyPrefix: 'surface-segment',
            label: _labelForKind(segment.kind, l10n),
            color: _colorForKind(segment.kind, tokens),
            fraction: resolved.fractionOf(segment.kind),
            percent: percentages[segment.kind] ?? 0,
          ),
      ],
    );
  }
}

/// Proportional segmented bar + tabular legend showing route waytype
/// distribution (`J1-1`) from [RouteTypedSpan]s. Renders [SizedBox.shrink]
/// when no positive-length spans exist.
class WaytypeBreakdownBar extends StatelessWidget {
  const WaytypeBreakdownBar({
    super.key,
    required this.spans,
    this.compact = false,
    this.highlightedWayType,
    this.onHighlightWayType,
  });

  final List<RouteTypedSpan> spans;
  final bool compact;
  final RouteWayType? highlightedWayType;
  final ValueChanged<RouteWayType?>? onHighlightWayType;

  static Color _colorForWayType(RouteWayType wayType, OutdoorTokens tokens) {
    return switch (wayType) {
      RouteWayType.hikingPath => tokens.statusSafe,
      RouteWayType.mountainPath =>
        Color.lerp(tokens.statusSafe, tokens.statusWarning, 0.5) ??
            tokens.statusWarning,
      RouteWayType.alpinePath => tokens.statusDanger,
      RouteWayType.forestTrack => tokens.statusWarning,
      RouteWayType.road => tokens.statusInfo,
      RouteWayType.cycleway => tokens.actionPrimary,
      RouteWayType.footpath => tokens.inkSecondary,
      RouteWayType.offGrid =>
        tokens.isSunMode ? tokens.inkPrimary : tokens.statusWarning,
    };
  }

  static String _labelForWayType(RouteWayType wayType, AppLocalizations l10n) {
    final isRo = l10n.localeName.toLowerCase().startsWith('ro');
    return switch (wayType) {
      RouteWayType.road => isRo ? 'Șosea' : 'Road',
      RouteWayType.cycleway => isRo ? 'Pistă biciclete' : 'Cycleway',
      RouteWayType.forestTrack => isRo ? 'Drum forestier' : 'Forest track',
      RouteWayType.footpath => isRo ? 'Potecă' : 'Footpath',
      RouteWayType.hikingPath => isRo ? 'Traseu turistic' : 'Hiking path',
      RouteWayType.mountainPath => isRo ? 'Potecă montană' : 'Mountain path',
      RouteWayType.alpinePath => isRo ? 'Creastă alpină' : 'Alpine path',
      RouteWayType.offGrid => 'Off-grid',
    };
  }

  @override
  Widget build(BuildContext context) {
    final totals = <RouteWayType, double>{};
    var totalDistM = 0.0;
    for (final span in spans) {
      final len = span.lengthM;
      if (!len.isFinite || len <= 0) continue;
      totals[span.wayType] = (totals[span.wayType] ?? 0) + len;
      totalDistM += len;
    }
    if (totals.isEmpty || totalDistM <= 0) {
      return const SizedBox.shrink();
    }

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final percentages = _largestRemainderPercentages(totals, totalDistM);

    return _SegmentedBreakdownView<RouteWayType>(
      title: l10n.plannerWaytypeBreakdownTitle,
      compact: compact,
      tokens: tokens,
      highlighted: highlightedWayType,
      onHighlight: onHighlightWayType,
      entries: [
        for (final wayType in RouteWayType.values)
          if ((totals[wayType] ?? 0) > 0)
            _BreakdownEntry<RouteWayType>(
              value: wayType,
              keyPrefix: 'waytype-segment',
              label: _labelForWayType(wayType, l10n),
              color: _colorForWayType(wayType, tokens),
              fraction: totals[wayType]! / totalDistM,
              percent: percentages[wayType] ?? 0,
            ),
      ],
    );
  }
}
