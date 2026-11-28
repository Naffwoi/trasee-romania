import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/components/trail/trail_thumbnail.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_summary.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

/// Block 2 on the Eu (`MeScreen`) tab: two equal photo tile cards side by side
/// (12 px gap) linking to Salvate (`/saved`) and Turele mele (`/saved?tab=mine`).
class MePhotoTilesRow extends StatelessWidget {
  const MePhotoTilesRow({
    super.key,
    required this.savedCount,
    this.savedPhotoTrail,
    this.latestHikeName,
    this.latestHikePhotoTrail,
  });

  final int savedCount;
  final TrailSummary? savedPhotoTrail;
  final String? latestHikeName;
  final TrailSummary? latestHikePhotoTrail;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final tourSubtitle =
        latestHikeName != null && latestHikeName!.trim().isNotEmpty
        ? l10n.me_my_tours_latest(latestHikeName!.trim())
        : l10n.me_my_tours_empty;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: _PhotoTileCard(
            key: const ValueKey('me-saved-tile'),
            title: l10n.me_saved_row,
            subtitle: l10n.me_saved_count(savedCount),
            photoTrail: savedPhotoTrail,
            onTap: () => context.push('/saved'),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _PhotoTileCard(
            key: const ValueKey('me-my-tours-tile'),
            title: l10n.me_my_tours_row,
            subtitle: tourSubtitle,
            photoTrail: latestHikePhotoTrail,
            onTap: () => context.push('/saved?tab=mine'),
          ),
        ),
      ],
    );
  }
}

class _PhotoTileCard extends StatelessWidget {
  const _PhotoTileCard({
    super.key,
    required this.title,
    required this.subtitle,
    this.photoTrail,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final TrailSummary? photoTrail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final tokens = OutdoorTokens.of(context);
    final radius = BorderRadius.circular(18);

    return Material(
      color: tokens.surfaceCard,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: BorderSide(
          color: tokens.hairlineBorder,
          width: tokens.borderWidth,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 110,
              child: photoTrail != null
                  ? TrailThumbnail(trail: photoTrail!, thumb: '600x0')
                  : const TrailPhotoPlaceholder(),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontFamily: HiikoTokens.fontFamily,
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: tokens.inkPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: HiikoTokens.numbers.copyWith(
                      fontSize: 13,
                      color: tokens.inkSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
