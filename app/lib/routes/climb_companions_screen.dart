import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Climb companions & monthly leaderboard screen (S09 Cu cine ai urcat).
class ClimbCompanionsScreen extends StatefulWidget {
  const ClimbCompanionsScreen({super.key});

  @override
  State<ClimbCompanionsScreen> createState() => _ClimbCompanionsScreenState();
}

class _ClimbCompanionsScreenState extends State<ClimbCompanionsScreen> {
  int _selectedTab = 0;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tokens = OutdoorTokens.of(context);

    final tabs = [
      l10n.vf45_companions_tab_ascent,
      l10n.vf45_companions_tab_time,
      l10n.vf45_companions_tab_peaks,
    ];

    const entries = [
      ('M', 'Mihai', '↑ 3 240 m', 1.0),
      ('A', 'Ana', '↑ 2 980 m', 0.92),
      ('R', 'Radu', '↑ 1 870 m', 0.58),
    ];

    return Scaffold(
      backgroundColor: tokens.surfaceElevated,
      body: Stack(
        children: [
          Positioned.fill(
            bottom: 430,
            child: CustomPaint(
              painter: _RoutePreviewPainter(
                accent: tokens.actionPrimary,
                ink: tokens.inkPrimary,
                surface: tokens.surfaceCard,
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              margin: const EdgeInsets.fromLTRB(8, 0, 8, 8),
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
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
                        _CircleBtn(
                          icon: Icons.close_rounded,
                          onTap: () => context.canPop()
                              ? context.pop()
                              : context.go('/journal'),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                l10n.vf45_companions_title,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Vf. Omu pe Valea Cerbului · azi',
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
                          icon: Icons.ios_share_rounded,
                          onTap: () {},
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          _CompanionAction(
                            icon: Icons.sell_outlined,
                            label: l10n.vf45_companions_tag,
                            filled: true,
                          ),
                          _CompanionAction(
                            icon: Icons.person_add_outlined,
                            label: l10n.vf45_companions_invite,
                            filled: false,
                          ),
                          const _FriendBadge(initial: 'A', name: 'Ana'),
                          const _FriendBadge(initial: 'M', name: 'Mihai'),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: tokens.canvas,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: tokens.hairlineBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                l10n.vf45_companions_how_did,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w800,
                                  color: tokens.inkPrimary,
                                ),
                              ),
                              Text(
                                l10n.vf45_companions_this_month,
                                style: TextStyle(
                                  fontFamily: HiikoTokens.fontFamily,
                                  fontSize: 12,
                                  color: tokens.inkSecondary,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(3),
                            decoration: BoxDecoration(
                              color: tokens.surfaceCard,
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: tokens.hairlineBorder),
                            ),
                            child: Row(
                              children: [
                                for (var i = 0; i < tabs.length; i++)
                                  Expanded(
                                    child: GestureDetector(
                                      onTap: () =>
                                          setState(() => _selectedTab = i),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          vertical: 7,
                                        ),
                                        decoration: BoxDecoration(
                                          color: _selectedTab == i
                                              ? tokens.surfaceElevated
                                              : Colors.transparent,
                                          borderRadius:
                                              BorderRadius.circular(16),
                                        ),
                                        child: Text(
                                          tabs[i],
                                          textAlign: TextAlign.center,
                                          style: TextStyle(
                                            fontFamily: HiikoTokens.fontFamily,
                                            fontSize: 12,
                                            fontWeight: _selectedTab == i
                                                ? FontWeight.w800
                                                : FontWeight.w600,
                                            color: tokens.inkPrimary,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                          for (var i = 0; i < entries.length; i++) ...[
                            _RankRow(
                              rank: i + 1,
                              initial: entries[i].$1,
                              name: entries[i].$2,
                              metric: entries[i].$3,
                              progress: entries[i].$4,
                            ),
                            const SizedBox(height: 8),
                          ],
                          TextButton.icon(
                            onPressed: () => context.push('/journal/compare'),
                            icon: Icon(
                              Icons.bar_chart_rounded,
                              size: 18,
                              color: tokens.actionPrimary,
                            ),
                            label: Text(
                              l10n.vf45_companions_compare,
                              style: TextStyle(
                                fontFamily: HiikoTokens.fontFamily,
                                fontWeight: FontWeight.w700,
                                color: tokens.actionPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: tokens.actionPrimary,
                          foregroundColor: tokens.onActionPrimary,
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () => context.canPop()
                            ? context.pop()
                            : context.go('/journal'),
                        child: Text(
                          l10n.vf45_companions_done,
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

class _CompanionAction extends StatelessWidget {
  const _CompanionAction({
    required this.icon,
    required this.label,
    required this.filled,
  });

  final IconData icon;
  final String label;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Column(
      children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(
            color: filled ? tokens.actionPrimary : tokens.surfaceCard,
            shape: BoxShape.circle,
            border: filled ? null : Border.all(color: tokens.actionPrimary),
          ),
          child: Icon(
            icon,
            size: 20,
            color: filled ? tokens.onActionPrimary : tokens.actionPrimary,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          style: TextStyle(
            fontFamily: HiikoTokens.fontFamily,
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: tokens.actionPrimary,
          ),
        ),
      ],
    );
  }
}

class _FriendBadge extends StatelessWidget {
  const _FriendBadge({required this.initial, required this.name});

  final String initial;
  final String name;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Column(
      children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: tokens.actionPrimary,
          child: Text(
            initial,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontWeight: FontWeight.w800,
              color: tokens.onActionPrimary,
            ),
          ),
        ),
        const SizedBox(height: 4),
        Text(
          name,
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

class _RankRow extends StatelessWidget {
  const _RankRow({
    required this.rank,
    required this.initial,
    required this.name,
    required this.metric,
    required this.progress,
  });

  final int rank;
  final String initial;
  final String name;
  final String metric;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Row(
      children: [
        SizedBox(
          width: 18,
          child: Text(
            '$rank',
            style: HiikoTokens.numbers.copyWith(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: tokens.inkSecondary,
            ),
          ),
        ),
        CircleAvatar(
          radius: 14,
          backgroundColor: tokens.inkPrimary,
          child: Text(
            initial,
            style: TextStyle(
              fontFamily: HiikoTokens.fontFamily,
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: tokens.surfaceCard,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  Text(
                    metric,
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                      color: tokens.inkPrimary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 4,
                  backgroundColor: tokens.hairlineBorder,
                  color: tokens.actionPrimary,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _RoutePreviewPainter extends CustomPainter {
  const _RoutePreviewPainter({
    required this.accent,
    required this.ink,
    required this.surface,
  });

  final Color accent;
  final Color ink;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..moveTo(size.width * 0.1, size.height * 0.78)
      ..quadraticBezierTo(
        size.width * 0.65,
        size.height * 0.25,
        size.width * 0.9,
        size.height * 0.72,
      );
    canvas.drawPath(
      path,
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4.5
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
