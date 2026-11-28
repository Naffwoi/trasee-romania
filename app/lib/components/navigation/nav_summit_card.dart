import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;

/// Returns `true` when the user's position is within [radiusM] (default 30 m)
/// of the summit coordinates using great-circle Haversine distance.
bool isWithinSummitRadius({
  required double userLat,
  required double userLon,
  required double summitLat,
  required double summitLon,
  double radiusM = 30.0,
}) {
  if (!userLat.isFinite ||
      !userLon.isFinite ||
      !summitLat.isFinite ||
      !summitLon.isFinite ||
      !radiusM.isFinite ||
      radiusM < 0) {
    return false;
  }
  final distanceM = haversineMeters(userLat, userLon, summitLat, summitLon);
  return distanceM <= radiusM;
}

/// Summit arrival celebration card (D9 „Ai ajuns pe vârf!”).
class NavSummitCard extends StatelessWidget {
  const NavSummitCard({
    super.key,
    required this.summitName,
    this.summitElevationM,
    required this.onTakePhoto,
    required this.onDismiss,
  });

  final String summitName;
  final double? summitElevationM;
  final VoidCallback onTakePhoto;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final hasEle = summitElevationM != null &&
        summitElevationM!.isFinite &&
        summitElevationM! > 0;
    final subtitle = hasEle
        ? l10n.nav_summit_subtitle(
            summitName,
            formatElevation(summitElevationM),
          )
        : summitName;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('nav-summit-card'),
        padding: const EdgeInsets.fromLTRB(16, 14, 12, 16),
        decoration: BoxDecoration(
          color: tokens.surfaceCard,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: tokens.actionPrimary.withValues(
              alpha: tokens.isSunMode ? 1.0 : 0.45,
            ),
            width: tokens.borderWidth,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.36 : 0.14),
              blurRadius: 16,
              offset: const Offset(0, 6),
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
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: isDark ? tokens.surfaceElevated : HiikoTokens.mint,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    Icons.landscape_rounded,
                    color: tokens.actionPrimary,
                    size: 24,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.nav_summit_title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: tabularMetricStyle(
                          theme.textTheme.bodyMedium?.copyWith(
                                color: tokens.inkSecondary,
                                fontWeight: FontWeight.w600,
                              ) ??
                              TextStyle(
                                color: tokens.inkSecondary,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const ValueKey('nav-summit-dismiss-btn'),
                  tooltip: l10n.close,
                  onPressed: onDismiss,
                  constraints: const BoxConstraints(
                    minWidth: 48,
                    minHeight: 48,
                  ),
                  icon: Icon(Icons.close_rounded, color: tokens.inkSecondary),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: FilledButton.icon(
                key: const ValueKey('nav-summit-photo-btn'),
                style: FilledButton.styleFrom(
                  backgroundColor: tokens.actionPrimary,
                  foregroundColor: tokens.onActionPrimary,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: onTakePhoto,
                icon: const Icon(Icons.photo_camera_outlined, size: 20),
                label: Text(
                  l10n.nav_summit_take_photo,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
