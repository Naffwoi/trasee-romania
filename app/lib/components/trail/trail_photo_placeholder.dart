import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Shown instead of a photo when a trail has no real photo: a soft topographic
/// relief illustration in mint/forest with the continuous-line hiiko mountain
/// mark at 24% opacity.
class TrailPhotoPlaceholder extends StatelessWidget {
  final double logoFraction;

  const TrailPhotoPlaceholder({super.key, this.logoFraction = 0.42});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return ExcludeSemantics(
      child: CustomPaint(
        painter: _TopographicPlaceholderPainter(
          isDark: isDark,
          logoFraction: logoFraction,
        ),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _TopographicPlaceholderPainter extends CustomPainter {
  const _TopographicPlaceholderPainter({
    required this.isDark,
    required this.logoFraction,
  });

  final bool isDark;
  final double logoFraction;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (w <= 0 || h <= 0) return;

    final rect = Offset.zero & size;
    final bgTop = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint;
    final bgBottom = isDark ? HiikoTokens.darkSurface : HiikoTokens.sage;
    final accent = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;

    final bgPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [bgTop, bgBottom],
      ).createShader(rect);
    canvas.drawRect(rect, bgPaint);

    // Subtle soft relief mountain ridges in the background.
    final ridgeBack = Path()
      ..moveTo(0, h * 0.78)
      ..quadraticBezierTo(w * 0.22, h * 0.48, w * 0.46, h * 0.64)
      ..quadraticBezierTo(w * 0.72, h * 0.40, w, h * 0.62)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      ridgeBack,
      Paint()..color = accent.withValues(alpha: isDark ? 0.10 : 0.07),
    );

    final ridgeFront = Path()
      ..moveTo(0, h * 0.86)
      ..quadraticBezierTo(w * 0.30, h * 0.62, w * 0.58, h * 0.76)
      ..quadraticBezierTo(w * 0.82, h * 0.58, w, h * 0.74)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(
      ridgeFront,
      Paint()..color = accent.withValues(alpha: isDark ? 0.14 : 0.10),
    );

    // Subtle topographic contour lines.
    final contourPaint = Paint()
      ..color = accent.withValues(alpha: isDark ? 0.14 : 0.10)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.1;
    for (final factor in const [0.34, 0.48, 0.62]) {
      final path = Path()
        ..moveTo(-w * 0.05, h * factor)
        ..cubicTo(
          w * 0.28,
          h * (factor - 0.10),
          w * 0.62,
          h * (factor + 0.08),
          w * 1.05,
          h * (factor - 0.04),
        );
      canvas.drawPath(path, contourPaint);
    }

    // Centered continuous-line hiiko mountain mark at ~24% opacity.
    final shorter = math.min(w, h);
    final markSize = shorter * logoFraction;
    final scale = markSize / 100.0;
    final ox = (w - markSize) / 2;
    final oy = (h - markSize) / 2;

    final markPath = Path()
      ..moveTo(ox + 18 * scale, oy + 64 * scale)
      ..lineTo(ox + 36 * scale, oy + 40 * scale)
      ..quadraticBezierTo(
        ox + 38 * scale,
        oy + 37.5 * scale,
        ox + 40 * scale,
        oy + 40 * scale,
      )
      ..lineTo(ox + 50 * scale, oy + 53 * scale)
      ..lineTo(ox + 60 * scale, oy + 38 * scale)
      ..quadraticBezierTo(
        ox + 62 * scale,
        oy + 35.5 * scale,
        ox + 64 * scale,
        oy + 38 * scale,
      )
      ..lineTo(ox + 82 * scale, oy + 64 * scale);

    final markPaint = Paint()
      ..color = accent.withValues(alpha: 0.24)
      ..style = PaintingStyle.stroke
      ..strokeWidth = math.max(2.5, 4.5 * scale)
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(markPath, markPaint);
  }

  @override
  bool shouldRepaint(covariant _TopographicPlaceholderPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.logoFraction != logoFraction;
}

/// True when [name] is empty or the server-generated route placeholder, i.e.
/// the trail has no real photo.
bool isPlaceholderPhotoName(String? name) {
  if (name == null) return true;
  final trimmed = name.trim();
  if (trimmed.isEmpty) return true;
  return trimmed.contains('wanderer_route_placeholder');
}
