import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Canvas-style page header replacing Material `AppBar` on pushed routes.
///
/// Renders a subtle canvas/surface background (`elevation: 0`), a 40 px
/// circular white/card back button (`Icons.arrow_back_rounded`), a left-aligned
/// title + optional compact subtitle, optional trailing action widgets, and an
/// optional `bottom` [PreferredSizeWidget] (e.g. a [TabBar]).
class HiikoPageHeader extends StatelessWidget implements PreferredSizeWidget {
  const HiikoPageHeader({
    super.key,
    this.title,
    this.titleText,
    this.subtitle,
    this.leading,
    this.automaticallyImplyLeading = true,
    this.onBack,
    this.backTooltip,
    this.actions,
    this.bottom,
    this.backgroundColor,
    this.showBorder = false,
  });

  /// Custom title widget. Used when [titleText] is not sufficient (for example,
  /// search fields or rich chips).
  final Widget? title;

  /// Plain string title rendered with hiiko 17 px bold display styling.
  final String? titleText;

  /// Optional second line beneath the title (for trail difficulty/distance/rating
  /// or list metadata).
  final String? subtitle;

  /// Custom leading widget. Overrides the circular back button when non-null.
  final Widget? leading;

  /// Whether to show the circular back button when [leading] is null and the
  /// navigator can pop (or [onBack] is provided).
  final bool automaticallyImplyLeading;

  /// Back button callback. Defaults to `context.pop()` / `Navigator.maybePop()`.
  final VoidCallback? onBack;

  /// Optional accessibility tooltip on the back button.
  final String? backTooltip;

  /// Trailing action widgets (e.g. [HiikoHeaderIconButton] or [IconButton]).
  final List<Widget>? actions;

  /// Optional bottom widget such as a [TabBar].
  final PreferredSizeWidget? bottom;

  /// Override background color. Defaults to theme scaffold canvas background.
  final Color? backgroundColor;

  /// Whether to draw a subtle 1 px hairline divider along the bottom edge.
  final bool showBorder;

  double get _rowHeight => subtitle != null ? 62.0 : 56.0;

  @override
  Size get preferredSize =>
      Size.fromHeight(_rowHeight + (bottom?.preferredSize.height ?? 0.0));

  void _defaultBack(BuildContext context) {
    final router = GoRouter.maybeOf(context);
    if (router != null && router.canPop()) {
      router.pop();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = backgroundColor ?? theme.scaffoldBackgroundColor;
    final fg = tokens.inkPrimary;
    final muted = tokens.inkSecondary;

    final bool canPop =
        (Navigator.maybeOf(context)?.canPop() ?? false) ||
        (GoRouter.maybeOf(context)?.canPop() ?? false);
    final bool showBack =
        leading == null && automaticallyImplyLeading && (onBack != null || canPop);

    final Widget? resolvedLeading =
        leading ??
        (showBack
            ? HiikoHeaderIconButton(
                icon: Icons.arrow_back_rounded,
                tooltip:
                    backTooltip ??
                    MaterialLocalizations.of(context).backButtonTooltip,
                onPressed: () {
                  if (onBack != null) {
                    onBack!();
                  } else {
                    _defaultBack(context);
                  }
                },
              )
            : null);

    Widget? resolvedTitle = title;
    if (resolvedTitle == null && titleText != null) {
      resolvedTitle = subtitle == null
          ? Text(
              titleText!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
                color: fg,
                letterSpacing: -0.2,
              ),
            )
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titleText!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                    height: 1.15,
                    letterSpacing: -0.2,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  subtitle!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tabularMetricStyle(
                    theme.textTheme.labelSmall ?? const TextStyle(),
                  ).copyWith(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: muted,
                    height: 1.2,
                  ),
                ),
              ],
            );
    }

    return DecoratedBox(
      decoration: BoxDecoration(
        color: bg,
        border: showBorder
            ? Border(
                bottom: BorderSide(
                  color: isDark ? HiikoTokens.darkBorder : HiikoTokens.border,
                  width: 1,
                ),
              )
            : null,
      ),
      child: SafeArea(
        bottom: false,
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(
                height: _rowHeight,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      if (resolvedLeading != null) ...[
                        resolvedLeading,
                        const SizedBox(width: 10),
                      ],
                      Expanded(
                        child: resolvedTitle ?? const SizedBox.shrink(),
                      ),
                      if (actions != null && actions!.isNotEmpty) ...[
                        const SizedBox(width: 8),
                        ...actions!,
                      ],
                    ],
                  ),
                ),
              ),
              ?bottom,
            ],
          ),
        ),
      ),
    );
  }
}

/// 40 px circular elevated white/dark button paired with a >=48 px hit area for
/// [HiikoPageHeader] back and action buttons.
class HiikoHeaderIconButton extends StatelessWidget {
  const HiikoHeaderIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.iconColor,
    this.backgroundColor,
    this.size = 40.0,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String? tooltip;
  final Color? iconColor;
  final Color? backgroundColor;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final bg = backgroundColor ?? tokens.surfaceCard;
    final fg = iconColor ?? tokens.inkPrimary;
    final border = tokens.hairlineBorder;

    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      icon: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.all(color: border, width: 1),
        ),
        child: Icon(icon, size: 20, color: fg),
      ),
    );
  }
}
