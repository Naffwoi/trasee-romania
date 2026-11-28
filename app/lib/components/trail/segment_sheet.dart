import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';

/// Pure segment statistics computed across a `[startKm, endKm]` slice of a
/// trail track (`RD8-6`).
@immutable
class TrailSegmentStats {
  const TrailSegmentStats({
    required this.totalDistanceM,
    required this.startKm,
    required this.endKm,
    required this.segmentDistanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.avgGradePercent,
    required this.estimatedDurationMinutes,
    required this.profileSamples,
    required this.startFraction,
    required this.endFraction,
  });

  final double totalDistanceM;
  final double startKm;
  final double endKm;
  final double segmentDistanceM;
  final double elevationGainM;
  final double elevationLossM;
  final double avgGradePercent;

  /// Naismith's rule duration in minutes (`distanceKm / 4.0 + gainM / 600.0` h).
  final int estimatedDurationMinutes;

  /// Track elevation samples `(distanceKm, elevationM)` across the full trail
  /// for rendering the mini elevation sparkline.
  final List<({double distanceKm, double elevationM})> profileSamples;

  /// Normalized `[0.0, 1.0]` start bound of the selected range.
  final double startFraction;

  /// Normalized `[0.0, 1.0]` end bound of the selected range.
  final double endFraction;
}

double _interpolateElevationAt(
  List<double> cumDistM,
  List<double> elevations,
  double targetM,
) {
  if (cumDistM.isEmpty) return 0.0;
  if (targetM <= cumDistM.first) return elevations.first;
  if (targetM >= cumDistM.last) return elevations.last;

  var lo = 0;
  var hi = cumDistM.length - 1;
  while (hi - lo > 1) {
    final mid = (lo + hi) >> 1;
    if (cumDistM[mid] <= targetM) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final span = cumDistM[hi] - cumDistM[lo];
  if (span <= 0) return elevations[lo];
  final t = (targetM - cumDistM[lo]) / span;
  return elevations[lo] + (elevations[hi] - elevations[lo]) * t;
}

/// Computes cumulative distance, `[startKm, endKm]` segment distance, elevation
/// gain/loss, average grade %, and Naismith estimated duration (`distanceKm/4.0
/// + gainM/600.0` hours -> minutes) from [points].
TrailSegmentStats computeTrailSegmentStats(
  List<Geographic> points, {
  double? startKm,
  double? endKm,
}) {
  if (points.length < 2) {
    final singleEle = points.isNotEmpty
        ? (points.first.optElev != null && points.first.optElev!.isFinite
              ? points.first.optElev!
              : 0.0)
        : 0.0;
    return TrailSegmentStats(
      totalDistanceM: 0.0,
      startKm: 0.0,
      endKm: 0.0,
      segmentDistanceM: 0.0,
      elevationGainM: 0.0,
      elevationLossM: 0.0,
      avgGradePercent: 0.0,
      estimatedDurationMinutes: 0,
      profileSamples: points.isEmpty
          ? const []
          : [(distanceKm: 0.0, elevationM: singleEle)],
      startFraction: 0.0,
      endFraction: 1.0,
    );
  }

  final n = points.length;
  final cumDistM = List<double>.filled(n, 0.0);
  final elevations = List<double>.filled(n, 0.0);

  double? lastKnownEle;
  for (var i = 0; i < n; i++) {
    final p = points[i];
    final optEle = p.optElev;
    if (optEle != null && optEle.isFinite) {
      lastKnownEle = optEle;
    }
    elevations[i] = lastKnownEle ?? 0.0;
    if (i > 0) {
      final hop = SphericalGreatCircle(points[i - 1]).distanceTo(p);
      cumDistM[i] = cumDistM[i - 1] + (hop.isFinite && hop > 0 ? hop : 0.0);
    }
  }

  // Backfill any leading 2D points if a later vertex had elevation.
  if (points.first.optElev == null) {
    final firstValidIdx = points.indexWhere(
      (p) => p.optElev != null && p.optElev!.isFinite,
    );
    if (firstValidIdx > 0) {
      final fill = points[firstValidIdx].optElev!;
      for (var i = 0; i < firstValidIdx; i++) {
        elevations[i] = fill;
      }
    }
  }

  final totalDistanceM = cumDistM.last;
  final totalKm = totalDistanceM / 1000.0;

  var resolvedStartKm = (startKm != null && startKm.isFinite)
      ? startKm.clamp(0.0, totalKm)
      : 0.0;
  var resolvedEndKm = (endKm != null && endKm.isFinite)
      ? endKm.clamp(0.0, totalKm)
      : totalKm;
  if (resolvedStartKm > resolvedEndKm) {
    final tmp = resolvedStartKm;
    resolvedStartKm = resolvedEndKm;
    resolvedEndKm = tmp;
  }

  final startM = resolvedStartKm * 1000.0;
  final endM = resolvedEndKm * 1000.0;
  final segmentDistanceM = math.max(0.0, endM - startM);

  // Build interpolated elevation series across [startM, endM].
  final startEle = _interpolateElevationAt(cumDistM, elevations, startM);
  final endEle = _interpolateElevationAt(cumDistM, elevations, endM);

  var gainM = 0.0;
  var lossM = 0.0;
  var prevEle = startEle;
  for (var i = 0; i < n; i++) {
    final d = cumDistM[i];
    if (d <= startM) continue;
    if (d >= endM) break;
    final diff = elevations[i] - prevEle;
    if (diff > 0) {
      gainM += diff;
    } else if (diff < 0) {
      lossM += -diff;
    }
    prevEle = elevations[i];
  }
  final finalDiff = endEle - prevEle;
  if (finalDiff > 0) {
    gainM += finalDiff;
  } else if (finalDiff < 0) {
    lossM += -finalDiff;
  }

  final avgGradePercent = segmentDistanceM > 0.5
      ? ((endEle - startEle) / segmentDistanceM) * 100.0
      : 0.0;

  final segmentDistanceKm = segmentDistanceM / 1000.0;
  final naismithHours = (segmentDistanceKm / 4.0) + (gainM / 600.0);
  final estimatedDurationMinutes = naismithHours.isFinite
      ? (naismithHours * 60.0).round()
      : 0;

  // Downsample profile samples to at most 96 points for crisp sparkline painting.
  final samples = <({double distanceKm, double elevationM})>[];
  if (n <= 96) {
    for (var i = 0; i < n; i++) {
      samples.add((distanceKm: cumDistM[i] / 1000.0, elevationM: elevations[i]));
    }
  } else {
    for (var i = 0; i < 96; i++) {
      final frac = i / 95.0;
      final distM = frac * totalDistanceM;
      samples.add((
        distanceKm: distM / 1000.0,
        elevationM: _interpolateElevationAt(cumDistM, elevations, distM),
      ));
    }
  }

  final startFraction = totalDistanceM > 0
      ? (startM / totalDistanceM).clamp(0.0, 1.0)
      : 0.0;
  final endFraction = totalDistanceM > 0
      ? (endM / totalDistanceM).clamp(0.0, 1.0)
      : 1.0;

  return TrailSegmentStats(
    totalDistanceM: totalDistanceM,
    startKm: resolvedStartKm,
    endKm: resolvedEndKm,
    segmentDistanceM: segmentDistanceM,
    elevationGainM: gainM,
    elevationLossM: lossM,
    avgGradePercent: avgGradePercent,
    estimatedDurationMinutes: estimatedDurationMinutes,
    profileSamples: samples,
    startFraction: startFraction,
    endFraction: endFraction,
  );
}

String _formatNaismithDuration(int totalMinutes) {
  if (totalMinutes <= 0) return '0 min';
  return formatDurationSeconds(totalMinutes * 60);
}

String _formatSignedGrade(double pct) {
  final rounded = pct.abs() < 0.05 ? 0.0 : pct;
  final prefix = rounded > 0 ? '+' : '';
  return '$prefix${formatDecimal(rounded, maxDecimals: 1)}';
}

/// Opens the trail segment inspector bottom sheet (`RD8-6`).
Future<TrailSegmentStats?> showSegmentSheet(
  BuildContext context, {
  required List<Geographic> points,
  String? trailName,
  double? initialStartKm,
  double? initialEndKm,
  ValueChanged<TrailSegmentStats>? onSegmentChanged,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<TrailSegmentStats>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    backgroundColor: tokens.surfaceCard,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => SegmentSheet(
      points: points,
      trailName: trailName,
      initialStartKm: initialStartKm,
      initialEndKm: initialEndKm,
      onSegmentChanged: onSegmentChanged,
    ),
  );
}

/// Trail segment inspector bottom sheet with interactive [RangeSlider],
/// highlighted mini elevation sparkline, and 4 tabular metric pills (`RD8-6`).
class SegmentSheet extends StatefulWidget {
  const SegmentSheet({
    super.key,
    required this.points,
    this.trailName,
    this.initialStartKm,
    this.initialEndKm,
    this.onSegmentChanged,
  });

  final List<Geographic> points;
  final String? trailName;
  final double? initialStartKm;
  final double? initialEndKm;
  final ValueChanged<TrailSegmentStats>? onSegmentChanged;

  @override
  State<SegmentSheet> createState() => _SegmentSheetState();
}

class _SegmentSheetState extends State<SegmentSheet> {
  late TrailSegmentStats _stats;
  late double _totalKm;

  @override
  void initState() {
    super.initState();
    _recompute(widget.initialStartKm, widget.initialEndKm, notify: false);
  }

  @override
  void didUpdateWidget(covariant SegmentSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.points, widget.points)) {
      _recompute(widget.initialStartKm, widget.initialEndKm, notify: false);
    }
  }

  void _recompute(double? startKm, double? endKm, {required bool notify}) {
    final next = computeTrailSegmentStats(
      widget.points,
      startKm: startKm,
      endKm: endKm,
    );
    _stats = next;
    _totalKm = next.totalDistanceM / 1000.0;
    if (notify) {
      widget.onSegmentChanged?.call(next);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final locale = Localizations.maybeLocaleOf(context)?.toString();

    final highlightColor = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final hasRange = _totalKm > 0.01;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        key: const ValueKey('segment-sheet'),
        padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: isDark
                        ? HiikoTokens.darkSurfaceElevated
                        : HiikoTokens.mint,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.show_chart_rounded,
                    color: highlightColor,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        l10n.segment_sheet_title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontWeight: FontWeight.w800,
                          color: tokens.inkPrimary,
                        ),
                      ),
                      if (widget.trailName != null &&
                          widget.trailName!.trim().isNotEmpty)
                        Text(
                          widget.trailName!.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontFamily: HiikoTokens.fontFamily,
                            color: tokens.inkSecondary,
                          ),
                        ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('segment-sheet-close-btn'),
                  tooltip: l10n.close,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  onPressed: () => Navigator.of(context).maybePop(_stats),
                  icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  l10n.segment_sheet_range(
                    formatDecimal(
                      _stats.startKm,
                      maxDecimals: 1,
                      fixedDecimals: true,
                      locale: Localizations.maybeLocaleOf(context)?.languageCode,
                    ),
                    formatDecimal(
                      _stats.endKm,
                      maxDecimals: 1,
                      fixedDecimals: true,
                      locale: Localizations.maybeLocaleOf(context)?.languageCode,
                    ),
                  ),
                  key: const ValueKey('segment-range-label'),
                  style: HiikoTokens.numbers.copyWith(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                    color: tokens.inkPrimary,
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? HiikoTokens.darkSurfaceElevated
                        : HiikoTokens.mint,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: tokens.hairlineBorder,
                      width: tokens.borderWidth,
                    ),
                  ),
                  child: Text(
                    l10n.segment_sheet_grade(
                      _formatSignedGrade(_stats.avgGradePercent),
                    ),
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: highlightColor,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              height: 98,
              padding: const EdgeInsets.fromLTRB(10, 10, 10, 8),
              decoration: BoxDecoration(
                color: isDark ? HiikoTokens.darkBackground : HiikoTokens.sage,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
              ),
              child: CustomPaint(
                key: const ValueKey('segment-sparkline'),
                painter: _SegmentSparklinePainter(
                  samples: _stats.profileSamples,
                  startFraction: _stats.startFraction,
                  endFraction: _stats.endFraction,
                  highlightColor: highlightColor,
                  mutedColor: tokens.inkSecondary.withValues(alpha: 0.32),
                  gridColor: tokens.hairlineBorder,
                  labelColor: tokens.inkSecondary,
                ),
              ),
            ),
            const SizedBox(height: 6),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: highlightColor,
                inactiveTrackColor: tokens.hairlineBorder,
                thumbColor: highlightColor,
                overlayColor: highlightColor.withValues(alpha: 0.14),
                trackHeight: 4,
              ),
              child: RangeSlider(
                key: const ValueKey('segment-range-slider'),
                min: 0.0,
                max: hasRange ? _totalKm : 1.0,
                values: hasRange
                    ? RangeValues(
                        _stats.startKm.clamp(0.0, _totalKm),
                        _stats.endKm.clamp(0.0, _totalKm),
                      )
                    : const RangeValues(0.0, 1.0),
                onChanged: hasRange
                    ? (values) {
                        setState(() {
                          _recompute(
                            values.start,
                            values.end,
                            notify: true,
                          );
                        });
                      }
                    : null,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: _SegmentMetricPill(
                    key: const ValueKey('segment-metric-distance'),
                    icon: Icons.straighten_rounded,
                    label: l10n.distance,
                    value: formatDistance(
                      _stats.segmentDistanceM,
                      fractionDigits: 1,
                      locale: locale,
                    ),
                    accentColor: highlightColor,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SegmentMetricPill(
                    key: const ValueKey('segment-metric-duration'),
                    icon: Icons.schedule_rounded,
                    label: l10n.duration,
                    value: _formatNaismithDuration(
                      _stats.estimatedDurationMinutes,
                    ),
                    accentColor: highlightColor,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: _SegmentMetricPill(
                    key: const ValueKey('segment-metric-gain'),
                    icon: Icons.north_east_rounded,
                    label: l10n.elevation_gain,
                    value: '+${_stats.elevationGainM.round()} m',
                    accentColor: tokens.statusSafe,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: _SegmentMetricPill(
                    key: const ValueKey('segment-metric-loss'),
                    icon: Icons.south_east_rounded,
                    label: l10n.elevation_loss,
                    value: '-${_stats.elevationLossM.round()} m',
                    accentColor: tokens.statusInfo,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentMetricPill extends StatelessWidget {
  const _SegmentMetricPill({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    required this.accentColor,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color accentColor;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? HiikoTokens.darkBackground : HiikoTokens.sage,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(icon, size: 14, color: accentColor),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: HiikoTokens.fontFamily,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: tokens.inkSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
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
        ],
      ),
    );
  }
}

class _SegmentSparklinePainter extends CustomPainter {
  const _SegmentSparklinePainter({
    required this.samples,
    required this.startFraction,
    required this.endFraction,
    required this.highlightColor,
    required this.mutedColor,
    required this.gridColor,
    required this.labelColor,
  });

  final List<({double distanceKm, double elevationM})> samples;
  final double startFraction;
  final double endFraction;
  final Color highlightColor;
  final Color mutedColor;
  final Color gridColor;
  final Color labelColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.length < 2 || size.width <= 0 || size.height <= 0) return;

    final topPad = 12.0;
    final bottomPad = 6.0;
    final plotHeight = math.max(1.0, size.height - topPad - bottomPad);
    final totalKm = samples.last.distanceKm;

    var minEle = samples.first.elevationM;
    var maxEle = samples.first.elevationM;
    for (final s in samples) {
      if (s.elevationM < minEle) minEle = s.elevationM;
      if (s.elevationM > maxEle) maxEle = s.elevationM;
    }
    final eleSpan = math.max(1.0, maxEle - minEle);

    Offset toOffset(({double distanceKm, double elevationM}) s, int idx) {
      final xFrac = totalKm > 0
          ? (s.distanceKm / totalKm).clamp(0.0, 1.0)
          : idx / (samples.length - 1);
      final yFrac = (s.elevationM - minEle) / eleSpan;
      return Offset(
        xFrac * size.width,
        topPad + (1.0 - yFrac) * plotHeight,
      );
    }

    final pts = [
      for (var i = 0; i < samples.length; i++) toOffset(samples[i], i),
    ];

    // Full muted elevation baseline + area.
    final fullLine = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (var i = 1; i < pts.length; i++) {
      fullLine.lineTo(pts[i].dx, pts[i].dy);
    }
    final fullFill = Path.from(fullLine)
      ..lineTo(pts.last.dx, size.height - bottomPad)
      ..lineTo(pts.first.dx, size.height - bottomPad)
      ..close();

    canvas.drawPath(
      fullFill,
      Paint()..color = mutedColor.withValues(alpha: 0.18),
    );
    canvas.drawPath(
      fullLine,
      Paint()
        ..color = mutedColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Selected range clipped highlight in HiikoTokens.forest (or darkPrimary).
    final selLeft = startFraction.clamp(0.0, 1.0) * size.width;
    final selRight = endFraction.clamp(0.0, 1.0) * size.width;
    if (selRight > selLeft + 0.5) {
      canvas.save();
      canvas.clipRect(Rect.fromLTRB(selLeft, 0, selRight, size.height));
      canvas.drawPath(
        fullFill,
        Paint()..color = highlightColor.withValues(alpha: 0.22),
      );
      canvas.drawPath(
        fullLine,
        Paint()
          ..color = highlightColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.8
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.restore();

      final guidePaint = Paint()
        ..color = highlightColor.withValues(alpha: 0.55)
        ..strokeWidth = 1.2;
      canvas.drawLine(
        Offset(selLeft, topPad),
        Offset(selLeft, size.height - bottomPad),
        guidePaint,
      );
      canvas.drawLine(
        Offset(selRight, topPad),
        Offset(selRight, size.height - bottomPad),
        guidePaint,
      );
    }

    // Subtle min/max elevation captions.
    final maxTp = TextPainter(
      text: TextSpan(
        text: '${maxEle.round()} m',
        style: HiikoTokens.numbers.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w700,
          color: labelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    maxTp.paint(canvas, const Offset(2, 0));

    final minTp = TextPainter(
      text: TextSpan(
        text: '${minEle.round()} m',
        style: HiikoTokens.numbers.copyWith(
          fontSize: 9.5,
          fontWeight: FontWeight.w600,
          color: labelColor,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    minTp.paint(
      canvas,
      Offset(size.width - minTp.width - 2, 0),
    );
  }

  @override
  bool shouldRepaint(covariant _SegmentSparklinePainter old) =>
      !identical(old.samples, samples) ||
      (old.startFraction - startFraction).abs() > 0.002 ||
      (old.endFraction - endFraction).abs() > 0.002 ||
      old.highlightColor != highlightColor;
}
