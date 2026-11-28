import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Nearby friends radar and privacy screen (S04 Prieteni aproape).
class NearbyFriendsScreen extends StatefulWidget {
  const NearbyFriendsScreen({super.key});

  @override
  State<NearbyFriendsScreen> createState() => _NearbyFriendsScreenState();
}

class _NearbyFriendsScreenState extends State<NearbyFriendsScreen> {
  bool _shareWithNearby = true;
  bool _watchRecord = false;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);

    return Scaffold(
      backgroundColor: tokens.surfaceElevated,
      body: Stack(
        children: [
          Positioned.fill(
            bottom: 360,
            child: CustomPaint(
              painter: _NearbyMapPainter(
                accent: tokens.actionPrimary,
                surface: tokens.surfaceCard,
                ink: tokens.inkPrimary,
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: tokens.inkPrimary.withValues(alpha: 0.08),
                    blurRadius: 18,
                    offset: const Offset(0, -4),
                  ),
                ],
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        _RoundIconBtn(
                          icon: Icons.close_rounded,
                          onTap: () => context.canPop()
                              ? context.pop()
                              : context.go('/map'),
                        ),
                        Expanded(
                          child: Text(
                            l10n.vf45_nearby_friends_title,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              color: tokens.inkPrimary,
                            ),
                          ),
                        ),
                        _RoundIconBtn(
                          icon: Icons.more_horiz_rounded,
                          onTap: () {},
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          children: [
                          SizedBox(
                            height: 150,
                            width: double.infinity,
                            child: CustomPaint(
                              painter: _RadarPainter(
                                accent: tokens.actionPrimary,
                                border: tokens.hairlineBorder,
                                ink: tokens.inkPrimary,
                                surface: tokens.surfaceCard,
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            l10n.vf45_nearby_friends_count(3),
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.surfaceCard,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Material(
                        color: Colors.transparent,
                        child: Column(
                          children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            secondary: Icon(
                              Icons.person_outline_rounded,
                              color: tokens.actionPrimary,
                            ),
                            title: Text(
                              l10n.vf45_nearby_show_me,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            subtitle: Text(
                              l10n.vf45_nearby_show_me_sub,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 12,
                                color: tokens.inkSecondary,
                              ),
                            ),
                            value: _shareWithNearby,
                            activeTrackColor: tokens.actionPrimary,
                            onChanged: (v) =>
                                setState(() => _shareWithNearby = v),
                          ),
                          Divider(height: 1, color: tokens.hairlineBorder),
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            secondary: Icon(
                              Icons.watch_outlined,
                              color: tokens.actionPrimary,
                            ),
                            title: Text(
                              l10n.vf45_nearby_watch_record,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            value: _watchRecord,
                            activeTrackColor: tokens.actionPrimary,
                            onChanged: (v) => setState(() => _watchRecord = v),
                          ),
                        ],
                      ),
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

class _RoundIconBtn extends StatelessWidget {
  const _RoundIconBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Material(
      color: tokens.surfaceCard,
      shape: CircleBorder(side: BorderSide(color: tokens.hairlineBorder)),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 36,
          height: 36,
          child: Icon(icon, size: 18, color: tokens.inkPrimary),
        ),
      ),
    );
  }
}

class _NearbyMapPainter extends CustomPainter {
  const _NearbyMapPainter({
    required this.accent,
    required this.surface,
    required this.ink,
  });

  final Color accent;
  final Color surface;
  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.08, size.height * 0.92)
      ..quadraticBezierTo(
        size.width * 0.45,
        size.height * 0.65,
        size.width * 0.9,
        size.height * 0.3,
      );
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
    final center = Offset(size.width * 0.5, size.height * 0.6);
    canvas.drawCircle(center, 16, Paint()..color = accent.withValues(alpha: 0.2));
    canvas.drawCircle(center, 8, Paint()..color = surface);
    canvas.drawCircle(center, 5, Paint()..color = accent);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _RadarPainter extends CustomPainter {
  const _RadarPainter({
    required this.accent,
    required this.border,
    required this.ink,
    required this.surface,
  });

  final Color accent;
  final Color border;
  final Color ink;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final origin = Offset(size.width / 2, size.height - 14);
    final radii = [42.0, 82.0, 122.0];
    final arcPaint = Paint()
      ..color = border
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    for (final r in radii) {
      canvas.drawArc(
        Rect.fromCircle(center: origin, radius: r),
        math.pi,
        math.pi,
        false,
        arcPaint,
      );
    }

    canvas.drawCircle(origin, 14, Paint()..color = accent.withValues(alpha: 0.2));
    canvas.drawCircle(origin, 7, Paint()..color = surface);
    canvas.drawCircle(origin, 4.5, Paint()..color = accent);

    _drawFriend(canvas, Offset(origin.dx - 24, origin.dy - 36), 'A', accent);
    _drawFriend(canvas, Offset(origin.dx + 64, origin.dy - 48), 'M', ink);
    _drawFriend(
      canvas,
      Offset(origin.dx - 102, origin.dy - 68),
      'R',
      accent.withValues(alpha: 0.85),
    );
  }

  void _drawFriend(Canvas canvas, Offset pos, String letter, Color bg) {
    canvas.drawCircle(pos, 15, Paint()..color = surface);
    canvas.drawCircle(pos, 13, Paint()..color = bg);
    final tp = TextPainter(
      text: TextSpan(
        text: letter,
        style: TextStyle(
          fontFamily: HiikoTokens.fontFamily,
          fontSize: 12,
          fontWeight: FontWeight.w800,
          color: surface,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
