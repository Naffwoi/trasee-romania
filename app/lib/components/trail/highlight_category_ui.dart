import 'package:flutter/material.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';

/// Shared UI icon and localized label mapping for [HighlightCategory] (`TRAIL-19`).
///
/// Reuses existing ARB keys (`report_kind_viewpoint`, `report_kind_spring`,
/// `report_kind_shelter`) and centralizes the remaining RO/EN fallbacks in one
/// place until dedicated ARB keys are added.
extension HighlightCategoryUi on HighlightCategory {
  IconData get icon {
    return switch (this) {
      HighlightCategory.summit => Icons.terrain_outlined,
      HighlightCategory.viewpoint => Icons.visibility_outlined,
      HighlightCategory.spring => Icons.water_drop_outlined,
      HighlightCategory.shelter => Icons.cabin_outlined,
      HighlightCategory.scrambling => Icons.hiking_outlined,
      HighlightCategory.exposedRidge => Icons.landscape_outlined,
      HighlightCategory.photoSpot => Icons.photo_camera_outlined,
      HighlightCategory.hazard => Icons.warning_amber_rounded,
    };
  }

  String localizedLabel(AppLocalizations l10n) {
    final isRo = l10n.localeName.toLowerCase().startsWith('ro');
    return switch (this) {
      HighlightCategory.summit => isRo ? 'Vârf' : 'Summit',
      HighlightCategory.viewpoint => l10n.report_kind_viewpoint,
      HighlightCategory.spring => l10n.report_kind_spring,
      HighlightCategory.shelter => l10n.report_kind_shelter,
      HighlightCategory.scrambling => isRo ? 'Pasaj tehnic' : 'Scrambling',
      HighlightCategory.exposedRidge =>
        isRo ? 'Creastă expusă' : 'Exposed ridge',
      HighlightCategory.photoSpot => isRo ? 'Punct foto' : 'Photo spot',
      HighlightCategory.hazard => isRo ? 'Pericol' : 'Hazard',
    };
  }

  /// Fallback label when only a locale flag is available.
  String fallbackLabel({required bool isRo}) {
    return localizedLabel(
      lookupAppLocalizations(Locale(isRo ? 'ro' : 'en')),
    );
  }
}
