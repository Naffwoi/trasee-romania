import 'package:flutter/material.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/trail/photo_collage.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';

class TrailPhotoStrip extends StatelessWidget {
  final Trail trail;
  final List<String> photoUrls;
  final List<PhotoCredit> credits;

  const TrailPhotoStrip({
    super.key,
    required this.trail,
    required this.photoUrls,
    this.credits = const [],
  });

  void _openGallery(BuildContext context, int initialIndex) {
    final sources = [
      for (final url in photoUrls)
        PhotoSource.network(url, credit: creditForPhotoUrl(url, credits)),
    ];
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PhotoGalleryScreen(
          photos: sources,
          initialIndex: initialIndex,
          title: trail.name,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (photoUrls.isEmpty) return const SizedBox.shrink();

    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);
    final preview = photoUrls.take(3).toList(growable: false);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                l10n.trail_photos_title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            TextButton(
              onPressed: () => _openGallery(context, 0),
              child: Text(l10n.trail_photos_all(photoUrls.length)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              if (i < preview.length)
                Expanded(
                  child: GestureDetector(
                    key: ValueKey('trail-photo-thumb-$i'),
                    onTap: () => _openGallery(context, i),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: AspectRatio(
                        aspectRatio: 1,
                        child: HiikoPhoto.network(
                          preview[i],
                          fit: BoxFit.cover,
                          errorBuilder: (ctx) => Container(
                            color: theme.colorScheme.surfaceContainerHighest,
                            alignment: Alignment.center,
                            child: Icon(
                              Icons.photo_outlined,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                )
              else
                const Spacer(),
            ],
          ],
        ),
      ],
    );
  }
}
