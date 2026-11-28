import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/romania_bounds.dart';

void main() {
  group('romania_bounds', () {
    test('isInsideRomania accepts Romania + Moldova and rejects neighbors', () {
      expect(isInsideRomania(44.43, 26.10), isTrue);
      expect(isInsideRomania(46.77, 23.59), isTrue);
      expect(isInsideRomania(47.01, 28.86), isTrue);

      expect(isInsideRomania(47.50, 19.04), isFalse);
      expect(isInsideRomania(42.70, 23.32), isFalse);
    });

    test('romaniaCameraBounds uses taller screen box on iOS and center box on Android', () {
      expect(romaniaCameraBounds(TargetPlatform.iOS).latitudeNorth, 52.5);
      expect(romaniaCameraBounds(TargetPlatform.android).latitudeNorth, 48.6);
    });
  });
}
