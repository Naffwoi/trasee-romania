import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/routes/settings_offline_regions_map_screen.dart';

void main() {
  group('MAP-05 RegionOutlineStyleTracker', () {
    test('requires redraw on first style and on a new StyleController instance after reload', () {
      final tracker = RegionOutlineStyleTracker();
      final style1 = Object();
      final style2 = Object();

      expect(tracker.needsDrawFor(style1), isTrue);
      tracker.markDrawn(style1);
      expect(tracker.needsDrawFor(style1), isFalse);

      // Theme toggle / setStyle produces a fresh StyleController instance.
      expect(tracker.needsDrawFor(style2), isTrue);
      tracker.markDrawn(style2);
      expect(tracker.needsDrawFor(style2), isFalse);

      // Failure rolls back only if the tracker still points to the failed style.
      tracker.clearIfCurrent(style1);
      expect(tracker.needsDrawFor(style2), isFalse);
      tracker.clearIfCurrent(style2);
      expect(tracker.needsDrawFor(style2), isTrue);
    });
  });
}
