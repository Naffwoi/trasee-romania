import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/gps_track_cropper.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;

typedef TrackCropSelection = ({int startIndex, int endIndex});

/// Offline modal bottom sheet allowing hikers to trim the start/end of a
/// recorded GPX track before saving or publishing (`I1-5`, `DI-11`, `CI-6`).
class TrackCropSheet extends StatefulWidget {
  const TrackCropSheet({
    super.key,
    required this.points,
    this.initialStartIndex,
    this.initialEndIndex,
    this.vehicleSuggestion,
    this.onOpenTimelineEditor,
  });

  final List<NavTrackPoint> points;
  final int? initialStartIndex;
  final int? initialEndIndex;
  final VehicleTailSuggestion? vehicleSuggestion;
  final VoidCallback? onOpenTimelineEditor;

  static Future<TrackCropSelection?> show(
    BuildContext context, {
    required List<NavTrackPoint> points,
    int? initialStartIndex,
    int? initialEndIndex,
    VehicleTailSuggestion? vehicleSuggestion,
    VoidCallback? onOpenTimelineEditor,
  }) {
    return showModalBottomSheet<TrackCropSelection>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => TrackCropSheet(
        points: points,
        initialStartIndex: initialStartIndex,
        initialEndIndex: initialEndIndex,
        vehicleSuggestion: vehicleSuggestion,
        onOpenTimelineEditor: onOpenTimelineEditor,
      ),
    );
  }

  @override
  State<TrackCropSheet> createState() => _TrackCropSheetState();
}

class _TrackCropSheetState extends State<TrackCropSheet> {
  late int _startIndex;
  late int _endIndex;
  late final List<FlSpot> _chartSpots;
  late final double _minEle;
  late final double _maxEle;
  late final double _totalDistM;

  @override
  void initState() {
    super.initState();
    final n = widget.points.length;
    final maxIdx = math.max(1, n - 1);
    _startIndex = (widget.initialStartIndex ?? 0).clamp(0, maxIdx - 1);
    _endIndex = (widget.initialEndIndex ?? maxIdx).clamp(
      _startIndex + 1,
      maxIdx,
    );
    _initChartData();
  }

  void _initChartData() {
    final pts = widget.points;
    if (pts.isEmpty) {
      _chartSpots = const <FlSpot>[FlSpot(0, 0), FlSpot(1, 0)];
      _minEle = 0;
      _maxEle = 10;
      _totalDistM = 1;
      return;
    }

    final lastDist = pts.last.distanceM;
    final useIndexAxis = lastDist <= 0;
    _totalDistM = useIndexAxis ? math.max(1.0, (pts.length - 1).toDouble()) : lastDist;

    // Downsample visual profile to <= 240 spots for 60fps slider dragging.
    final step = pts.length > 240 ? (pts.length / 239).ceil() : 1;
    final spots = <FlSpot>[];
    var minY = double.infinity;
    var maxY = double.negativeInfinity;

    for (var i = 0; i < pts.length; i++) {
      if (i % step != 0 && i != pts.length - 1) continue;
      final x = useIndexAxis ? i.toDouble() : pts[i].distanceM;
      final y = pts[i].ele.isFinite ? pts[i].ele : 0.0;
      spots.add(FlSpot(x, y));
      if (y < minY) minY = y;
      if (y > maxY) maxY = y;
    }

    if (!minY.isFinite || !maxY.isFinite) {
      minY = 0;
      maxY = 100;
    } else if ((maxY - minY).abs() < 10.0) {
      minY -= 5.0;
      maxY += 5.0;
    } else {
      final pad = (maxY - minY) * 0.1;
      minY -= pad;
      maxY += pad;
    }

    _chartSpots = spots;
    _minEle = minY;
    _maxEle = maxY;
  }

  double _xForIndex(int index) {
    final pts = widget.points;
    if (pts.isEmpty) return 0;
    final clamped = index.clamp(0, pts.length - 1);
    if (pts.last.distanceM <= 0) {
      return clamped.toDouble();
    }
    return pts[clamped].distanceM;
  }

  void _onTrimVehicleTail() {
    final suggestion = widget.vehicleSuggestion;
    if (suggestion == null) return;
    final n = widget.points.length;
    if (n < 2) return;
    setState(() {
      final targetEnd = suggestion.suggestedEndIndex.clamp(1, n - 1);
      if (_startIndex >= targetEnd) {
        _startIndex = targetEnd - 1;
      }
      _endIndex = targetEnd;
    });
  }

  void _onRangeChanged(RangeValues values) {
    final n = widget.points.length;
    if (n < 2) return;
    var newStart = values.start.round().clamp(0, n - 2);
    var newEnd = values.end.round().clamp(1, n - 1);
    if (newEnd <= newStart) {
      // Preserve >= 2 points based on whichever handle moved.
      if ((newStart - _startIndex).abs() >= (newEnd - _endIndex).abs()) {
        newStart = math.max(0, newEnd - 1);
      } else {
        newEnd = math.min(n - 1, newStart + 1);
      }
    }
    if (newStart == _startIndex && newEnd == _endIndex) return;
    setState(() {
      _startIndex = newStart;
      _endIndex = newEnd;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final n = widget.points.length;

    final preview = n >= 2
        ? GpsTrackCropper.preview(widget.points, _startIndex, _endIndex)
        : const TrackCropPreview(
            startIndex: 0,
            endIndex: 0,
            distanceM: 0,
            elevationGainM: 0,
            duration: Duration.zero,
          );

    final suggestion = widget.vehicleSuggestion;
    final showVehicleBanner =
        suggestion != null && _endIndex > suggestion.suggestedEndIndex;
    final vehicleMinutes = suggestion != null
        ? math.max(1, (suggestion.vehicleDuration.inSeconds / 60).round())
        : 0;

    final startX = _xForIndex(_startIndex);
    final endX = _xForIndex(_endIndex);
    final leftTrimFraction = _totalDistM > 0
        ? (startX / _totalDistM).clamp(0.0, 1.0)
        : 0.0;
    final rightTrimFraction = _totalDistM > 0
        ? (1.0 - (endX / _totalDistM)).clamp(0.0, 1.0)
        : 0.0;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(Icons.content_cut, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  l10n.cropTrackTitle,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                key: const ValueKey('crop-sheet-close'),
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          if (showVehicleBanner) ...[
            const SizedBox(height: 12),
            Container(
              key: const ValueKey('crop-sheet-vehicle-banner'),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.tertiaryContainer.withValues(
                  alpha: 0.55,
                ),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: theme.colorScheme.outline.withValues(alpha: 0.5),
                ),
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.directions_car_filled_outlined,
                    size: 22,
                    color: theme.colorScheme.onSurface,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      l10n.cropTrackVehicleBanner(vehicleMinutes),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton.tonal(
                    key: const ValueKey('crop-sheet-trim-tail'),
                    onPressed: _onTrimVehicleTail,
                    child: Text(l10n.cropTrackTrimAction),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            key: const ValueKey('crop-sheet-elevation-preview'),
            height: 136,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withValues(
                    alpha: 0.35,
                  ),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: theme.colorScheme.outlineVariant),
                ),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: LineChart(
                        LineChartData(
                          minX: 0,
                          maxX: _totalDistM,
                          minY: _minEle,
                          maxY: _maxEle,
                          clipData: const FlClipData.all(),
                          lineTouchData: const LineTouchData(enabled: false),
                          gridData: const FlGridData(show: false),
                          titlesData: const FlTitlesData(show: false),
                          borderData: FlBorderData(show: false),
                          extraLinesData: ExtraLinesData(
                            verticalLines: [
                              VerticalLine(
                                x: startX,
                                color: theme.colorScheme.primary,
                                strokeWidth: 2,
                              ),
                              VerticalLine(
                                x: endX,
                                color: theme.colorScheme.primary,
                                strokeWidth: 2,
                              ),
                            ],
                          ),
                          lineBarsData: [
                            LineChartBarData(
                              spots: _chartSpots,
                              isCurved: true,
                              curveSmoothness: 0.25,
                              barWidth: 2.2,
                              isStrokeCapRound: true,
                              color: theme.colorScheme.primary,
                              dotData: const FlDotData(show: false),
                              belowBarData: BarAreaData(
                                show: true,
                                color: theme.colorScheme.primary.withValues(
                                  alpha: 0.16,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    IgnorePointer(
                      child: CustomPaint(
                        painter: _CroppedRegionHatchPainter(
                          leftFraction: leftTrimFraction,
                          rightFraction: rightTrimFraction,
                          shadeColor: theme.colorScheme.scrim.withValues(
                            alpha: 0.18,
                          ),
                          stripeColor: theme.colorScheme.onSurface.withValues(
                            alpha: 0.22,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _CropMetricChip(
                  value: formatDistance(preview.distanceM),
                  label: l10n.stat_distance,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CropMetricChip(
                  value: formatElapsed(preview.duration),
                  label: l10n.stat_time,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _CropMetricChip(
                  value: '${preview.elevationGainM.round()}',
                  label: l10n.stat_meters_climbed,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '${l10n.cropTrackStartLabel}: ${formatDistance(n >= 2 ? widget.points[_startIndex].distanceM : 0)}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                '${l10n.cropTrackEndLabel}: ${formatDistance(n >= 2 ? widget.points[_endIndex].distanceM : 0)}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          if (n >= 2)
            RangeSlider(
              key: const ValueKey('crop-sheet-range-slider'),
              min: 0,
              max: (n - 1).toDouble(),
              divisions: n > 2 ? n - 1 : null,
              values: RangeValues(
                _startIndex.toDouble(),
                _endIndex.toDouble(),
              ),
              labels: RangeLabels(
                l10n.cropTrackStartLabel,
                l10n.cropTrackEndLabel,
              ),
              onChanged: n > 2 ? _onRangeChanged : null,
            ),
          const SizedBox(height: 12),
          HiikoButton(
            key: const ValueKey('crop-sheet-apply'),
            primary: true,
            disabled: n < 2,
            onPressed: n < 2
                ? null
                : () => Navigator.of(context).pop((
                    startIndex: _startIndex,
                    endIndex: _endIndex,
                  )),
            child: Text(l10n.cropTrackApplyButton),
          ),
          if (widget.onOpenTimelineEditor != null) ...[
            const SizedBox(height: 6),
            Center(
              child: TextButton.icon(
                key: const ValueKey('crop-sheet-open-timeline-editor'),
                onPressed: () {
                  final nav = Navigator.of(context);
                  if (nav.canPop()) {
                    nav.pop();
                  }
                  widget.onOpenTimelineEditor!();
                },
                icon: const Icon(Icons.view_timeline_outlined, size: 18),
                label: Text(l10n.timelineEditorTitle),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CropMetricChip extends StatelessWidget {
  const _CropMetricChip({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

/// Draws semi-transparent diagonal hatching over the trimmed start & end zones.
class _CroppedRegionHatchPainter extends CustomPainter {
  const _CroppedRegionHatchPainter({
    required this.leftFraction,
    required this.rightFraction,
    required this.shadeColor,
    required this.stripeColor,
  });

  final double leftFraction;
  final double rightFraction;
  final Color shadeColor;
  final Color stripeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (leftFraction > 0) {
      _paintHatchedRect(
        canvas,
        Rect.fromLTWH(0, 0, size.width * leftFraction, size.height),
      );
    }
    if (rightFraction > 0) {
      final w = size.width * rightFraction;
      _paintHatchedRect(
        canvas,
        Rect.fromLTWH(size.width - w, 0, w, size.height),
      );
    }
  }

  void _paintHatchedRect(Canvas canvas, Rect rect) {
    if (rect.width <= 0.5 || rect.height <= 0.5) return;
    final fillPaint = Paint()
      ..color = shadeColor
      ..style = PaintingStyle.fill;
    canvas.drawRect(rect, fillPaint);

    final stripePaint = Paint()
      ..color = stripeColor
      ..strokeWidth = 1.2
      ..style = PaintingStyle.stroke;

    canvas.save();
    canvas.clipRect(rect);
    const step = 8.0;
    final diag = rect.width + rect.height;
    for (double d = -rect.height; d <= diag; d += step) {
      canvas.drawLine(
        Offset(rect.left + d, rect.top),
        Offset(rect.left + d - rect.height, rect.bottom),
        stripePaint,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _CroppedRegionHatchPainter oldDelegate) {
    return oldDelegate.leftFraction != leftFraction ||
        oldDelegate.rightFraction != rightFraction ||
        oldDelegate.shadeColor != shadeColor ||
        oldDelegate.stripeColor != stripeColor;
  }
}
