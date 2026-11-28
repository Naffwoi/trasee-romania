import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/geo_math.dart' show projectPointOnSegment;
import 'package:hiiko/util/route/route_intelligence_analyzer.dart';

class _RouteAlertItem {
  const _RouteAlertItem({
    required this.icon,
    required this.color,
    required this.message,
  });

  final IconData icon;
  final Color color;
  final String message;
}

/// Compact, collapsible route safety alert banner shown below the planner
/// AppBar when the planned route has steep slopes (`> 20%`), alpine ridge
/// exposure (`> 1800 m`), off-grid segments, or stretches `>= 6.0 km` without a
/// known drinking water source within `300 m` (`J2-1`).
///
/// Renders [SizedBox.shrink] when no alerts are active.
class RouteAlertsBanner extends StatefulWidget {
  const RouteAlertsBanner({
    super.key,
    required this.report,
    this.offGridSegmentCount = 0,
    this.polylines = const [],
    this.waterPoints = const [],
    this.initiallyExpanded = false,
  });

  /// Route intelligence summary (`steepWarnings`, `hasAlpineExposure`), or
  /// `null` when no segments exist yet.
  final RouteIntelligenceReport? report;

  /// Number of `SegmentState.offGrid` legs in the current route.
  final int offGridSegmentCount;

  /// Ordered segment polylines used to detect long dry stretches without
  /// nearby drinking water sources.
  final List<List<Geographic>> polylines;

  /// Known drinking water sources (springs, taps, huts with water) near the
  /// viewport or route.
  final List<({double lat, double lon})> waterPoints;

  /// Initial expansion state (defaults to collapsed 1-line summary).
  final bool initiallyExpanded;

  /// Minimum continuous distance without water before emitting an alert.
  static const double waterGapThresholdM = 6000.0;

  /// Maximum lateral distance from a route segment for a water source to
  /// count as accessible along that stretch.
  static const double waterProximityRadiusM = 300.0;

  /// Computes the longest continuous distance (in meters) along [polylines]
  /// that lies further than [waterRadiusM] from every point in [waterPoints].
  static double maxDryStretchMeters(
    List<List<Geographic>> polylines,
    List<({double lat, double lon})> waterPoints, {
    double waterRadiusM = waterProximityRadiusM,
  }) {
    var currentDryM = 0.0;
    var maxDryM = 0.0;

    for (final polyline in polylines) {
      for (var i = 1; i < polyline.length; i++) {
        final a = polyline[i - 1];
        final b = polyline[i];
        if (!a.lat.isFinite ||
            !a.lon.isFinite ||
            !b.lat.isFinite ||
            !b.lon.isFinite) {
          continue;
        }
        final edgeLenM = SphericalGreatCircle(a).distanceTo(b);
        if (!edgeLenM.isFinite || edgeLenM <= 0.0) continue;

        if (waterPoints.isEmpty) {
          currentDryM += edgeLenM;
          if (currentDryM > maxDryM) maxDryM = currentDryM;
          continue;
        }

        final covered = _coveredIntervalsOnEdge(
          a,
          b,
          edgeLenM,
          waterPoints,
          waterRadiusM,
        );
        if (covered.isEmpty) {
          currentDryM += edgeLenM;
          if (currentDryM > maxDryM) maxDryM = currentDryM;
          continue;
        }

        var cursor = 0.0;
        for (final (covStart, covEnd) in covered) {
          if (covStart > cursor) {
            currentDryM += covStart - cursor;
            if (currentDryM > maxDryM) maxDryM = currentDryM;
          }
          currentDryM = 0.0;
          if (covEnd > cursor) cursor = covEnd;
        }
        if (cursor < edgeLenM) {
          currentDryM += edgeLenM - cursor;
          if (currentDryM > maxDryM) maxDryM = currentDryM;
        }
      }
    }

    return maxDryM;
  }

  static List<(double, double)> _coveredIntervalsOnEdge(
    Geographic a,
    Geographic b,
    double edgeLenM,
    List<({double lat, double lon})> waterPoints,
    double waterRadiusM,
  ) {
    final rawIntervals = <(double, double)>[];
    for (final wp in waterPoints) {
      if (!wp.lat.isFinite || !wp.lon.isFinite) continue;
      final wpGeo = Geographic(lat: wp.lat, lon: wp.lon);
      final proj = projectPointOnSegment(
        wp.lat,
        wp.lon,
        a.lat,
        a.lon,
        b.lat,
        b.lon,
      );
      final closest = Geographic(lat: proj.lat, lon: proj.lon);
      final dClamped = SphericalGreatCircle(closest).distanceTo(wpGeo);
      if (!dClamped.isFinite || dClamped > waterRadiusM) continue;

      final dPerp = math.min(dClamped, proj.perpendicularMeters);
      final deltaM = math.sqrt(
        math.max(0.0, waterRadiusM * waterRadiusM - dPerp * dPerp),
      );
      final centerM = proj.tUnclamped * edgeLenM;
      final startCov = (centerM - deltaM).clamp(0.0, edgeLenM);
      final endCov = (centerM + deltaM).clamp(0.0, edgeLenM);
      if (endCov >= startCov) {
        rawIntervals.add((startCov, endCov));
      }
    }

    if (rawIntervals.isEmpty) return const [];
    rawIntervals.sort((x, y) => x.$1.compareTo(y.$1));

    final merged = <(double, double)>[rawIntervals.first];
    for (var i = 1; i < rawIntervals.length; i++) {
      final (s, e) = rawIntervals[i];
      final (prevS, prevE) = merged.last;
      if (s <= prevE) {
        merged[merged.length - 1] = (prevS, math.max(prevE, e));
      } else {
        merged.add((s, e));
      }
    }
    return merged;
  }

  @override
  State<RouteAlertsBanner> createState() => _RouteAlertsBannerState();
}

class _RouteAlertsBannerState extends State<RouteAlertsBanner> {
  late bool _expanded = widget.initiallyExpanded;
  double _cachedMaxDryM = 0.0;

  @override
  void initState() {
    super.initState();
    _recomputeMaxDryStretch();
  }

  @override
  void didUpdateWidget(covariant RouteAlertsBanner oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_samePolylines(oldWidget.polylines, widget.polylines) ||
        !_sameWaterPoints(oldWidget.waterPoints, widget.waterPoints)) {
      _recomputeMaxDryStretch();
    }
  }

  void _recomputeMaxDryStretch() {
    _cachedMaxDryM = widget.polylines.isEmpty
        ? 0.0
        : RouteAlertsBanner.maxDryStretchMeters(
            widget.polylines,
            widget.waterPoints,
          );
  }

  static bool _samePolylines(
    List<List<Geographic>> a,
    List<List<Geographic>> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) {
        if (a[i].length != b[i].length) return false;
        for (var j = 0; j < a[i].length; j++) {
          if (a[i][j].lat != b[i][j].lat || a[i][j].lon != b[i][j].lon) {
            return false;
          }
        }
      }
    }
    return true;
  }

  static bool _sameWaterPoints(
    List<({double lat, double lon})> a,
    List<({double lat, double lon})> b,
  ) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].lat != b[i].lat || a[i].lon != b[i].lon) return false;
    }
    return true;
  }

  List<_RouteAlertItem> _collectAlerts(
    AppLocalizations l10n,
    OutdoorTokens tokens,
  ) {
    final alerts = <_RouteAlertItem>[];
    final report = widget.report;

    if (report != null) {
      for (final w in report.steepWarnings) {
        alerts.add(
          _RouteAlertItem(
            icon: Icons.warning_amber_rounded,
            color: tokens.statusWarning,
            message: l10n.routeIntelligenceGradeWarning(
              w.avgGradePct.round(),
              formatDecimal(w.lengthM / 1000.0, maxDecimals: 1, fixedDecimals: true, locale: l10n.localeName),
            ),
          ),
        );
      }

      if (report.hasAlpineExposure) {
        alerts.add(
          _RouteAlertItem(
            icon: Icons.landscape_outlined,
            color: tokens.statusWarning,
            message: l10n.routeIntelligenceExposureNote,
          ),
        );
      }
    }

    if (widget.offGridSegmentCount > 0) {
      final count = widget.offGridSegmentCount;
      final isRo = l10n.localeName.toLowerCase().startsWith('ro');
      final offGridText = isRo
          ? (count == 1 ? '1 segment off-grid' : '$count segmente off-grid')
          : (count == 1 ? '1 off-grid segment' : '$count off-grid segments');
      alerts.add(
        _RouteAlertItem(
          icon: Icons.alt_route_rounded,
          color: tokens.isSunMode
              ? tokens.inkPrimary
              : tokens.statusWarning,
          message: offGridText,
        ),
      );
    }

    if (widget.polylines.isNotEmpty &&
        _cachedMaxDryM >= RouteAlertsBanner.waterGapThresholdM) {
      alerts.add(
        _RouteAlertItem(
          icon: Icons.water_drop_outlined,
          color: tokens.statusInfo,
          message: l10n.plannerAlertNoWater(
            formatDecimal(_cachedMaxDryM / 1000.0, maxDecimals: 1, fixedDecimals: true, locale: l10n.localeName),
          ),
        ),
      );
    }

    return alerts;
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final theme = Theme.of(context);
    final alerts = _collectAlerts(l10n, tokens);

    if (alerts.isEmpty) {
      return const SizedBox.shrink();
    }

    final title = l10n.plannerAlertBannerTitle(alerts.length);
    final borderColor = tokens.isSunMode
        ? tokens.inkPrimary
        : tokens.statusWarning.withValues(alpha: 0.55);

    return Semantics(
      button: true,
      expanded: _expanded,
      label: title,
      child: Material(
        key: const ValueKey('route-alerts-banner'),
        color: tokens.surfaceElevated.withValues(alpha: 0.96),
        elevation: 3,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => _expanded = !_expanded),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: borderColor,
                width: tokens.borderWidth,
              ),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.warning_amber_rounded,
                      size: 16,
                      color: tokens.statusWarning,
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      _expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 18,
                      color: tokens.inkSecondary,
                    ),
                  ],
                ),
                if (_expanded) ...[
                  const SizedBox(height: 6),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 160),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          for (var i = 0; i < alerts.length; i++) ...[
                            if (i > 0) const SizedBox(height: 4),
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Icon(
                                  alerts[i].icon,
                                  size: 14,
                                  color: alerts[i].color,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    alerts[i].message,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: tokens.inkPrimary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
