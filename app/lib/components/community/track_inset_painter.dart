import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/geo/polyline.dart';

/// Safely decodes an encoded polyline string into valid geographic points.
/// Returns an empty list on null, empty, or malformed input.
List<Geographic> decodeTrackPolylineSafely(String? polyline) {
  if (polyline == null || polyline.trim().isEmpty) return const [];
  try {
    final decoded = PolylineUtil.decode(polyline.trim());
    final valid = decoded
        .where((p) => p.lat.isFinite && p.lon.isFinite)
        .toList(growable: false);
    return valid.length >= 2 ? valid : const [];
  } catch (_) {
    return const [];
  }
}

/// 86 × 86 px translucent polyline preview badge painted in the bottom-right
/// corner of a `PostCard` photo block.
class TrackInset extends StatelessWidget {
  const TrackInset({
    super.key,
    required this.points,
    this.size = 86,
  });

  final List<Geographic> points;
  final double size;

  @override
  Widget build(BuildContext context) {
    if (points.length < 2) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.6),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      padding: const EdgeInsets.all(10),
      child: CustomPaint(
        painter: TrackInsetPainter(
          points: points,
          strokeColor: scheme.primary,
          startColor: scheme.primary,
          endColor: scheme.tertiary,
        ),
      ),
    );
  }
}

class TrackInsetPainter extends CustomPainter {
  const TrackInsetPainter({
    required this.points,
    required this.strokeColor,
    required this.startColor,
    required this.endColor,
  });

  final List<Geographic> points;
  final Color strokeColor;
  final Color startColor;
  final Color endColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2 || size.isEmpty) return;

    double minLat = points.first.lat;
    double maxLat = points.first.lat;
    double minLon = points.first.lon;
    double maxLon = points.first.lon;
    for (final pt in points) {
      if (pt.lat < minLat) minLat = pt.lat;
      if (pt.lat > maxLat) maxLat = pt.lat;
      if (pt.lon < minLon) minLon = pt.lon;
      if (pt.lon > maxLon) maxLon = pt.lon;
    }

    final midLatRad = ((minLat + maxLat) / 2.0) * math.pi / 180.0;
    final lonScale = math.cos(midLatRad).abs().clamp(0.1, 1.0);

    final rawW = (maxLon - minLon) * lonScale;
    final rawH = maxLat - minLat;
    final span = math.max(rawW, rawH);
    if (span <= 0) return;

    final pad = 3.0;
    final drawW = math.max(1.0, size.width - pad * 2);
    final drawH = math.max(1.0, size.height - pad * 2);
    final scale = math.min(drawW / math.max(rawW, 1e-9), drawH / math.max(rawH, 1e-9));
    final offsetX = pad + (drawW - rawW * scale) / 2.0;
    final offsetY = pad + (drawH - rawH * scale) / 2.0;

    Offset project(Geographic pt) {
      final x = offsetX + (pt.lon - minLon) * lonScale * scale;
      final y = offsetY + (maxLat - pt.lat) * scale;
      return Offset(x, y);
    }

    final path = Path();
    final first = project(points.first);
    path.moveTo(first.dx, first.dy);
    for (var i = 1; i < points.length; i++) {
      final o = project(points[i]);
      path.lineTo(o.dx, o.dy);
    }

    final linePaint = Paint()
      ..color = strokeColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, linePaint);

    final last = project(points.last);
    canvas.drawCircle(first, 3.0, Paint()..color = startColor);
    canvas.drawCircle(last, 3.0, Paint()..color = endColor);
  }

  @override
  bool shouldRepaint(covariant TrackInsetPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.strokeColor != strokeColor ||
      oldDelegate.startColor != startColor ||
      oldDelegate.endColor != endColor;
}
