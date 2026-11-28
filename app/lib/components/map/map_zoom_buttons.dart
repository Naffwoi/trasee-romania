import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';

class MapZoomButtons extends StatelessWidget {
  const MapZoomButtons({
    super.key,
    required this.onZoomIn,
    required this.onZoomOut,
  });

  final VoidCallback onZoomIn;
  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final l10n = AppLocalizations.of(context)!;
    final borderColor = theme.colorScheme.outline.withValues(alpha: 0.5);

    return SizedBox(
      width: 44,
      child: Material(
        color: theme.colorScheme.surface,
        elevation: 3,
        shadowColor: Colors.black26,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: borderColor, width: 1),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: l10n.map_zoom_in_a11y,
              child: InkWell(
                key: const ValueKey('map-zoom-in'),
                borderRadius: const BorderRadius.vertical(
                  top: Radius.circular(12),
                ),
                onTap: onZoomIn,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      Icons.add,
                      size: 22,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
            Divider(height: 1, thickness: 1, color: borderColor),
            Semantics(
              button: true,
              label: l10n.map_zoom_out_a11y,
              child: InkWell(
                key: const ValueKey('map-zoom-out'),
                borderRadius: const BorderRadius.vertical(
                  bottom: Radius.circular(12),
                ),
                onTap: onZoomOut,
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(
                    child: Icon(
                      Icons.remove,
                      size: 22,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
