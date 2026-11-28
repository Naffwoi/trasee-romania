import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Official Salvamont paper-style map viewer with pinch-zoom (S08 Harta oficială).
class OfficialMapScreen extends StatefulWidget {
  const OfficialMapScreen({super.key});

  @override
  State<OfficialMapScreen> createState() => _OfficialMapScreenState();
}

class _OfficialMapScreenState extends State<OfficialMapScreen> {
  final TransformationController _controller = TransformationController();
  bool _showBottomCard = true;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.canvas,
      body: Stack(
        children: [
          Positioned.fill(
            child: InteractiveViewer(
              transformationController: _controller,
              minScale: 1.0,
              maxScale: 4.0,
              child: CustomPaint(
                painter: _TopoMapPainter(
                  ink: tokens.inkPrimary,
                  contour: tokens.hairlineBorder,
                  accent: tokens.actionPrimary,
                  red: HiikoTokens.sos,
                  blue: HiikoTokens.info,
                  yellow: HiikoTokens.warning,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _MapCircleButton(
                        icon: Icons.chevron_left_rounded,
                        onTap: () => context.canPop()
                            ? context.pop()
                            : context.go('/map'),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.surfaceCard,
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: tokens.inkPrimary.withValues(alpha: 0.08),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: Text(
                          l10n.vf45_official_map_title,
                          style: TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            color: tokens.inkPrimary,
                          ),
                        ),
                      ),
                      const Spacer(),
                      _MapCircleButton(
                        icon: Icons.near_me_rounded,
                        iconColor: tokens.actionPrimary,
                        onTap: () => _controller.value = Matrix4.identity(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: tokens.hairlineBorder),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _LegendItem(
                          color: HiikoTokens.sos,
                          label: l10n.vf45_official_map_red_stripe,
                        ),
                        const SizedBox(height: 4),
                        _LegendItem(
                          color: HiikoTokens.info,
                          label: l10n.vf45_official_map_blue_cross,
                        ),
                        const SizedBox(height: 4),
                        _LegendItem(
                          color: HiikoTokens.warning,
                          label: l10n.vf45_official_map_yellow_triangle,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_showBottomCard)
            Align(
              alignment: Alignment.bottomCenter,
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: tokens.inkPrimary.withValues(alpha: 0.88),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.open_in_full_rounded,
                              size: 14,
                              color: tokens.surfaceCard,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              l10n.vf45_official_map_pinch_hint,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: tokens.surfaceCard,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: tokens.surfaceCard,
                          borderRadius: BorderRadius.circular(20),
                          boxShadow: [
                            BoxShadow(
                              color: tokens.inkPrimary.withValues(alpha: 0.1),
                              blurRadius: 14,
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            Icon(
                              Icons.map_outlined,
                              color: tokens.actionPrimary,
                              size: 24,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    l10n.vf45_official_map_caption,
                                    style: TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w800,
                                      color: tokens.inkPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    l10n.vf45_official_map_offline_note,
                                    style: TextStyle(
                                      fontFamily: HiikoTokens.fontFamily,
                                      fontSize: 12,
                                      color: tokens.inkSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              icon: Icon(Icons.close_rounded, color: tokens.inkPrimary),
                              onPressed: () =>
                                  setState(() => _showBottomCard = false),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MapCircleButton extends StatelessWidget {
  const _MapCircleButton({
    required this.icon,
    required this.onTap,
    this.iconColor,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Material(
      color: tokens.surfaceCard,
      shape: const CircleBorder(),
      elevation: 2,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, color: iconColor ?? tokens.inkPrimary, size: 22),
        ),
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(2),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          label,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: tokens.inkPrimary,
          ),
        ),
      ],
    );
  }
}

class _TopoMapPainter extends CustomPainter {
  const _TopoMapPainter({
    required this.ink,
    required this.contour,
    required this.accent,
    required this.red,
    required this.blue,
    required this.yellow,
  });

  final Color ink;
  final Color contour;
  final Color accent;
  final Color red;
  final Color blue;
  final Color yellow;

  @override
  void paint(Canvas canvas, Size size) {
    final contourPaint = Paint()
      ..color = contour
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    final peakCenter = Offset(size.width * 0.62, size.height * 0.28);
    for (var i = 1; i <= 8; i++) {
      canvas.drawOval(
        Rect.fromCenter(
          center: peakCenter,
          width: i * 48.0,
          height: i * 68.0,
        ),
        contourPaint,
      );
    }

    final trailPaint = Paint()
      ..color = ink.withValues(alpha: 0.65)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.0;

    canvas.drawLine(
      peakCenter,
      Offset(size.width * 0.5, size.height * 0.66),
      trailPaint,
    );
    canvas.drawLine(
      peakCenter,
      Offset(size.width * 0.9, size.height * 0.78),
      trailPaint,
    );

    canvas.drawCircle(
      Offset(size.width * 0.72, size.height * 0.42),
      9,
      Paint()..color = accent,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
