import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// Glass-styled floating surface for controls drawn over MapLibre.
///
/// Android + MapLibre hybrid composition rule: NEVER mount a [BackdropFilter]
/// over the map on Android. Blur is enabled only on [TargetPlatform.iOS];
/// Android and other platforms use a 0.90-alpha tinted fill with a soft shadow.
class GlassMapSurface extends StatelessWidget {
  const GlassMapSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.pressed = false,
    this.activeColor = HiikoTokens.forest,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final bool pressed;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final useBlur = theme.platform == TargetPlatform.iOS && !pressed;

    final Color fillColor;
    if (pressed) {
      fillColor = activeColor;
    } else if (useBlur) {
      fillColor = isDark
          ? HiikoTokens.darkSurface.withValues(alpha: 0.80)
          : Colors.white.withValues(alpha: 0.82);
    } else {
      fillColor = isDark
          ? HiikoTokens.darkSurface.withValues(alpha: 0.90)
          : Colors.white.withValues(alpha: 0.90);
    }

    final borderColor = pressed
        ? activeColor
        : (isDark ? HiikoTokens.darkBorder : HiikoTokens.border);

    final shadows = <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.14),
        blurRadius: 12,
        offset: const Offset(0, 3),
      ),
    ];

    if (useBlur) {
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: borderRadius,
          boxShadow: shadows,
        ),
        child: ClipRRect(
          borderRadius: borderRadius,
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: fillColor,
                borderRadius: borderRadius,
                border: Border.all(color: borderColor, width: 1),
              ),
              child: child,
            ),
          ),
        ),
      );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: borderRadius,
        border: Border.all(color: borderColor, width: 1),
        boxShadow: shadows,
      ),
      child: ClipRRect(borderRadius: borderRadius, child: child),
    );
  }
}

/// Accessible (`>= 48x48` dp, localized [tooltip]) floating glass button for
/// controls positioned over the map.
class GlassMapButton extends StatelessWidget {
  const GlassMapButton({
    super.key,
    required this.tooltip,
    required this.onPressed,
    required this.child,
    this.semanticsLabel,
    this.pressed = false,
    this.circular = false,
    this.size = 48.0,
    this.activeColor = HiikoTokens.forest,
  }) : assert(size >= 48.0, 'GlassMapButton tap target must be >= 48 dp');

  final String tooltip;
  final String? semanticsLabel;
  final VoidCallback? onPressed;
  final Widget child;
  final bool pressed;
  final bool circular;
  final double size;
  final Color activeColor;

  @override
  Widget build(BuildContext context) {
    final radius = circular
        ? BorderRadius.circular(size / 2)
        : BorderRadius.circular(14);

    return Tooltip(
      message: tooltip,
      excludeFromSemantics: true,
      child: Semantics(
        button: true,
        enabled: onPressed != null,
        toggled: pressed ? true : null,
        label: semanticsLabel ?? tooltip,
        excludeSemantics: true,
        child: GlassMapSurface(
          borderRadius: radius,
          pressed: pressed,
          activeColor: activeColor,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: radius,
              onTap: onPressed,
              child: SizedBox(
                width: size,
                height: size,
                child: Center(child: child),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
