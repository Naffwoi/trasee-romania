import 'package:flutter/material.dart';
import 'package:hiiko/components/community/track_inset_painter.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Right-hand vertical action rail button (`>= 48x48` hit target) for Reels.
class ReelActionButton extends StatelessWidget {
  const ReelActionButton({
    super.key,
    required this.buttonKey,
    required this.tooltip,
    required this.icon,
    required this.iconColor,
    required this.onPressed,
    this.countLabel,
    this.animateIcon = false,
  });

  final Key buttonKey;
  final String tooltip;
  final IconData icon;
  final Color iconColor;
  final VoidCallback? onPressed;
  final String? countLabel;
  final bool animateIcon;

  static const List<Shadow> _iconShadows = [
    Shadow(color: Colors.black54, blurRadius: 6, offset: Offset(0, 1)),
  ];

  @override
  Widget build(BuildContext context) {
    final iconWidget = Icon(
      icon,
      size: 28,
      color: iconColor,
      shadows: _iconShadows,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          key: buttonKey,
          tooltip: tooltip,
          constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
          padding: EdgeInsets.zero,
          onPressed: onPressed,
          icon: animateIcon
              ? AnimatedSwitcher(
                  duration: const Duration(milliseconds: 160),
                  child: KeyedSubtree(
                    key: ValueKey('${icon.codePoint}-${iconColor.toARGB32()}'),
                    child: iconWidget,
                  ),
                )
              : iconWidget,
        ),
        if (countLabel != null)
          Text(
            countLabel!,
            style: HiikoTokens.numbers.merge(
              Theme.of(context).textTheme.labelSmall?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w700,
                shadows: _iconShadows,
              ),
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
      ],
    );
  }
}

/// Forest gradient + trail silhouette fallback backdrop when a Reel has no photo.
class ReelFallbackBackdrop extends StatelessWidget {
  const ReelFallbackBackdrop({super.key, this.polyline});

  final String? polyline;

  @override
  Widget build(BuildContext context) {
    final points = decodeTrackPolylineSafely(polyline);
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            HiikoTokens.forest,
            HiikoTokens.darkSurfaceElevated,
            HiikoTokens.darkBackground,
          ],
        ),
      ),
      child: Center(
        child: points.length >= 2
            ? SizedBox(
                width: 180,
                height: 180,
                child: CustomPaint(
                  painter: TrackInsetPainter(
                    points: points,
                    strokeColor: Colors.white.withValues(alpha: 0.92),
                    startColor: HiikoTokens.mint,
                    endColor: Colors.white,
                  ),
                ),
              )
            : Icon(
                Icons.terrain_outlined,
                size: 84,
                color: HiikoTokens.mint.withValues(alpha: 0.38),
              ),
      ),
    );
  }
}
