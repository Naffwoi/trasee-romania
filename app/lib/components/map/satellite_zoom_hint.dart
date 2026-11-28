import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';

class SatelliteZoomHint extends ConsumerWidget {
  const SatelliteZoomHint({super.key, required this.onZoomOut});

  final VoidCallback onZoomOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(localSettingsProvider);
    final ovMap = decodeMapOverlaysJson(settings.mapOverlaysJson);
    final hasSatelliteOverlay =
        ovMap['snowCover'] == true || ovMap['dailySatellite'] == true;
    if (!hasSatelliteOverlay) return const SizedBox.shrink();

    final zoom = ml.MapCamera.maybeOf(context)?.zoom;
    if (zoom == null || zoom <= 10) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));

    return Material(
      color: theme.colorScheme.surface,
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                l10n.layers_zoom_hint,
                style: theme.textTheme.bodySmall,
              ),
            ),
            const SizedBox(width: 4),
            TextButton(
              onPressed: onZoomOut,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Text(l10n.layers_zoom_hint_action),
            ),
          ],
        ),
      ),
    );
  }
}
