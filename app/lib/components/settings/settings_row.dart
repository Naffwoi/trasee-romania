import 'package:flutter/material.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

/// A 56px min-height tappable settings row with a 36px tinted circular icon,
/// Figtree 15/600 title, optional 13px muted subtitle, and trailing chevron.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.iconColor,
    this.iconBackgroundColor,
    this.titleColor,
  });

  final Widget icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final Color? iconColor;
  final Color? iconBackgroundColor;
  final Color? titleColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final resolvedIconColor =
        iconColor ?? (isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest);
    final resolvedBgColor =
        iconBackgroundColor ??
        (isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint);
    final resolvedTitleColor =
        titleColor ?? (isDark ? HiikoTokens.darkInk : HiikoTokens.ink);
    final subtitleColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textSecondary;
    final chevronColor = isDark
        ? HiikoTokens.darkTextSecondary
        : HiikoTokens.textMuted;

    return InkWell(
      onTap: onTap,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: resolvedBgColor,
                ),
                alignment: Alignment.center,
                child: IconTheme(
                  data: IconThemeData(size: 18, color: resolvedIconColor),
                  child: icon,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontFamily: HiikoTokens.fontFamily,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: resolvedTitleColor,
                      ),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subtitle!,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontFamily: HiikoTokens.fontFamily,
                          fontSize: 13,
                          color: subtitleColor,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              trailing ??
                  Icon(
                    Icons.chevron_right,
                    size: 20,
                    color: chevronColor,
                  ),
            ],
          ),
        ),
      ),
    );
  }
}
