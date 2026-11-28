import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

class _SlopeInfo {
  const _SlopeInfo({
    required this.name,
    required this.difficulty,
    required this.color,
    required this.lengthM,
    required this.dropM,
    required this.startM,
  });

  final String name;
  final String difficulty;
  final Color color;
  final String lengthM;
  final String dropM;
  final String startM;
}

/// Ski slopes map & detail sheet (I07 Pârtii).
class SkiSlopesScreen extends StatefulWidget {
  const SkiSlopesScreen({super.key});

  @override
  State<SkiSlopesScreen> createState() => _SkiSlopesScreenState();
}

class _SkiSlopesScreenState extends State<SkiSlopesScreen> {
  int _selectedIndex = 0;

  static const _slopes = [
    _SlopeInfo(
      name: 'Lupului',
      difficulty: 'Pârtie roșie · grea',
      color: HiikoTokens.sos,
      lengthM: '2 860 m',
      dropM: '750 m',
      startM: '1 690 m',
    ),
    _SlopeInfo(
      name: 'Sulinar',
      difficulty: 'Pârtie neagră · foarte grea',
      color: HiikoTokens.ink,
      lengthM: '2 450 m',
      dropM: '735 m',
      startM: '1 690 m',
    ),
    _SlopeInfo(
      name: 'Drumul Roșu',
      difficulty: 'Pârtie albastră · ușoară',
      color: HiikoTokens.info,
      lengthM: '4 750 m',
      dropM: '780 m',
      startM: '1 799 m',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);
    final selected = _slopes[_selectedIndex];

    return Scaffold(
      backgroundColor: tokens.surfaceElevated,
      body: Stack(
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _SlopesMapPainter(
                green: HiikoTokens.safe,
                blue: HiikoTokens.info,
                red: HiikoTokens.sos,
                black: HiikoTokens.ink,
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Column(
                children: [
                  Row(
                    children: [
                      _CircleBtn(
                        icon: Icons.chevron_left_rounded,
                        onTap: () => context.canPop()
                            ? context.pop()
                            : context.go('/map'),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          decoration: BoxDecoration(
                            color: tokens.surfaceCard,
                            borderRadius: BorderRadius.circular(24),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Poiana Brașov',
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              Text(
                                l10n.vf45_slopes_subtitle,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 11,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      _CircleBtn(
                        icon: Icons.layers_outlined,
                        onTap: () => setState(
                          () => _selectedIndex =
                              (_selectedIndex + 1) % _slopes.length,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: tokens.surfaceCard.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceAround,
                          children: [
                            _ColorDot(
                              color: HiikoTokens.safe,
                              label: l10n.vf45_slopes_green,
                            ),
                            _ColorDot(
                              color: HiikoTokens.info,
                              label: l10n.vf45_slopes_blue,
                            ),
                            _ColorDot(
                              color: HiikoTokens.sos,
                              label: l10n.vf45_slopes_red,
                            ),
                            _ColorDot(
                              color: HiikoTokens.ink,
                              label: l10n.vf45_slopes_black,
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '---- ${l10n.vf45_slopes_lifts}',
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: tokens.inkPrimary,
                              ),
                            ),
                            Text(
                              l10n.vf45_slopes_no_live,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontSize: 11,
                                color: tokens.inkSecondary,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
              decoration: BoxDecoration(
                color: tokens.surfaceCard,
                borderRadius: BorderRadius.circular(24),
                boxShadow: [
                  BoxShadow(
                    color: tokens.inkPrimary.withValues(alpha: 0.1),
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
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: selected.color,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.downhill_skiing_rounded,
                            color: tokens.surfaceCard,
                            size: 20,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                selected.name,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              Text(
                                selected.difficulty,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 12,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                        _CircleBtn(
                          icon: Icons.close_rounded,
                          onTap: () => context.canPop()
                              ? context.pop()
                              : context.go('/map'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Row(
                        children: [
                          _SlopeStat(
                            value: selected.lengthM,
                            label: l10n.vf45_slopes_length,
                          ),
                          _SlopeStat(
                            value: selected.dropM,
                            label: l10n.vf45_slopes_drop,
                          ),
                          _SlopeStat(
                            value: selected.startM,
                            label: l10n.vf45_slopes_start,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Icon(
                          Icons.info_outline_rounded,
                          size: 16,
                          color: tokens.inkSecondary,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            l10n.vf45_slopes_open_note,
                            style: TextStyle(
                              fontFamily: HiikoTokens.fontFamily,
                              fontSize: 12,
                              color: tokens.inkSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.actionPrimary,
                          foregroundColor: tokens.onActionPrimary,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go('/map'),
                        icon: const Icon(Icons.near_me_rounded, size: 18),
                        label: Text(
                          l10n.vf45_slopes_navigate,
                          style: const TextStyle(
                            fontFamily: HiikoTokens.fontFamily,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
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

class _CircleBtn extends StatelessWidget {
  const _CircleBtn({required this.icon, required this.onTap});

  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Material(
      color: tokens.surfaceCard,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: 40,
          height: 40,
          child: Icon(icon, size: 20, color: tokens.inkPrimary),
        ),
      ),
    );
  }
}

class _ColorDot extends StatelessWidget {
  const _ColorDot({required this.color, required this.label});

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
          height: 5,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: tokens.inkPrimary,
          ),
        ),
      ],
    );
  }
}

class _SlopeStat extends StatelessWidget {
  const _SlopeStat({required this.value, required this.label});

  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            value,
            style: HiikoTokens.numbers.copyWith(
              fontSize: 16,
              fontWeight: FontWeight.w800,
              color: tokens.inkPrimary,
            ),
          ),
          Text(
            label,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 11,
              color: tokens.inkSecondary,
            ),
          ),
        ],
      ),
    );
  }
}

class _SlopesMapPainter extends CustomPainter {
  const _SlopesMapPainter({
    required this.green,
    required this.blue,
    required this.red,
    required this.black,
  });

  final Color green;
  final Color blue;
  final Color red;
  final Color black;

  @override
  void paint(Canvas canvas, Size size) {
    void drawSlope(Color color, double startX, double ctrlX, double endX) {
      final path = Path()
        ..moveTo(size.width * startX, size.height * 0.30)
        ..quadraticBezierTo(
          size.width * ctrlX,
          size.height * 0.50,
          size.width * endX,
          size.height * 0.68,
        );
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4.5
          ..strokeCap = StrokeCap.round,
      );
    }

    drawSlope(red, 0.44, 0.24, 0.31);
    drawSlope(black, 0.50, 0.40, 0.43);
    drawSlope(blue, 0.55, 0.68, 0.67);
    drawSlope(green, 0.77, 0.84, 0.87);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
