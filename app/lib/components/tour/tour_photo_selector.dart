import 'dart:io';

import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';

/// Single candidate photo in [TourPhotoSelector]'s toggleable grid.
class TourPhotoCandidate {
  const TourPhotoCandidate({required this.path, required this.selected});

  final String path;
  final bool selected;

  TourPhotoCandidate copyWith({String? path, bool? selected}) {
    return TourPhotoCandidate(
      path: path ?? this.path,
      selected: selected ?? this.selected,
    );
  }
}

/// Photo section on [TourDoneScreen] allowing the hiker to add photos via
/// `ImagePicker` and toggle individual thumbnails (`✓`) on or off.
class TourPhotoSelector extends StatelessWidget {
  const TourPhotoSelector({
    super.key,
    required this.photos,
    required this.matchedCount,
    required this.onAddPhotos,
    required this.onTogglePhoto,
  });

  final List<TourPhotoCandidate> photos;
  final int matchedCount;
  final VoidCallback onAddPhotos;
  final ValueChanged<int> onTogglePhoto;

  @override
  Widget build(BuildContext context) {
    final l10n =
        AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('ro'));
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                l10n.tour_done_photos_title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (matchedCount > 0) ...[
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.secondary,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  l10n.tour_done_photos_found(matchedCount),
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 10),
        if (photos.isNotEmpty) ...[
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: photos.length,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
            ),
            itemBuilder: (context, index) {
              final item = photos[index];
              return Semantics(
                button: true,
                selected: item.selected,
                child: GestureDetector(
                  key: ValueKey('tour-photo-tile-$index'),
                  onTap: () => onTogglePhoto(index),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Image.file(
                          File(item.path),
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => ColoredBox(
                            color: theme.colorScheme.secondary,
                            child: const Center(
                              child: Icon(Icons.photo_outlined),
                            ),
                          ),
                        ),
                        if (!item.selected)
                          ColoredBox(
                            color: Colors.black.withValues(alpha: 0.35),
                          ),
                        Positioned(
                          top: 6,
                          right: 6,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: item.selected
                                  ? theme.colorScheme.primary
                                  : Colors.black.withValues(alpha: 0.45),
                              border: Border.all(
                                color: Colors.white,
                                width: 1.5,
                              ),
                            ),
                            alignment: Alignment.center,
                            child: item.selected
                                ? const Text(
                                    '✓',
                                    style: TextStyle(
                                      color: Colors.white,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                      height: 1,
                                    ),
                                  )
                                : null,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
        ],
        OutlinedButton.icon(
          key: const ValueKey('tour-done-add-photos'),
          onPressed: onAddPhotos,
          icon: const Icon(Icons.add_photo_alternate_outlined, size: 20),
          label: Text(l10n.tour_done_add_photos),
        ),
        const SizedBox(height: 6),
        Text(
          l10n.tour_done_photos_note,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
