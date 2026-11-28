/// Layout policy for the right-hand navigation controls column.
///
/// The column sits between the bottom of the top maneuver/instruction card
/// (plus [kNavBannerClearance]) and the top of the bottom stats sheet (minus
/// [kNavSheetClearance]). When vertical room tightens — typically when the
/// stats sheet expands to ~0.52 of the screen — optional map-orientation
/// buttons drop in priority order: compass first, then recenter. Group,
/// report, more, and SOS are never hidden, and the column's top edge is
/// always clamped to stay at least [kNavBannerClearance] below the card.
const double kNavControlButtonSize = 44.0;
const double kNavControlButtonGap = 6.0;
const double kNavBannerClearance = 8.0;
const double kNavSheetClearance = 12.0;

/// Core buttons that are always kept visible: group, report, more, SOS.
const int kNavCoreControlCount = 4;

/// Total vertical height occupied by [buttonCount] stacked controls.
double navControlsColumnHeight(int buttonCount) {
  if (buttonCount <= 0) return 0.0;
  return buttonCount * kNavControlButtonSize +
      (buttonCount - 1) * kNavControlButtonGap;
}

class NavRightControlsLayout {
  const NavRightControlsLayout({
    required this.showCompass,
    required this.showRecenter,
    required this.top,
  });

  final bool showCompass;
  final bool showRecenter;

  /// Top offset (px from top of the outer `Stack`) for the controls column.
  final double top;

  int get buttonCount =>
      kNavCoreControlCount + (showCompass ? 1 : 0) + (showRecenter ? 1 : 0);

  double get columnHeight => navControlsColumnHeight(buttonCount);
}

/// Computes which optional controls fit between [bannerBottom] and [sheetTop]
/// and the `top` offset for the right-hand controls column.
NavRightControlsLayout computeNavRightControlsLayout({
  required double bannerBottom,
  required double sheetTop,
}) {
  final minTop = bannerBottom + kNavBannerClearance;
  final idealBottom = sheetTop - kNavSheetClearance;
  final availableHeight = idealBottom - minTop;

  final fullHeight = navControlsColumnHeight(kNavCoreControlCount + 2);
  final withoutCompassHeight = navControlsColumnHeight(
    kNavCoreControlCount + 1,
  );
  final coreHeight = navControlsColumnHeight(kNavCoreControlCount);

  final bool showCompass;
  final bool showRecenter;
  final double chosenHeight;

  if (availableHeight >= fullHeight) {
    showCompass = true;
    showRecenter = true;
    chosenHeight = fullHeight;
  } else if (availableHeight >= withoutCompassHeight) {
    showCompass = false;
    showRecenter = true;
    chosenHeight = withoutCompassHeight;
  } else {
    showCompass = false;
    showRecenter = false;
    chosenHeight = coreHeight;
  }

  final desiredTop = idealBottom - chosenHeight;
  final clampedTop = desiredTop < minTop ? minTop : desiredTop;

  return NavRightControlsLayout(
    showCompass: showCompass,
    showRecenter: showRecenter,
    top: clampedTop,
  );
}
