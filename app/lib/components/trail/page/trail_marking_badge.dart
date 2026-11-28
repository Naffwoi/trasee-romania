import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/trail/trail_marking.dart';

class TrailMarkingBadge extends StatelessWidget {
  const TrailMarkingBadge({
    super.key,
    required this.marking,
    this.size = 20,
  });

  final TrailMarking marking;
  final double size;

  static Color resolveSymbolColor(TrailMarkingColor color) {
    return switch (color) {
      TrailMarkingColor.red => const Color(0xFFDC2626),
      TrailMarkingColor.yellow => const Color(0xFFEAB308),
      TrailMarkingColor.blue => const Color(0xFF2563EB),
      TrailMarkingColor.green => const Color(0xFF16A34A),
      TrailMarkingColor.black => const Color(0xFF18181B),
      TrailMarkingColor.orange => const Color(0xFFEA580C),
      TrailMarkingColor.white => Colors.white,
    };
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: TrailMarkingBadgePainter(marking: marking),
      ),
    );
  }
}

class TrailMarkingBadgePainter extends CustomPainter {
  const TrailMarkingBadgePainter({required this.marking});

  final TrailMarking marking;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = RRect.fromRectAndRadius(
      rect.deflate(0.5),
      Radius.circular(size.shortestSide * 0.2),
    );

    final bgColor = marking.color == TrailMarkingColor.white
        ? HiikoTokens.ink
        : Colors.white;
    final bgPaint = Paint()
      ..color = bgColor
      ..style = PaintingStyle.fill;
    canvas.drawRRect(rrect, bgPaint);

    final borderPaint = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(rrect, borderPaint);

    final symbolPaint = Paint()
      ..color = TrailMarkingBadge.resolveSymbolColor(marking.color)
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    final w = size.width;
    final h = size.height;

    switch (marking.shape) {
      case TrailMarkingShape.band:
        final bandW = w * 0.34;
        final insetY = h * 0.14;
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH((w - bandW) / 2, insetY, bandW, h - 2 * insetY),
            const Radius.circular(1.2),
          ),
          symbolPaint,
        );
      case TrailMarkingShape.cross:
        final armThickness = w * 0.26;
        final inset = w * 0.16;
        final armLen = w - 2 * inset;
        canvas.drawRect(
          Rect.fromLTWH((w - armThickness) / 2, inset, armThickness, armLen),
          symbolPaint,
        );
        canvas.drawRect(
          Rect.fromLTWH(inset, (h - armThickness) / 2, armLen, armThickness),
          symbolPaint,
        );
      case TrailMarkingShape.triangle:
        final side = math.min(w, h) * 0.68;
        final triH = side * math.sqrt(3) / 2;
        final cx = w / 2;
        final topY = (h - triH) / 2;
        final path = Path()
          ..moveTo(cx, topY)
          ..lineTo(cx + side / 2, topY + triH)
          ..lineTo(cx - side / 2, topY + triH)
          ..close();
        canvas.drawPath(path, symbolPaint);
      case TrailMarkingShape.dot:
        canvas.drawCircle(
          Offset(w / 2, h / 2),
          math.min(w, h) * 0.27,
          symbolPaint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant TrailMarkingBadgePainter oldDelegate) =>
      oldDelegate.marking != marking;
}
