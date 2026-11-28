import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/trail/elevation_profile_chart.dart';
import 'package:hiiko/components/trail/elevation_profile_math.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart' show tabularMetricStyle;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/conversion.dart';

export 'package:hiiko/components/trail/elevation_profile_math.dart'
    show
        ElevationScrubSample,
        TrackPoint,
        buildElevationTrackPoints,
        buildRawTrackPoints,
        elevationAtDistance,
        nearestPointAlongTrack,
        sampleElevationAtDistance;

class ElevationProfile extends ConsumerStatefulWidget {
  final Trail? trail;
  final Gpx gpx;

  final double chartHeight;
  final int smoothingWindowSize;
  final Function(TrackPoint? point)? onLineTouch;
  final void Function(ElevationScrubSample? sample)? onScrubChanged;
  final double? externalHighlightedDistanceM;
  final bool enableLineTouch;

  /// Overrides the header's total-duration stat when [gpx] has no `time`
  /// data (e.g. the route planner's in-progress `Gpx`, which has no
  /// timestamps). Ignored when `null`.
  final Duration? durationOverride;

  /// The user's live along-track distance in the chart's own x units (raw
  /// cumulative metres — see [buildElevationTrackPoints]). Non-null draws a
  /// "you are here" vertical guide + dot on the curve; null hides it.
  final ValueListenable<double?>? livePositionMeters;

  /// When true and [livePositionMeters] has a value, splits the curve into a
  /// muted slate walked segment `[0..liveMeters]` and a slope-colored upcoming
  /// segment `[liveMeters..maxDist]`.
  final bool splitLiveProgress;

  /// Optional off-trail preview spots drawn as a dashed orange curve on the
  /// chart when the user is off-trail.
  final ValueListenable<List<FlSpot>?>? offTrailPreviewSpots;

  /// When true, colors the curve by slope grade instead of the default hiiko
  /// single-color forest line + soft mint fill.
  final bool showSlopeGradient;

  /// When true, renders the clean trail-page profile (forest line, mint fill,
  /// start and peak elevation labels only; no stats header or grid ticks).
  final bool compactTrailPage;

  const ElevationProfile({
    super.key,
    this.trail,
    required this.gpx,
    this.chartHeight = 150,
    this.smoothingWindowSize = 30,
    this.onLineTouch,
    this.onScrubChanged,
    this.externalHighlightedDistanceM,
    this.enableLineTouch = true,
    this.durationOverride,
    this.livePositionMeters,
    this.splitLiveProgress = false,
    this.offTrailPreviewSpots,
    this.showSlopeGradient = false,
    this.compactTrailPage = false,
  });

  @override
  ConsumerState<ElevationProfile> createState() => _ElevationProfileState();
}

class _ElevationProfileState extends ConsumerState<ElevationProfile> {
  late List<TrackPoint> _rawPoints;
  late List<TrackPoint> _points;
  GpxTrailMetrics? _cachedMetrics;
  ElevationScrubSample? _scrubSample;
  double? _lastScrubDx;

  @override
  void initState() {
    super.initState();
    _rawPoints = buildRawTrackPoints(widget.gpx);
    _points = _parseGpx(widget.gpx, widget.smoothingWindowSize);
    _cachedMetrics = null;
  }

  @override
  void didUpdateWidget(ElevationProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    // identical() first: gpx 2.3.0's == has no identity short-circuit — it
    // deep-walks every trackpoint even when comparing an object to itself,
    // which made this check O(track) on every parent rebuild.
    if (!identical(oldWidget.gpx, widget.gpx) && oldWidget.gpx != widget.gpx ||
        oldWidget.smoothingWindowSize != widget.smoothingWindowSize) {
      _rawPoints = buildRawTrackPoints(widget.gpx);
      _points = _parseGpx(widget.gpx, widget.smoothingWindowSize);
      _cachedMetrics = null;
      _scrubSample = null;
      _lastScrubDx = null;
    }
  }

  List<TrackPoint> _parseGpx(Gpx gpx, int windowSize) =>
      buildElevationTrackPoints(gpx, windowSize);

  @override
  Widget build(BuildContext context) {
    // Watched here so the widget rebuilds on unit change; helper methods
    // read it via ref.read within the same frame.
    final unit = ref.watch(unitProvider);

    if (_points.length < 2) {
      return ElevationProfileEmptyState(height: widget.chartHeight);
    }

    var minPoint = _points.first;
    var maxPoint = _points.first;
    for (final p in _points) {
      if (p.elevationM < minPoint.elevationM) minPoint = p;
      if (p.elevationM > maxPoint.elevationM) maxPoint = p;
    }
    final minElev = minPoint.elevationM;
    final maxElev = maxPoint.elevationM;
    final maxDist = _points.last.distanceM;
    final trailDuration = widget.trail != null
        ? (trailDisplayDuration(widget.trail!) ?? 0)
        : 0.0;
    final maxDur =
        widget.durationOverride ??
        (trailDuration > 0
            ? Duration(seconds: trailDuration.round())
            : null) ??
        _points.last.duration;

    final yMin = (minElev / 100).floor() * 100.0;
    final yMax = ((maxElev + 100) / 50).ceil() * 50.0;

    final xInterval = niceChartInterval(maxDist, 5);
    final yInterval = niceChartInterval(yMax - yMin, 4);

    final activeScrub = _scrubSample ??
        (widget.externalHighlightedDistanceM != null
            ? sampleElevationAtDistance(
                rawPoints: _rawPoints.length >= 2 ? _rawPoints : _points,
                chartPoints: _points,
                distanceM: widget.externalHighlightedDistanceM!,
              )
            : null);

    final Widget statsHeader;
    if (activeScrub != null) {
      statsHeader = _buildStatsHeader([
        _buildStatText(
          formatDuration(activeScrub.duration),
          FontAwesomeIcons.clock,
        ),
        _buildStatText(
          formatDistance(activeScrub.distanceM, unit: unit),
          FontAwesomeIcons.ruler,
        ),
        _buildStatText(
          formatElevation(activeScrub.elevationM, unit: unit),
          FontAwesomeIcons.mountain,
        ),
        _buildStatText(
          '${activeScrub.gradePct >= 0 ? '+' : ''}${formatDecimal(activeScrub.gradePct, maxDecimals: 1)}%',
          activeScrub.gradePct >= 0
              ? FontAwesomeIcons.arrowTrendUp
              : FontAwesomeIcons.arrowTrendDown,
        ),
      ]);
    } else {
      final trail = widget.trail;
      final double elevationGain;
      final double elevationLoss;
      if (trail != null) {
        elevationGain = trail.elevationGain;
        elevationLoss = trail.elevationLoss;
      } else {
        final metrics = _cachedMetrics ??= computeTrailMetrics(widget.gpx);
        elevationGain = metrics.elevationGain;
        elevationLoss = metrics.elevationLoss;
      }
      statsHeader = _buildStatsHeader([
        _buildStatText(
          formatDuration(maxDur),
          FontAwesomeIcons.clock,
        ),
        _buildStatText(
          formatDistance(maxDist, unit: unit),
          FontAwesomeIcons.ruler,
        ),
        _buildStatText(
          formatElevation(elevationGain, unit: unit),
          FontAwesomeIcons.arrowTrendUp,
        ),
        _buildStatText(
          formatElevation(elevationLoss, unit: unit),
          FontAwesomeIcons.arrowTrendDown,
        ),
      ]);
    }

    if (widget.compactTrailPage) {
      final compactSpan = math.max(100.0, maxElev - minElev);
      final compactYMin = minElev - compactSpan * 0.14;
      final compactYMax = maxElev + compactSpan * 0.38;
      return SizedBox(
        height: widget.chartHeight,
        child: _buildChart(
          unit,
          compactYMin,
          compactYMax,
          maxDist,
          xInterval,
          yInterval,
          minElev: minElev,
          maxElev: maxElev,
          minOnRight: maxDist > 0 && minPoint.distanceM > maxDist * 0.5,
          maxOnLeft: maxDist > 0 && maxPoint.distanceM < maxDist * 0.5,
        ),
      );
    }

    return Column(
      children: [
        statsHeader,
        SizedBox(
          height: widget.chartHeight,
          child: _buildChart(
            unit,
            yMin,
            yMax,
            maxDist,
            xInterval,
            yInterval,
          ),
        ),
      ],
    );
  }

  Widget _buildStatsHeader(List<Widget> children) {
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceEvenly,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 4,
        children: children,
      ),
    );
  }

  Widget _buildStatText(String text, FaIconData icon) {
    final baseStyle = Theme.of(context).textTheme.labelLarge ?? const TextStyle();
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        FaIcon(icon, size: 16),
        const SizedBox(width: 4),
        Text(text, style: tabularMetricStyle(baseStyle)),
      ],
    );
  }

  void _updateScrubFromLocalDx(double localDx, double plotWidth, double maxDist) {
    if (_points.length < 2 || plotWidth <= 0 || maxDist <= 0) return;
    if (_lastScrubDx != null && (localDx - _lastScrubDx!).abs() < 0.5) {
      return;
    }
    _lastScrubDx = localDx;

    final fraction = ((localDx - _leftAxisWidth) / plotWidth).clamp(0.0, 1.0);
    final distanceM = fraction * maxDist;
    final sample = sampleElevationAtDistance(
      rawPoints: _rawPoints.length >= 2 ? _rawPoints : _points,
      chartPoints: _points,
      distanceM: distanceM,
    );

    setState(() {
      _scrubSample = sample;
    });

    widget.onScrubChanged?.call(sample);
    widget.onLineTouch?.call(
      TrackPoint(
        distanceM: sample.distanceM,
        elevationM: sample.elevationM,
        lonlat: Geographic(lat: sample.lat, lon: sample.lon),
        duration: sample.duration,
        gradient: sample.gradePct,
        color: elevationGradientColor(sample.gradePct),
      ),
    );
  }

  void _clearScrub() {
    if (_scrubSample == null && _lastScrubDx == null) return;
    setState(() {
      _scrubSample = null;
      _lastScrubDx = null;
    });
    widget.onScrubChanged?.call(null);
    widget.onLineTouch?.call(null);
  }

  // Must match leftTitles reservedSize so icon X positions align with the
  // plot area.
  static const _leftAxisWidth = 54.0;
  static const _iconSize = 14.0;

  Widget _buildChart(
    String unit,
    double yMin,
    double yMax,
    double maxDist,
    double xInterval,
    double yInterval, {
    double? minElev,
    double? maxElev,
    bool minOnRight = false,
    bool maxOnLeft = false,
  }) {
    final leftAxisWidth = widget.compactTrailPage ? 0.0 : _leftAxisWidth;
    final waypoints = widget.compactTrailPage
        ? const <Waypoint>[]
        : (widget.trail?.expand?.waypointsViaTrail ?? [])
              .where(
                (w) =>
                    w.distanceFromStart != null &&
                    w.distanceFromStart! <= maxDist,
              )
              .toList();

    return LayoutBuilder(
      builder: (context, constraints) {
        final plotWidth = constraints.maxWidth - leftAxisWidth;

        final chartChild = ElevationProfileChart(
          points: _points,
          rawPoints: _rawPoints,
          waypoints: waypoints,
          unit: unit,
          yMin: yMin,
          yMax: yMax,
          maxDist: maxDist,
          xInterval: xInterval,
          yInterval: yInterval,
          leftAxisWidth: leftAxisWidth,
          showSlopeGradient: widget.compactTrailPage
              ? false
              : widget.showSlopeGradient,
          splitLiveProgress: widget.splitLiveProgress,
          livePositionMeters: widget.livePositionMeters,
          offTrailPreviewSpots: widget.offTrailPreviewSpots,
          scrubSample: _scrubSample,
          externalHighlightedDistanceM: widget.externalHighlightedDistanceM,
          compactTrailPage: widget.compactTrailPage,
          minElev: minElev,
          maxElev: maxElev,
          minOnRight: minOnRight,
          maxOnLeft: maxOnLeft,
        );

        return Stack(
          clipBehavior: Clip.none,
          children: [
            if (widget.enableLineTouch)
              MouseRegion(
                onHover: (event) => _updateScrubFromLocalDx(
                  event.localPosition.dx,
                  plotWidth,
                  maxDist,
                ),
                onExit: (_) => _clearScrub(),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onHorizontalDragStart: (details) => _updateScrubFromLocalDx(
                    details.localPosition.dx,
                    plotWidth,
                    maxDist,
                  ),
                  onHorizontalDragUpdate: (details) => _updateScrubFromLocalDx(
                    details.localPosition.dx,
                    plotWidth,
                    maxDist,
                  ),
                  onHorizontalDragEnd: (_) => _clearScrub(),
                  onHorizontalDragCancel: _clearScrub,
                  onLongPressStart: (details) => _updateScrubFromLocalDx(
                    details.localPosition.dx,
                    plotWidth,
                    maxDist,
                  ),
                  onLongPressMoveUpdate: (details) => _updateScrubFromLocalDx(
                    details.localPosition.dx,
                    plotWidth,
                    maxDist,
                  ),
                  onLongPressEnd: (_) => _clearScrub(),
                  onTapDown: (details) => _updateScrubFromLocalDx(
                    details.localPosition.dx,
                    plotWidth,
                    maxDist,
                  ),
                  onTapUp: (_) => _clearScrub(),
                  onTapCancel: _clearScrub,
                  child: chartChild,
                ),
              )
            else
              chartChild,
            ...waypoints.map((w) {
              final fraction = (w.distanceFromStart! / maxDist).clamp(0.0, 1.0);
              final left =
                  (_leftAxisWidth + fraction * plotWidth - (_iconSize + 8) / 2)
                      .clamp(
                        _leftAxisWidth,
                        constraints.maxWidth - (_iconSize + 8),
                      );
              return Positioned(
                left: left,
                top: 4,
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.primary,
                    borderRadius: const BorderRadius.all(Radius.circular(16)),
                  ),
                  child: FaIcon(
                    w.icon,
                    size: _iconSize,
                    color: Theme.of(context).colorScheme.onPrimaryContainer,
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}
