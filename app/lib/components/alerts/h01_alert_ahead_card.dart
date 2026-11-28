import 'package:flutter/material.dart';

import '../../i18n/app_localizations.dart';
import '../../theme/hiiko_tokens.dart';

/// H01 — Alertă în față card (white, radius 20, soft shadow, no coloured border).
class H01AlertAheadCard extends StatelessWidget {
  const H01AlertAheadCard({
    super.key,
    required this.title,
    required this.meta,
    this.note,
    required this.advice,
    this.icon = Icons.warning_amber_rounded,
    this.helpedCount = 3,
    this.voted = false,
    this.onStillThere,
    this.onGone,
    this.onClose,
  });

  final String title;
  final String meta;
  final String? note;
  final String advice;
  final IconData icon;
  final int helpedCount;
  final bool voted;
  final VoidCallback? onStillThere;
  final VoidCallback? onGone;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final sage = isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.sage;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final muted = isDark ? HiikoTokens.darkTextSecondary : HiikoTokens.textMuted;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerText =
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;

    return Container(
      padding: const EdgeInsets.all(16),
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
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: dangerBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: dangerText, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w700,
                        color: ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 13, color: muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: sage,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(Icons.close, size: 18, color: ink),
                ),
              ),
            ],
          ),
          if (note != null && note!.trim().isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: sage,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                '„$note”',
                style: TextStyle(fontSize: 13, color: ink),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: sage,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, size: 16, color: muted),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    advice,
                    style: TextStyle(fontSize: 13, color: ink),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (voted)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 14),
              decoration: BoxDecoration(
                color: isDark ? HiikoTokens.darkSurfaceElevated : HiikoTokens.mint,
                borderRadius: BorderRadius.circular(22),
              ),
              child: Text(
                l10n.alert_thanks_helped(helpedCount),
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest,
                ),
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: FilledButton(
                      onPressed: onStillThere,
                      style: FilledButton.styleFrom(
                        backgroundColor: sage,
                        foregroundColor: ink,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                      child: Text(
                        l10n.alert_still_there,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: SizedBox(
                    height: 44,
                    child: FilledButton(
                      onPressed: onGone,
                      style: FilledButton.styleFrom(
                        backgroundColor: sage,
                        foregroundColor: ink,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(22),
                        ),
                      ),
                      child: Text(
                        l10n.alert_gone,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
