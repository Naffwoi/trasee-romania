import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/components/map/train_access_sheet.dart'
    show formatTrainWalkDistance;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:url_launcher/url_launcher.dart';

/// Dedicated "Cum ajungi" screen (C05) for a trail.
class TrailGettingThereScreen extends StatelessWidget {
  final Trail trail;
  final TrailParking? parking;

  const TrailGettingThereScreen({
    super.key,
    required this.trail,
    this.parking,
  });

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final tokens = OutdoorTokens.of(context);
    final locale = l10n.localeName;
    final stationName = trail.railStationName;
    final stationDist = trail.railStationDistanceM;
    final hasStation = stationName.isNotEmpty && stationDist > 0;
    final startLabel = trail.location ?? '';

    return Scaffold(
      appBar: HiikoPageHeader(
        titleText: l10n.getting_there_title,
        backTooltip: l10n.trail_action_back,
        onBack: () => Navigator.of(context).maybePop(),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          if (startLabel.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 16),
              child: Text(
                startLabel,
                style: TextStyle(
                  fontSize: 13,
                  color: tokens.inkSecondary,
                ),
              ),
            ),
          if (hasStation)
            _AccessCard(
              icon: Icons.train_outlined,
              title: l10n.getting_there_by_train,
              subtitle:
                  '$stationName · ${formatTrainWalkDistance(stationDist, locale)}',
              footnote: l10n.getting_there_cfr_note,
            ),
          if (hasStation && parking != null)
            const SizedBox(height: 12),
          if (parking != null)
            _AccessCard(
              icon: Icons.local_parking_outlined,
              title: l10n.getting_there_by_car,
              subtitle:
                  '${l10n.getting_there_parking_prefix} '
                  '${l10n.trail_parking_distance(formatTrainWalkDistance(parking!.distanceM, locale))}',
              footnote: parking!.fee,
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            key: const ValueKey('getting-there-open-maps-btn'),
            style: FilledButton.styleFrom(
              backgroundColor: tokens.actionPrimary,
              foregroundColor: tokens.onActionPrimary,
              minimumSize: const Size(double.infinity, 52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(28),
              ),
            ),
            onPressed: (trail.lat != null && trail.lon != null)
                ? () {
                    final lat = trail.lat!;
                    final lng = trail.lon!;
                    final uri = Uri.parse(
                      'https://maps.google.com/?q=$lat,$lng',
                    );
                    launchUrl(uri, mode: LaunchMode.externalApplication);
                  }
                : null,
            icon: const Icon(Icons.directions_outlined, size: 18),
            label: Text(l10n.getting_there_open_maps),
          ),
        ),
      ),
    );
  }
}

class _AccessCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;
  final String? footnote;

  const _AccessCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.footnote,
  });

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: tokens.surfaceCard,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: tokens.actionPrimary.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 20, color: tokens.actionPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: tokens.inkPrimary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: TextStyle(
                    fontSize: 14,
                    color: tokens.inkSecondary,
                  ),
                ),
                if (footnote != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    footnote!,
                    style: TextStyle(
                      fontSize: 12,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
