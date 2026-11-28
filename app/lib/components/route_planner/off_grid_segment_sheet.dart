import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

export 'package:hiiko/models/route_anchor.dart'
    show OffGridResolutionChoice;

/// Presents the off-grid segment resolution sheet (`DJ-4`, `CJ-3`) when a
/// planned segment cannot be routed along mapped trails.
Future<OffGridResolutionChoice?> showOffGridSegmentSheet(
  BuildContext context, {
  VoidCallback? onRetry,
}) {
  final tokens = OutdoorTokens.of(context);
  return showModalBottomSheet<OffGridResolutionChoice>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: tokens.surfaceElevated,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (sheetCtx) => OffGridSegmentSheet(
      onChoice: (choice) => Navigator.of(sheetCtx).pop(choice),
      onRetry: onRetry == null
          ? null
          : () {
              Navigator.of(sheetCtx).pop();
              onRetry();
            },
    ),
  );
}

/// Modal bottom sheet content giving the hiker three explicit actions for a
/// blocked segment: snap to the nearest trail, continue off-grid, or manually
/// reposition the waypoint (`DJ-4`).
class OffGridSegmentSheet extends StatelessWidget {
  const OffGridSegmentSheet({
    super.key,
    this.onChoice,
    this.onRetry,
  });

  final ValueChanged<OffGridResolutionChoice>? onChoice;
  final VoidCallback? onRetry;

  void _emitChoice(BuildContext context, OffGridResolutionChoice choice) {
    final handler = onChoice;
    if (handler != null) {
      handler(choice);
    } else {
      Navigator.of(context).maybePop(choice);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final tokens = OutdoorTokens.of(context);
    final warningColor = tokens.statusWarning;

    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                margin: const EdgeInsets.only(bottom: 16),
                decoration: BoxDecoration(
                  color: tokens.inkSecondary.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: warningColor.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: warningColor.withValues(alpha: 0.5),
                  width: tokens.borderWidth,
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.alt_route_rounded,
                    color: tokens.isSunMode ? tokens.inkPrimary : warningColor,
                    size: 24,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          l10n.plannerOffGridTitle,
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: tokens.inkPrimary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          l10n.plannerOffGridBody,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: tokens.inkSecondary,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              key: const ValueKey('offgrid-choice-route-nearest'),
              style: FilledButton.styleFrom(
                backgroundColor: tokens.actionPrimary,
                foregroundColor: tokens.onActionPrimary,
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () =>
                  _emitChoice(context, OffGridResolutionChoice.routeToNearest),
              icon: const Icon(Icons.alt_route_rounded),
              label: Text(
                l10n.plannerOffGridRouteNearest,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('offgrid-choice-continue-direct'),
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.inkPrimary,
                backgroundColor: warningColor.withValues(alpha: 0.1),
                side: BorderSide(
                  color: tokens.isSunMode ? tokens.inkPrimary : warningColor,
                  width: tokens.borderWidth,
                ),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () =>
                  _emitChoice(context, OffGridResolutionChoice.continueOffGrid),
              icon: Icon(
                Icons.timeline_rounded,
                color: tokens.isSunMode ? tokens.inkPrimary : warningColor,
              ),
              label: Text(
                l10n.plannerOffGridContinueDirect,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              key: const ValueKey('offgrid-choice-move-anchor'),
              style: OutlinedButton.styleFrom(
                foregroundColor: tokens.inkPrimary,
                side: BorderSide(
                  color: tokens.hairlineBorder,
                  width: tokens.borderWidth,
                ),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () =>
                  _emitChoice(context, OffGridResolutionChoice.moveAnchor),
              icon: const Icon(Icons.open_with_rounded),
              label: Text(
                l10n.plannerOffGridMoveAnchor,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                key: const ValueKey('offgrid-choice-retry'),
                style: TextButton.styleFrom(
                  foregroundColor: tokens.inkSecondary,
                  minimumSize: const Size.fromHeight(48),
                ),
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 18),
                label: Text(
                  l10n.plannerOffGridRetry,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
