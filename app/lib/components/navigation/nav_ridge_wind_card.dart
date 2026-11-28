import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';

AppLocalizations _resolveRidgeL10n(BuildContext context) {
  return AppLocalizations.of(context) ??
      lookupAppLocalizations(const Locale('ro'));
}

/// Non-modal in-navigation warning card surfaced when forecast ridge winds hit
/// `'danger'` severity and the hiker is within `< 60 min` of the ridge span
/// (`RD11-6`).
///
/// Uses [HiikoTokens.dangerBg] / [HiikoTokens.dangerText] (and their dark
/// counterparts) — never SOS red, never gold/yellow, and no blur layers.
class NavRidgeWindCard extends StatelessWidget {
  const NavRidgeWindCard({
    super.key,
    required this.windPeakKmh,
    required this.etaMinutes,
    required this.onAcknowledge,
    this.onBypassRidge,
  });

  final int windPeakKmh;
  final int etaMinutes;
  final VoidCallback onAcknowledge;
  final VoidCallback? onBypassRidge;

  @override
  Widget build(BuildContext context) {
    final l10n = _resolveRidgeL10n(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final bg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final fg = isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;
    final borderColor = fg.withValues(alpha: isDark ? 0.45 : 0.35);

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const Key('nav-ridge-wind-card'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: borderColor, width: 1.2),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.32 : 0.12),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: fg.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  alignment: Alignment.center,
                  child: Icon(Icons.air_rounded, color: fg, size: 20),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.nav_ridge_wind_title,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: fg,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.nav_ridge_wind_body(windPeakKmh, etaMinutes),
                        style: HiikoTokens.numbers.merge(
                          theme.textTheme.bodySmall?.copyWith(
                            color: fg.withValues(alpha: 0.92),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                if (onBypassRidge != null)
                  FilledButton(
                    key: const Key('nav-ridge-wind-bypass-btn'),
                    onPressed: onBypassRidge,
                    style: FilledButton.styleFrom(
                      backgroundColor: fg,
                      foregroundColor: bg,
                      minimumSize: const Size(48, 44),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    child: Text(
                      l10n.nav_ridge_wind_bypass,
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                OutlinedButton(
                  key: const Key('nav-ridge-wind-ack-btn'),
                  onPressed: onAcknowledge,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: fg,
                    side: BorderSide(color: fg.withValues(alpha: 0.55)),
                    minimumSize: const Size(48, 44),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 8,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  child: Text(
                    l10n.nav_ridge_wind_ack,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact dismissible pill shown when the trail environment forecast reports
/// freezing temperatures on the active trail (`RD11-6`).
class NavFreezingTrailChip extends StatelessWidget {
  const NavFreezingTrailChip({
    super.key,
    required this.onDismiss,
  });

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = _resolveRidgeL10n(context);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final fg = isDark ? HiikoTokens.darkInfo : HiikoTokens.info;
    final bg = isDark
        ? HiikoTokens.darkSurfaceElevated
        : Color.alphaBlend(
            HiikoTokens.info.withValues(alpha: 0.12),
            HiikoTokens.surface,
          );
    final borderColor = fg.withValues(alpha: isDark ? 0.5 : 0.35);

    return Semantics(
      container: true,
      liveRegion: true,
      child: Material(
        key: const Key('nav-freezing-chip'),
        color: bg,
        shape: StadiumBorder(side: BorderSide(color: borderColor, width: 1)),
        elevation: 2,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.ac_unit_rounded, size: 16, color: fg),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  l10n.nav_freezing_chip,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: fg,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 2),
              IconButton(
                key: const Key('nav-freezing-chip-dismiss'),
                tooltip: l10n.close,
                onPressed: onDismiss,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                icon: Icon(Icons.close_rounded, size: 16, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
