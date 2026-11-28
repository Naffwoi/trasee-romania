import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/nav_right_controls_layout.dart';

void main() {
  test('shows all 6 buttons when sheet is collapsed and room is ample', () {
    // 852 px screen, banner bottom at 149, sheet at 0.20 (top = 681.6)
    final layout = computeNavRightControlsLayout(
      bannerBottom: 149.0,
      sheetTop: 681.6,
    );

    expect(layout.showCompass, isTrue);
    expect(layout.showRecenter, isTrue);
    expect(layout.buttonCount, 6);
    expect(layout.top, greaterThanOrEqualTo(149.0 + kNavBannerClearance));
    // Bottom edge sits 12 px above sheetTop.
    expect(
      layout.top + layout.columnHeight,
      closeTo(681.6 - kNavSheetClearance, 1e-6),
    );
  });

  test('hides compass first when room fits 5 buttons but not 6', () {
    // 956 px tall phone, banner bottom at 152, sheet at 0.52 (top = 458.88)
    // available = (458.88 - 12) - (152 + 8) = 286.88 (between 244 and 294)
    final layout = computeNavRightControlsLayout(
      bannerBottom: 152.0,
      sheetTop: 458.88,
    );

    expect(layout.showCompass, isFalse);
    expect(layout.showRecenter, isTrue);
    expect(layout.buttonCount, 5);
    expect(layout.top, greaterThanOrEqualTo(152.0 + kNavBannerClearance));
    expect(
      layout.top + layout.columnHeight,
      closeTo(458.88 - kNavSheetClearance, 1e-6),
    );
  });

  test(
    'hides compass and recenter when sheet expanded to 0.52 on 852 px phone',
    () {
      // 852 px phone, banner bottom at 150, sheet at 0.52 (top = 408.96)
      // available = (408.96 - 12) - (150 + 8) = 238.96 (< 244, >= 194)
      final layout = computeNavRightControlsLayout(
        bannerBottom: 150.0,
        sheetTop: 408.96,
      );

      expect(layout.showCompass, isFalse);
      expect(layout.showRecenter, isFalse);
      expect(layout.buttonCount, 4); // group, report, more, SOS
      expect(layout.top, greaterThanOrEqualTo(150.0 + kNavBannerClearance));
      expect(
        layout.top + layout.columnHeight,
        closeTo(408.96 - kNavSheetClearance, 1e-6),
      );
    },
  );

  test(
    'clamps top edge to bannerBottom + 8 on very compact screen while keeping core 4 buttons',
    () {
      // 667 px compact phone, tall 2-line banner bottom at 128, sheet at 0.52 (top = 320.16)
      // available = (320.16 - 12) - (128 + 8) = 172.16 (< 194)
      final layout = computeNavRightControlsLayout(
        bannerBottom: 128.0,
        sheetTop: 320.16,
      );

      expect(layout.showCompass, isFalse);
      expect(layout.showRecenter, isFalse);
      expect(layout.buttonCount, 4); // group, report, more, SOS never hidden
      expect(layout.top, closeTo(128.0 + kNavBannerClearance, 1e-6));
    },
  );

  test('exact boundary thresholds for 6 -> 5 -> 4 buttons', () {
    const bannerBottom = 100.0;
    const minTop = bannerBottom + kNavBannerClearance; // 108.0
    final h6 = navControlsColumnHeight(6); // 294.0
    final h5 = navControlsColumnHeight(5); // 244.0

    final exact6 = computeNavRightControlsLayout(
      bannerBottom: bannerBottom,
      sheetTop: minTop + h6 + kNavSheetClearance,
    );
    expect(exact6.showCompass, isTrue);
    expect(exact6.showRecenter, isTrue);

    final below6 = computeNavRightControlsLayout(
      bannerBottom: bannerBottom,
      sheetTop: minTop + h6 - 1.0 + kNavSheetClearance,
    );
    expect(below6.showCompass, isFalse);
    expect(below6.showRecenter, isTrue);

    final exact5 = computeNavRightControlsLayout(
      bannerBottom: bannerBottom,
      sheetTop: minTop + h5 + kNavSheetClearance,
    );
    expect(exact5.showCompass, isFalse);
    expect(exact5.showRecenter, isTrue);

    final below5 = computeNavRightControlsLayout(
      bannerBottom: bannerBottom,
      sheetTop: minTop + h5 - 1.0 + kNavSheetClearance,
    );
    expect(below5.showCompass, isFalse);
    expect(below5.showRecenter, isFalse);
    expect(below5.top, greaterThanOrEqualTo(minTop));
  });
}
