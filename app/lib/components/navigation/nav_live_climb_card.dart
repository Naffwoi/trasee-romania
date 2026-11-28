import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/navigation/climb_segment_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart' show NavTrackPoint;

/// Semantic difficulty accent color mapped from [ClimbDifficultyGrade] via
/// [OutdoorTokens] (`DJ-12`).
Color climbDifficultyColor(
  ClimbDifficultyGrade grade,
  OutdoorTokens tokens,
) {
  return switch (grade) {
    ClimbDifficultyGrade.easy => tokens.statusSafe,
    ClimbDifficultyGrade.moderate => tokens.statusInfo,
    ClimbDifficultyGrade.hard => tokens.statusWarning,
    ClimbDifficultyGrade.alpine => tokens.statusDanger,
  };
}

/// Localized label for [ClimbDifficultyGrade].
String climbDifficultyLabel(
  ClimbDifficultyGrade grade,
  AppLocalizations l10n,
) {
  return switch (grade) {
    ClimbDifficultyGrade.easy => l10n.easy,
    ClimbDifficultyGrade.moderate => l10n.moderate,
    ClimbDifficultyGrade.hard => l10n.difficult,
    ClimbDifficultyGrade.alpine =>
      l10n.localeName.toLowerCase().startsWith('ro') ? 'Alpin' : 'Alpine',
  };
}

/// Compact live climb card rendered inside the navigation elevation drawer,
/// showing climb position (`Urcarea X din Y`), difficulty badge, mini slope
/// sparkline, remaining ascent & distance, and upcoming waypoints (`J4-2`).
class NavLiveClimbCard extends StatelessWidget {
  const NavLiveClimbCard({
    super.key,
    required this.progress,
    this.climbPoints,
    this.upcomingWaypoints = const <UpcomingWaypoint>[],
    this.unit = 'metric',
    this.onTap,
    this.onWaypointTap,
  });

  final ActiveClimbProgress progress;

  /// Optional track points overriding [ActiveClimbProgress.segment]'s points
  /// for the slope sparkline.
  final List<NavTrackPoint>? climbPoints;
  final List<UpcomingWaypoint> upcomingWaypoints;
  final String unit;
  final VoidCallback? onTap;
  final ValueChanged<UpcomingWaypoint>? onWaypointTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final segment = progress.segment;
    final gradeColor = climbDifficultyColor(segment.grade, tokens);
    final gradeLabel = climbDifficultyLabel(segment.grade, l10n);
    final sparklinePoints = climbPoints ?? segment.points;
    final remainingAscentMeters = math.max(0, progress.remainingAscentM.round());
    final gradeSign = segment.isDescent ? '-' : '+';
    final gradeText = '$gradeSign${formatDecimal(segment.avgGradePct, maxDecimals: 1, fixedDecimals: true, locale: l10n.localeName)}%';
    final remDistText = formatDistance(progress.remainingDistanceM, unit: unit, locale: l10n.localeName);

    final content = Container(
      key: const ValueKey('nav-live-climb-card'),
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                segment.isDescent
                    ? Icons.trending_down_rounded
                    : Icons.trending_up_rounded,
                size: 18,
                color: gradeColor,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  l10n.navClimbsPositionLabel(
                    progress.climbIndex,
                    progress.totalClimbs,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: tokens.inkPrimary,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                key: const ValueKey('nav-live-climb-grade-badge'),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: gradeColor.withValues(
                    alpha: tokens.isSunMode ? 0.16 : 0.14,
                  ),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: gradeColor,
                    width: tokens.borderWidth,
                  ),
                ),
                child: Text(
                  '$gradeLabel · $gradeText',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabularMetricStyle(
                    theme.textTheme.labelSmall?.copyWith(
                          color: gradeColor,
                          fontWeight: FontWeight.w800,
                        ) ??
                        TextStyle(
                          fontSize: 11,
                          color: gradeColor,
                          fontWeight: FontWeight.w800,
                        ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            key: const ValueKey('nav-live-climb-sparkline'),
            height: 44,
            child: CustomPaint(
              painter: _ClimbSlopeSparklinePainter(
                points: sparklinePoints,
                startDistanceM: segment.startDistanceM,
                endDistanceM: segment.endDistanceM,
                progress: progress.progress,
                isDescent: segment.isDescent,
                accentColor: gradeColor,
                completedColor: tokens.inkSecondary.withValues(alpha: 0.55),
                baselineColor: tokens.hairlineBorder,
                markerFillColor: tokens.surfaceCard,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              Text(
                l10n.navClimbsRemainingAscent(remainingAscentMeters),
                style: tabularMetricStyle(
                  theme.textTheme.labelLarge?.copyWith(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ) ??
                      TextStyle(
                        color: tokens.inkPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              Text(
                remDistText,
                style: tabularMetricStyle(
                  theme.textTheme.labelMedium?.copyWith(
                        color: tokens.inkSecondary,
                        fontWeight: FontWeight.w700,
                      ) ??
                      TextStyle(
                        color: tokens.inkSecondary,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
            ],
          ),
          if (upcomingWaypoints.isNotEmpty) ...[
            const SizedBox(height: 8),
            Divider(
              height: 1,
              thickness: tokens.borderWidth,
              color: tokens.hairlineBorder,
            ),
            const SizedBox(height: 8),
            NavUpcomingWaypointsRow(
              waypoints: upcomingWaypoints,
              unit: unit,
              onWaypointTap: onWaypointTap,
            ),
          ],
        ],
      ),
    );

    if (onTap == null) return content;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: content,
      ),
    );
  }
}

/// Compact row showing up to 3 upcoming trail waypoints and their distance ahead
/// (`J4-2`).
class NavUpcomingWaypointsRow extends StatelessWidget {
  const NavUpcomingWaypointsRow({
    super.key,
    required this.waypoints,
    this.unit = 'metric',
    this.maxItems = 3,
    this.onWaypointTap,
  });

  final List<UpcomingWaypoint> waypoints;
  final String unit;
  final int maxItems;
  final ValueChanged<UpcomingWaypoint>? onWaypointTap;

  @override
  Widget build(BuildContext context) {
    if (waypoints.isEmpty || maxItems <= 0) {
      return const SizedBox.shrink();
    }

    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final visible = waypoints.take(maxItems).toList(growable: false);

    return Column(
      key: const ValueKey('nav-upcoming-waypoints-row'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          l10n.navClimbsUpcomingWaypoints,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.labelSmall?.copyWith(
            color: tokens.inkSecondary,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            for (var i = 0; i < visible.length; i++)
              _UpcomingWaypointChip(
                key: ValueKey('nav-upcoming-waypoint-$i'),
                entry: visible[i],
                unit: unit,
                tokens: tokens,
                fallbackName: l10n.waypoints(1),
                onTap: onWaypointTap == null
                    ? null
                    : () => onWaypointTap!(visible[i]),
              ),
          ],
        ),
      ],
    );
  }
}

class _UpcomingWaypointChip extends StatelessWidget {
  const _UpcomingWaypointChip({
    super.key,
    required this.entry,
    required this.unit,
    required this.tokens,
    required this.fallbackName,
    this.onTap,
  });

  final UpcomingWaypoint entry;
  final String unit;
  final OutdoorTokens tokens;
  final String fallbackName;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rawName = entry.waypoint.name?.trim() ?? '';
    final label = rawName.isNotEmpty ? rawName : fallbackName;
    final distText = formatDistance(entry.distanceAheadM, unit: unit);

    final chipBody = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
      decoration: BoxDecoration(
        color: tokens.surfaceElevated,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          FaIcon(
            entry.waypoint.icon,
            size: 12,
            color: tokens.actionPrimary,
          ),
          const SizedBox(width: 5),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: tokens.inkPrimary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          const SizedBox(width: 5),
          Text(
            distText,
            style: tabularMetricStyle(
              theme.textTheme.labelSmall?.copyWith(
                    color: tokens.inkSecondary,
                    fontWeight: FontWeight.w600,
                  ) ??
                  TextStyle(color: tokens.inkSecondary, fontSize: 11),
            ),
          ),
        ],
      ),
    );

    if (onTap == null) return chipBody;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: chipBody,
      ),
    );
  }
}

class _ClimbSlopeSparklinePainter extends CustomPainter {
  const _ClimbSlopeSparklinePainter({
    required this.points,
    required this.startDistanceM,
    required this.endDistanceM,
    required this.progress,
    required this.isDescent,
    required this.accentColor,
    required this.completedColor,
    required this.baselineColor,
    required this.markerFillColor,
  });

  final List<NavTrackPoint> points;
  final double startDistanceM;
  final double endDistanceM;
  final double progress;
  final bool isDescent;
  final Color accentColor;
  final Color completedColor;
  final Color baselineColor;
  final Color markerFillColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    const padH = 5.0;
    const padV = 5.0;
    final drawW = math.max(1.0, size.width - padH * 2);
    final drawH = math.max(1.0, size.height - padV * 2);
    final bottomY = padV + drawH;

    // Subtle baseline across the bottom of the sparkline.
    final baselinePaint = Paint()
      ..color = baselineColor.withValues(alpha: 0.65)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawLine(
      Offset(padH, bottomY),
      Offset(padH + drawW, bottomY),
      baselinePaint,
    );

    final vertices = _buildCanvasVertices(padH, padV, drawW, drawH);
    if (vertices.length < 2) return;

    final clampedProgress = progress.isFinite
        ? progress.clamp(0.0, 1.0).toDouble()
        : 0.0;
    final splitX = padH + clampedProgress * drawW;
    final splitY = _interpolateYAtX(vertices, splitX);

    final completedPts = <Offset>[];
    final remainingPts = <Offset>[];
    for (final v in vertices) {
      if (v.dx <= splitX) {
        completedPts.add(v);
      } else {
        remainingPts.add(v);
      }
    }
    if (completedPts.isEmpty || (completedPts.last.dx - splitX).abs() > 0.01) {
      completedPts.add(Offset(splitX, splitY));
    }
    if (remainingPts.isEmpty || (remainingPts.first.dx - splitX).abs() > 0.01) {
      remainingPts.insert(0, Offset(splitX, splitY));
    }

    if (completedPts.length >= 2) {
      _drawFilledPolyline(
        canvas,
        completedPts,
        bottomY,
        lineColor: completedColor,
        fillColor: completedColor.withValues(alpha: 0.14),
        strokeWidth: 2.0,
      );
    }

    if (remainingPts.length >= 2) {
      _drawFilledPolyline(
        canvas,
        remainingPts,
        bottomY,
        lineColor: accentColor,
        fillColor: accentColor.withValues(alpha: 0.18),
        strokeWidth: 2.6,
      );
    }

    // Live position dot along the climb slope.
    final markerPos = Offset(splitX, splitY);
    canvas.drawCircle(
      markerPos,
      4.5,
      Paint()..color = accentColor,
    );
    canvas.drawCircle(
      markerPos,
      2.1,
      Paint()..color = markerFillColor,
    );
  }

  List<Offset> _buildCanvasVertices(
    double padH,
    double padV,
    double drawW,
    double drawH,
  ) {
    final spanDist = endDistanceM - startDistanceM;
    if (points.length < 2 || !spanDist.isFinite || spanDist <= 0) {
      final startY = isDescent ? padV : padV + drawH;
      final endY = isDescent ? padV + drawH : padV;
      return <Offset>[
        Offset(padH, startY),
        Offset(padH + drawW, endY),
      ];
    }

    var minEle = double.infinity;
    var maxEle = double.negativeInfinity;
    for (final p in points) {
      if (!p.ele.isFinite || !p.distanceM.isFinite) continue;
      if (p.ele < minEle) minEle = p.ele;
      if (p.ele > maxEle) maxEle = p.ele;
    }
    if (!minEle.isFinite || !maxEle.isFinite) {
      return <Offset>[
        Offset(padH, padV + drawH),
        Offset(padH + drawW, padV),
      ];
    }

    final eleRange = maxEle - minEle;
    final vertices = <Offset>[];
    for (final p in points) {
      if (!p.ele.isFinite || !p.distanceM.isFinite) continue;
      final xNorm = ((p.distanceM - startDistanceM) / spanDist).clamp(0.0, 1.0);
      final yNorm = eleRange > 1e-3 ? (p.ele - minEle) / eleRange : 0.5;
      vertices.add(
        Offset(padH + xNorm * drawW, padV + drawH - yNorm * drawH),
      );
    }
    return vertices;
  }

  static double _interpolateYAtX(List<Offset> vertices, double x) {
    if (x <= vertices.first.dx) return vertices.first.dy;
    if (x >= vertices.last.dx) return vertices.last.dy;
    for (var i = 1; i < vertices.length; i++) {
      final a = vertices[i - 1];
      final b = vertices[i];
      if (x <= b.dx) {
        final dx = b.dx - a.dx;
        if (dx <= 1e-6) return b.dy;
        final t = (x - a.dx) / dx;
        return a.dy + (b.dy - a.dy) * t;
      }
    }
    return vertices.last.dy;
  }

  static void _drawFilledPolyline(
    Canvas canvas,
    List<Offset> pts,
    double bottomY, {
    required Color lineColor,
    required Color fillColor,
    required double strokeWidth,
  }) {
    final areaPath = Path()..moveTo(pts.first.dx, bottomY);
    final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
    for (final p in pts) {
      areaPath.lineTo(p.dx, p.dy);
    }
    for (var i = 1; i < pts.length; i++) {
      linePath.lineTo(pts[i].dx, pts[i].dy);
    }
    areaPath
      ..lineTo(pts.last.dx, bottomY)
      ..close();

    canvas.drawPath(
      areaPath,
      Paint()
        ..color = fillColor
        ..style = PaintingStyle.fill,
    );
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(covariant _ClimbSlopeSparklinePainter oldDelegate) {
    return oldDelegate.points != points ||
        oldDelegate.startDistanceM != startDistanceM ||
        oldDelegate.endDistanceM != endDistanceM ||
        oldDelegate.progress != progress ||
        oldDelegate.isDescent != isDescent ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.completedColor != completedColor ||
        oldDelegate.baselineColor != baselineColor ||
        oldDelegate.markerFillColor != markerFillColor;
  }
}
