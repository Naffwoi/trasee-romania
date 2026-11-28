import 'package:flutter/material.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Square-ish rounded style tile with centered label underneath, matching
/// the B04 Straturi canvas (`Topo` · `Satelit` · `Teren 3D`).
class BaseMapStyleCard extends StatelessWidget {
  const BaseMapStyleCard({
    super.key,
    required this.styleKey,
    required this.label,
    required this.selected,
    required this.isDark,
    required this.onTap,
    this.badgeText,
  });

  final String styleKey;
  final String label;
  final bool selected;
  final bool isDark;
  final VoidCallback onTap;
  final String? badgeText;

  @override
  Widget build(BuildContext context) {
    final borderColor = selected
        ? (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest)
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);
    final labelColor = selected
        ? (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest)
        : (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);

    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                height: 82,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: borderColor,
                    width: selected ? 2 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    CustomPaint(
                      painter: BaseStylePreviewPainter(styleKey: styleKey),
                    ),
                    if (badgeText != null)
                      Positioned(
                        top: 7,
                        left: 7,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.94),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: Text(
                            badgeText!,
                            style: const TextStyle(
                              color: HiikoTokens.ink,
                              fontSize: 11,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                        ),
                      ),
                    if (selected)
                      Positioned(
                        top: 7,
                        right: 7,
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: isDark
                                ? HiikoTokens.darkPrimary
                                : HiikoTokens.forest,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.check,
                            size: 14,
                            color: isDark
                                ? HiikoTokens.darkOnPrimary
                                : Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: labelColor,
                  height: 1.15,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Vector thumbnail painter for [BaseMapStyleCard].
class BaseStylePreviewPainter extends CustomPainter {
  const BaseStylePreviewPainter({required this.styleKey});

  final String styleKey;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    switch (styleKey) {
      case 'esri_satellite':
        canvas.drawRect(rect, Paint()..color = const Color(0xFF283A35));
        canvas.drawRect(
          Rect.fromLTWH(0, 0, size.width, size.height * 0.44),
          Paint()..color = const Color(0xFFDCE2DF),
        );
        final mountain = Path()
          ..moveTo(0, size.height * 0.56)
          ..lineTo(size.width * 0.34, size.height * 0.36)
          ..lineTo(size.width * 0.66, size.height * 0.46)
          ..lineTo(size.width, size.height * 0.30)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(mountain, Paint()..color = const Color(0xFF47574D));
      case 'terrain_3d':
        canvas.drawRect(rect, Paint()..color = const Color(0xFFE0EBE4));
        final backPeak = Path()
          ..moveTo(size.width * 0.25, size.height)
          ..lineTo(size.width * 0.58, size.height * 0.14)
          ..lineTo(size.width * 0.96, size.height)
          ..close();
        canvas.drawPath(backPeak, Paint()..color = const Color(0xFFC1D4C8));
        final frontPeak = Path()
          ..moveTo(0, size.height)
          ..lineTo(size.width * 0.32, size.height * 0.34)
          ..lineTo(size.width * 0.64, size.height)
          ..close();
        canvas.drawPath(frontPeak, Paint()..color = const Color(0xFFACC6B6));
        final ridge = Path()
          ..moveTo(0, size.height * 0.85)
          ..quadraticBezierTo(
            size.width * 0.5,
            size.height * 0.68,
            size.width,
            size.height * 0.84,
          )
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(ridge, Paint()..color = const Color(0xFF7CA48E));
      case 'sentinel2_cloudless':
        canvas.drawRect(rect, Paint()..color = const Color(0xFF25443A));
        canvas.drawRect(
          Rect.fromLTWH(0, size.height * 0.45, size.width, size.height * 0.55),
          Paint()..color = const Color(0xFF335C4F),
        );
        final ridge = Path()
          ..moveTo(0, size.height * 0.7)
          ..lineTo(size.width * 0.35, size.height * 0.25)
          ..lineTo(size.width * 0.68, size.height * 0.52)
          ..lineTo(size.width, size.height * 0.18)
          ..lineTo(size.width, size.height)
          ..lineTo(0, size.height)
          ..close();
        canvas.drawPath(ridge, Paint()..color = const Color(0xFF427364));
      default:
        // Topo / Vector default preview matching B04Straturi_canvas Topo tile
        canvas.drawRect(rect, Paint()..color = const Color(0xFFE4EEE7));
        final contourPaint = Paint()
          ..color = const Color(0xFFB5CABE)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2;
        for (var i = 1; i <= 4; i++) {
          final y = size.height * (i / 5);
          final p = Path()
            ..moveTo(0, y)
            ..quadraticBezierTo(
              size.width * 0.35,
              y - 9,
              size.width * 0.68,
              y + 5,
            )
            ..quadraticBezierTo(size.width * 0.86, y + 10, size.width, y - 4);
          canvas.drawPath(p, contourPaint);
        }
        final routePath = Path()
          ..moveTo(size.width * 0.12, size.height * 0.84)
          ..quadraticBezierTo(
            size.width * 0.45,
            size.height * 0.46,
            size.width * 0.88,
            size.height * 0.22,
          );
        canvas.drawPath(
          routePath,
          Paint()
            ..color = Colors.white.withValues(alpha: 0.85)
            ..style = PaintingStyle.stroke
            ..strokeWidth = 4.2
            ..strokeCap = StrokeCap.round,
        );
        canvas.drawPath(
          routePath,
          Paint()
            ..color = HiikoTokens.forest
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.4
            ..strokeCap = StrokeCap.round,
        );
    }
  }

  @override
  bool shouldRepaint(covariant BaseStylePreviewPainter oldDelegate) =>
      oldDelegate.styleKey != styleKey;
}
