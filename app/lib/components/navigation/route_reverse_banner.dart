import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Non-blocking alert banner shown when [WrongDirectionDetector] detects
/// sustained reverse travel along the active trail (`DJ-5`, `J1-4`).
class RouteReverseBanner extends StatelessWidget {
  const RouteReverseBanner({
    super.key,
    required this.cumulativeReverseMeters,
    required this.onReverse,
    required this.onKeep,
  });

  final double cumulativeReverseMeters;
  final VoidCallback onReverse;
  final VoidCallback onKeep;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final meters = cumulativeReverseMeters.isFinite
        ? math.max(0, cumulativeReverseMeters.round())
        : 0;

    return Semantics(
      container: true,
      liveRegion: true,
      child: Container(
        key: const ValueKey('route-reverse-banner'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
        decoration: BoxDecoration(
          color: tokens.surfaceElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: tokens.statusWarning,
            width: math.max(1.5, tokens.borderWidth),
          ),
          boxShadow: const [
            BoxShadow(
              color: Color(0x33000000),
              blurRadius: 10,
              offset: Offset(0, 3),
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
                Icon(
                  Icons.swap_vert_rounded,
                  color: tokens.statusWarning,
                  size: 26,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.navWrongDirectionTitle,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: tokens.inkPrimary,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        l10n.navWrongDirectionBody(meters),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: tokens.inkSecondary,
                          fontWeight: FontWeight.w600,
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
              runSpacing: 6,
              children: [
                TextButton(
                  key: const ValueKey('route-reverse-keep'),
                  onPressed: onKeep,
                  style: TextButton.styleFrom(
                    foregroundColor: tokens.inkPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  child: Text(l10n.navWrongDirectionKeepAction),
                ),
                FilledButton(
                  key: const ValueKey('route-reverse-accept'),
                  onPressed: onReverse,
                  style: FilledButton.styleFrom(
                    backgroundColor: tokens.actionPrimary,
                    foregroundColor: tokens.onActionPrimary,
                    minimumSize: const Size(48, 48),
                  ),
                  child: Text(
                    l10n.navWrongDirectionReverseAction,
                    style: const TextStyle(fontWeight: FontWeight.w800),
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
