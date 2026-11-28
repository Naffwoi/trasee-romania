import 'package:flutter/material.dart';

import '../../i18n/app_localizations.dart';
import '../../theme/hiiko_tokens.dart';

/// H03 — Alerte pe hartă selected trail card with alerts pill and active hikers.
class H03MapAlertCard extends StatelessWidget {
  const H03MapAlertCard({
    super.key,
    required this.title,
    required this.meta,
    required this.alertCount,
    required this.hikersCount,
    this.thumbnail,
    this.bookmarked = false,
    this.onBookmarkTap,
    this.onTap,
  });

  final String title;
  final String meta;
  final int alertCount;
  final int hikersCount;
  final Widget? thumbnail;
  final bool bookmarked;
  final VoidCallback? onBookmarkTap;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final sage = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textMuted;
    final border = isDark ? HiikoTokens.darkBorder : HiikoTokens.border;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerText =
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;
    final safe = isDark ? HiikoTokens.darkSafe : HiikoTokens.safe;

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: surface,
          borderRadius: BorderRadius.circular(20),
          boxShadow: [
            BoxShadow(
              color: HiikoTokens.ink.withValues(alpha: isDark ? 0.35 : 0.12),
              blurRadius: 16,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 84,
                    height: 84,
                    child: thumbnail ??
                        Container(
                          color: sage,
                          child: Icon(Icons.terrain, color: muted, size: 32),
                        ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: ink,
                                height: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: onBookmarkTap,
                            borderRadius: BorderRadius.circular(18),
                            child: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: sage,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                bookmarked
                                    ? Icons.bookmark
                                    : Icons.bookmark_border,
                                size: 18,
                                color: ink,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        meta,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: HiikoTokens.numbers.copyWith(
                          fontSize: 12,
                          color: muted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: dangerBg,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.warning_amber_rounded,
                              size: 14,
                              color: dangerText,
                            ),
                            const SizedBox(width: 5),
                            Text(
                              l10n.alert_on_trail_count(alertCount),
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: dangerText,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: border),
            const SizedBox(height: 10),
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: safe,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.alert_hikers_now(hikersCount),
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: ink,
                    ),
                  ),
                ),
                Text(
                  l10n.alert_last_30_min,
                  style: TextStyle(fontSize: 12, color: muted),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// H03 map marker with 36px pink circle, white 2.5px ring, and dark red label pill.
class H03MapAlertMarkerPill extends StatelessWidget {
  const H03MapAlertMarkerPill({
    super.key,
    required this.label,
    this.icon = Icons.ac_unit,
  });

  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerText =
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: dangerBg,
            shape: BoxShape.circle,
            border: Border.all(color: surface, width: 2.5),
          ),
          child: Icon(icon, size: 18, color: dangerText),
        ),
        const SizedBox(width: 6),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              BoxShadow(
                color: HiikoTokens.ink.withValues(alpha: 0.12),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: dangerText,
            ),
          ),
        ),
      ],
    );
  }
}
