import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/sos/sos_location.dart';
import 'package:hiiko/services/sos/sos_sender.dart';

ToastMessage buildWaitingForPositionToast(String text) => ToastMessage(
  type: ToastType.info,
  icon: FontAwesomeIcons.locationCrosshairs,
  text: text,
);

SosSendRequest buildNavSosSendRequest({
  required SosReason reason,
  required String message,
  required String requesterName,
  required SosFixChoice? sendChoice,
  required double? lastKnownAltitudeM,
  required double? resolvedEle,
  required String? trailId,
  required bool isStationary,
}) {
  final sendFix = sendChoice?.fix;
  final ele = lastKnownAltitudeM ?? sendFix?.ele ?? resolvedEle ?? 0.0;
  final locationAgeSec =
      (sendChoice != null && sendFix != null && sendChoice.age != null)
      ? sendChoice.age!.inSeconds
      : null;
  return SosSendRequest(
    reason: reason,
    message: message,
    requesterName: requesterName,
    lat: sendFix?.lat,
    lon: sendFix?.lon,
    ele: ele,
    trailId: trailId,
    isStationary: isStationary,
    locationAgeSec: locationAgeSec,
  );
}

/// Displays live environmental hazard alerts (`env_hazard_alert` SSE frames:
/// wildfire, forest disturbance, flood) during active navigation.
class NavEnvHazardBanner extends StatelessWidget {
  const NavEnvHazardBanner({
    super.key,
    required this.envHazardsListenable,
    required this.onDismiss,
  });

  final ValueListenable<List<TrailEnvHazardModel>> envHazardsListenable;
  final ValueChanged<String> onDismiss;

  String _resolveLabel(AppLocalizations l10n, TrailEnvHazardModel hazard) {
    final title = hazard.title.trim();
    if (title.isNotEmpty) return title;
    return switch (hazard.hazardType) {
      'wildfire' => l10n.nav_env_hazard_wildfire,
      'forest_disturbance' => l10n.nav_env_hazard_forest_disturbance,
      _ => l10n.nav_env_hazard_generic,
    };
  }

  FaIconData _iconFor(String hazardType) => switch (hazardType) {
    'wildfire' => FontAwesomeIcons.fire,
    'flood' => FontAwesomeIcons.water,
    _ => FontAwesomeIcons.triangleExclamation,
  };

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<List<TrailEnvHazardModel>>(
      valueListenable: envHazardsListenable,
      builder: (context, hazards, _) {
        if (hazards.isEmpty) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final l10n =
            AppLocalizations.of(context) ??
            lookupAppLocalizations(const Locale('ro'));
        return Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final hazard in hazards)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: _buildCard(theme, l10n, hazard),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCard(
    ThemeData theme,
    AppLocalizations l10n,
    TrailEnvHazardModel hazard,
  ) {
    final isDanger = hazard.severity == 'danger';
    final bg = isDanger
        ? theme.colorScheme.errorContainer
        : theme.colorScheme.secondaryContainer;
    final fg = isDanger
        ? theme.colorScheme.onErrorContainer
        : theme.colorScheme.onSecondaryContainer;
    final label = _resolveLabel(l10n, hazard);
    return Material(
      key: ValueKey('nav-env-hazard-${hazard.id}'),
      color: bg,
      elevation: 2,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            FaIcon(_iconFor(hazard.hazardType), size: 15, color: fg),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                label,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: fg,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            IconButton(
              key: ValueKey('nav-env-hazard-dismiss-${hazard.id}'),
              tooltip: l10n.close,
              onPressed: () => onDismiss(hazard.id),
              icon: Icon(Icons.close, size: 18, color: fg),
              visualDensity: VisualDensity.compact,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            ),
          ],
        ),
      ),
    );
  }
}
