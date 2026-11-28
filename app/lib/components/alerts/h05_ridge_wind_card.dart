import 'package:flutter/material.dart';

import '../../i18n/app_localizations.dart';
import '../../theme/hiiko_tokens.dart';

/// H05 — Vântul pe creastă alert card (pink fill, radius 20, no border).
class H05RidgeWindCard extends StatelessWidget {
  const H05RidgeWindCard({
    super.key,
    required this.gustKmh,
    required this.peakHour,
    required this.minutesToRidge,
    this.onAvoidRidge,
    this.onUnderstood,
  });

  final int gustKmh;
  final int peakHour;
  final int minutesToRidge;
  final VoidCallback? onAvoidRidge;
  final VoidCallback? onUnderstood;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerText =
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;
    final forest = isDark ? HiikoTokens.darkPrimary : HiikoTokens.forest;
    final onForest = isDark ? HiikoTokens.darkOnPrimary : HiikoTokens.surface;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: dangerBg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: surface,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.air, color: dangerText, size: 22),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  l10n.alert_ridge_wind_body(gustKmh, peakHour, minutesToRidge),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: ink,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                flex: 20,
                child: SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: onAvoidRidge,
                    style: FilledButton.styleFrom(
                      backgroundColor: forest,
                      foregroundColor: onForest,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child: Text(
                      l10n.alert_ridge_avoid,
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
                flex: 14,
                child: SizedBox(
                  height: 44,
                  child: FilledButton(
                    onPressed: onUnderstood,
                    style: FilledButton.styleFrom(
                      backgroundColor: surface,
                      foregroundColor: ink,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(22),
                      ),
                    ),
                    child: Text(
                      l10n.alert_ridge_understood,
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

/// H05 freezing trail chip (white pill, pink circle with red snowflake).
class H05FreezingTrailChip extends StatelessWidget {
  const H05FreezingTrailChip({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surface = isDark ? HiikoTokens.darkSurface : HiikoTokens.surface;
    final dangerBg = isDark ? HiikoTokens.darkDangerBg : HiikoTokens.dangerBg;
    final dangerText =
        isDark ? HiikoTokens.darkDangerText : HiikoTokens.dangerText;
    final ink = isDark ? HiikoTokens.darkInk : HiikoTokens.ink;

    return Container(
      padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: HiikoTokens.ink.withValues(alpha: 0.1),
            blurRadius: 8,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: dangerBg,
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.ac_unit, size: 14, color: dangerText),
          ),
          const SizedBox(width: 8),
          Text(
            l10n.alert_freezing_chip,
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: ink,
            ),
          ),
        ],
      ),
    );
  }
}
