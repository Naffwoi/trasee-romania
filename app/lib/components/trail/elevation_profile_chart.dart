import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hiiko/components/trail/elevation_profile_math.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Pure `fl_chart` line-chart renderer for `ElevationProfile`, isolated so
/// live GPS marker and off-trail preview updates rebuild only the chart.
class ElevationProfileChart extends StatelessWidget {
  const ElevationProfileChart({
    super.key,
    required this.points,
    required this.rawPoints,
    required this.waypoints,
    required this.unit,
    required this.yMin,
    required this.yMax,
    required this.maxDist,
    required this.xInterval,
    required this.yInterval,
    required this.leftAxisWidth,
    required this.showSlopeGradient,
    required this.splitLiveProgress,
    this.livePositionMeters,
    this.offTrailPreviewSpots,
    this.scrubSample,
    this.externalHighlightedDistanceM,
    this.compactTrailPage = false,
    this.minElev,
    this.maxElev,
    this.minOnRight = false,
    this.maxOnLeft = false,
  });

  final List<TrackPoint> points;
  final List<TrackPoint> rawPoints;
  final List<Waypoint> waypoints;
  final String unit;
  final double yMin;
  final double yMax;
  final double maxDist;
  final double xInterval;
  final double yInterval;
  final double leftAxisWidth;
  final bool showSlopeGradient;
  final bool splitLiveProgress;
  final ValueListenable<double?>? livePositionMeters;
  final ValueListenable<List<FlSpot>?>? offTrailPreviewSpots;
  final ElevationScrubSample? scrubSample;
  final double? externalHighlightedDistanceM;
  final bool compactTrailPage;
  final double? minElev;
  final double? maxElev;
  final bool minOnRight;
  final bool maxOnLeft;

  @override
  Widget build(BuildContext context) {
    final spots = points.map((p) => FlSpot(p.distanceM, p.elevationM)).toList();

    final curveColor = _flatCurveColor(context);
    final barData = LineChartBarData(
      spots: spots,
      isCurved: true,
      curveSmoothness: 0.35,
      barWidth: compactTrailPage ? 2.0 : 2.5,
      isStrokeCapRound: true,
      dotData: const FlDotData(show: false),
      color: showSlopeGradient ? null : curveColor,
      gradient: showSlopeGradient ? _buildLineGradient() : null,
      belowBarData: BarAreaData(
        show: true,
        gradient: showSlopeGradient
            ? _buildFillGradient()
            : _buildFlatFillGradient(context),
      ),
    );

    Widget withOffTrail(double? liveMeters) {
      final preview = offTrailPreviewSpots;
      if (preview == null) {
        return _lineChart(context, liveMeters, null, barData: barData);
      }
      return ValueListenableBuilder<List<FlSpot>?>(
        valueListenable: preview,
        builder: (context, offTrailSpots, _) =>
            _lineChart(context, liveMeters, offTrailSpots, barData: barData),
      );
    }

    final live = livePositionMeters;
    if (live == null) {
      return withOffTrail(null);
    }
    return ValueListenableBuilder<double?>(
      valueListenable: live,
      builder: (context, liveMeters, _) => withOffTrail(liveMeters),
    );
  }

  Widget _lineChart(
    BuildContext context,
    double? liveMeters,
    List<FlSpot>? offTrailSpots, {
    required LineChartBarData barData,
  }) {
    final lineBarsData = <LineChartBarData>[];

    if (splitLiveProgress && liveMeters != null && maxDist > 0) {
      final splitX = liveMeters.clamp(0.0, maxDist);
      final splitY = elevationAtDistance(points, splitX);

      final walkedSpots = <FlSpot>[
        for (final p in points)
          if (p.distanceM < splitX) FlSpot(p.distanceM, p.elevationM),
      ];
      if (walkedSpots.isNotEmpty && walkedSpots.last.x < splitX) {
        walkedSpots.add(FlSpot(splitX, splitY));
      } else if (walkedSpots.isEmpty && splitX > 0) {
        walkedSpots.add(FlSpot(0.0, points.first.elevationM));
        walkedSpots.add(FlSpot(splitX, splitY));
      }

      final upcomingPoints = <TrackPoint>[];
      final trailing = points.where((p) => p.distanceM > splitX).toList();
      if (trailing.isNotEmpty) {
        if (trailing.first.distanceM > splitX) {
          upcomingPoints.add(
            TrackPoint(
              distanceM: splitX,
              elevationM: splitY,
              lonlat: trailing.first.lonlat,
              gradient: trailing.first.gradient,
            ),
          );
        }
        upcomingPoints.addAll(trailing);
      }

      if (walkedSpots.length >= 2) {
        lineBarsData.add(
          LineChartBarData(
            spots: walkedSpots,
            isCurved: true,
            curveSmoothness: 0.35,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            color: const Color(0xFF94A3B8),
            belowBarData: BarAreaData(
              show: true,
              color: const Color(0xFF94A3B8).withValues(alpha: 0.14),
            ),
          ),
        );
      }

      if (upcomingPoints.length >= 2) {
        lineBarsData.add(
          LineChartBarData(
            spots: upcomingPoints
                .map((p) => FlSpot(p.distanceM, p.elevationM))
                .toList(),
            isCurved: true,
            curveSmoothness: 0.35,
            barWidth: 2.5,
            isStrokeCapRound: true,
            dotData: const FlDotData(show: false),
            color: showSlopeGradient ? null : _flatCurveColor(context),
            gradient: showSlopeGradient
                ? _buildSegmentLineGradient(upcomingPoints, splitX, maxDist)
                : null,
            belowBarData: BarAreaData(
              show: true,
              gradient: showSlopeGradient
                  ? _buildSegmentFillGradient(upcomingPoints, splitX, maxDist)
                  : _buildFlatFillGradient(context),
            ),
          ),
        );
      }

      if (lineBarsData.isEmpty) {
        lineBarsData.add(barData);
      }
    } else {
      lineBarsData.add(barData);
    }

    if (offTrailSpots != null && offTrailSpots.length >= 2) {
      lineBarsData.add(
        LineChartBarData(
          spots: offTrailSpots,
          isCurved: false,
          color: const Color(0xFFF97316),
          barWidth: 2.5,
          isStrokeCapRound: true,
          dashArray: const [6, 4],
          dotData: const FlDotData(show: false),
        ),
      );
    }

    final verticalLines = waypoints.map((w) {
      return VerticalLine(
        x: w.distanceFromStart!,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.2),
        strokeWidth: 1,
        dashArray: [4, 4],
      );
    }).toList();

    if (liveMeters != null && maxDist > 0) {
      final x = liveMeters.clamp(0.0, maxDist);
      final y = elevationAtDistance(points, x);
      final primary = Theme.of(context).colorScheme.primary;
      verticalLines.add(
        VerticalLine(
          x: x,
          color: primary.withValues(alpha: 0.6),
          strokeWidth: 1.5,
        ),
      );
      lineBarsData.add(
        LineChartBarData(
          spots: [FlSpot(x, y)],
          isCurved: false,
          color: Colors.transparent,
          barWidth: 0,
          dotData: FlDotData(
            show: true,
            getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
              radius: 5,
              color: primary,
              strokeColor: Theme.of(context).colorScheme.surface,
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }

    final highlightedDistance =
        scrubSample?.distanceM ?? externalHighlightedDistanceM;
    if (highlightedDistance != null && maxDist > 0) {
      final hx = highlightedDistance.clamp(0.0, maxDist);
      final hy = scrubSample != null
          ? scrubSample!.elevationM
          : elevationAtDistance(points, hx);
      final grade = scrubSample != null
          ? scrubSample!.gradePct
          : sampleElevationAtDistance(
              rawPoints: rawPoints.length >= 2 ? rawPoints : points,
              chartPoints: points,
              distanceM: hx,
            ).gradePct;
      verticalLines.add(
        VerticalLine(
          x: hx,
          color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.55),
          strokeWidth: 1.5,
        ),
      );
      lineBarsData.add(
        LineChartBarData(
          spots: [FlSpot(hx, hy)],
          isCurved: false,
          color: Colors.transparent,
          barWidth: 0,
          dotData: FlDotData(
            show: true,
            getDotPainter: (spot, percent, bar, index) => FlDotCirclePainter(
              radius: 5.5,
              color: showSlopeGradient
                  ? elevationGradientColor(grade)
                  : _flatCurveColor(context),
              strokeColor: Colors.white,
              strokeWidth: 2,
            ),
          ),
        ),
      );
    }

    final chart = LineChart(
      LineChartData(
        minX: 0,
        maxX: points.last.distanceM,
        minY: yMin,
        maxY: yMax,
        showingTooltipIndicators: const [],
        clipData: const FlClipData.all(),
        backgroundColor: Colors.transparent,
        gridData: compactTrailPage
            ? const FlGridData(show: false)
            : FlGridData(
                show: true,
                drawVerticalLine: false,
                horizontalInterval: yInterval,
                getDrawingHorizontalLine: (value) => FlLine(
                  color: Colors.black.withValues(alpha: 0.1),
                  strokeWidth: 1,
                  dashArray: [6, 4],
                ),
              ),
        borderData: FlBorderData(show: false),
        titlesData: compactTrailPage
            ? const FlTitlesData(show: false)
            : FlTitlesData(
                leftTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: leftAxisWidth,
                    interval: yInterval,
                    getTitlesWidget: (value, meta) {
                      if (value == meta.min || value == meta.max) {
                        return const SizedBox.shrink();
                      }
                      return Text(
                        formatElevation(value, unit: unit),
                        maxLines: 1,
                        softWrap: false,
                        style: TextStyle(
                          color: OutdoorTokens.of(context).inkSecondary,
                          fontSize: 10,
                          fontFamily: 'monospace',
                        ),
                      );
                    },
                  ),
                ),
                bottomTitles: AxisTitles(
                  sideTitles: SideTitles(
                    showTitles: true,
                    reservedSize: 22,
                    interval: xInterval,
                    getTitlesWidget: (value, meta) {
                      if (value == meta.max) return const SizedBox.shrink();
                      return Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          formatDistance(value, unit: unit),
                          maxLines: 1,
                          softWrap: false,
                          style: TextStyle(
                            color: OutdoorTokens.of(context).inkSecondary,
                            fontSize: 10,
                            fontFamily: 'monospace',
                          ),
                        ),
                      );
                    },
                  ),
                ),
                topTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
                rightTitles: const AxisTitles(
                  sideTitles: SideTitles(showTitles: false),
                ),
              ),
        lineTouchData: const LineTouchData(
          enabled: false,
          handleBuiltInTouches: false,
        ),
        lineBarsData: lineBarsData,
        extraLinesData: ExtraLinesData(verticalLines: verticalLines),
      ),
      duration: const Duration(milliseconds: 0),
    );

    if (!compactTrailPage) return chart;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelStyle = HiikoTokens.numbers.copyWith(
      fontSize: 11.5,
      fontWeight: FontWeight.w500,
      color: isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textSecondary,
    );

    if (minElev != null) {
      const double minBottom = 2.0;
      return Stack(
        children: [
          Positioned.fill(child: chart),
          Positioned(
            left: minOnRight ? null : 2,
            right: minOnRight ? 8 : null,
            bottom: minBottom,
            child: IgnorePointer(
              child: Text(
                formatElevation(minElev, unit: unit),
                style: labelStyle,
              ),
            ),
          ),
          if (maxElev != null)
            Positioned(
              left: maxOnLeft ? 2 : null,
              right: maxOnLeft ? null : 8,
              top: 2,
              child: IgnorePointer(
                child: Text(
                  formatElevation(maxElev, unit: unit),
                  style: labelStyle,
                ),
              ),
            ),
        ],
      );
    }

    return Stack(
      children: [
        Positioned.fill(child: chart),
        if (maxElev != null)
          Positioned(
            left: maxOnLeft ? 2 : null,
            right: maxOnLeft ? null : 8,
            top: 2,
            child: IgnorePointer(
              child: Text(
                formatElevation(maxElev, unit: unit),
                style: labelStyle,
              ),
            ),
          ),
      ],
    );
  }

  Color _flatCurveColor(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
  }

  LinearGradient _buildFlatFillGradient(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final top = isDark
        ? HiikoTokens.darkPrimary.withValues(alpha: 0.28)
        : compactTrailPage
        ? HiikoTokens.mint.withValues(alpha: 0.85)
        : HiikoTokens.forest.withValues(alpha: 0.18);
    final bottom = isDark
        ? HiikoTokens.darkPrimary.withValues(alpha: 0.03)
        : compactTrailPage
        ? HiikoTokens.mint.withValues(alpha: 0.45)
        : HiikoTokens.mint.withValues(alpha: 0.12);
    return LinearGradient(
      begin: Alignment.topCenter,
      end: Alignment.bottomCenter,
      colors: [top, bottom],
    );
  }

  LinearGradient _buildLineGradient() =>
      _buildSegmentLineGradient(points, 0.0, points.last.distanceM);

  LinearGradient _buildFillGradient() =>
      _buildSegmentFillGradient(points, 0.0, points.last.distanceM);

  LinearGradient _buildSegmentLineGradient(
    List<TrackPoint> pts,
    double startX,
    double endX,
  ) => _buildGradientRange(pts, startX, endX, alpha: 1.0);

  LinearGradient _buildSegmentFillGradient(
    List<TrackPoint> pts,
    double startX,
    double endX,
  ) => _buildGradientRange(pts, startX, endX, alpha: 0.18);

  LinearGradient _buildGradientRange(
    List<TrackPoint> pts,
    double startX,
    double endX, {
    required double alpha,
  }) {
    final span = endX - startX;
    if (pts.isEmpty || span <= 0) {
      final fallback = alpha < 1.0
          ? HiikoTokens.forest.withValues(alpha: alpha)
          : HiikoTokens.forest;
      return LinearGradient(
        colors: [
          fallback,
          alpha < 1.0 ? Colors.transparent : fallback,
        ],
        begin: alpha < 1.0 ? Alignment.topCenter : Alignment.centerLeft,
        end: alpha < 1.0 ? Alignment.bottomCenter : Alignment.centerRight,
      );
    }

    final colors = <Color>[];
    final stops = <double>[];

    for (final pt in pts) {
      final stop = ((pt.distanceM - startX) / span).clamp(0.0, 1.0);
      if (stops.isNotEmpty && stop <= stops.last) continue;
      stops.add(stop);
      final base = elevationGradientColor(pt.gradient);
      colors.add(alpha < 1.0 ? base.withValues(alpha: alpha) : base);
    }

    if (stops.isEmpty) {
      final c = elevationGradientColor(pts.first.gradient);
      final colored = alpha < 1.0 ? c.withValues(alpha: alpha) : c;
      return LinearGradient(colors: [colored, colored]);
    }

    if (stops.first > 0.0) {
      stops.insert(0, 0.0);
      colors.insert(0, colors.first);
    }
    if (stops.last < 1.0) {
      stops.add(1.0);
      colors.add(colors.last);
    }
    if (stops.length == 1) {
      stops.add(1.0);
      colors.add(colors.last);
    }

    return LinearGradient(
      begin: Alignment.centerLeft,
      end: Alignment.centerRight,
      colors: colors,
      stops: stops,
    );
  }
}

/// Shown when fewer than two points carry elevation.
class ElevationProfileEmptyState extends StatelessWidget {
  final double height;

  const ElevationProfileEmptyState({super.key, required this.height});

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return SizedBox(
      height: height,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.terrain, size: 32, color: color),
            const SizedBox(height: 8),
            Text(
              AppLocalizations.of(context)!.no_elevation_data,
              textAlign: TextAlign.center,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: color),
            ),
          ],
        ),
      ),
    );
  }
}
