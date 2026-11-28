import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/satellite_date.dart';

void main() {
  group('resolveSatelliteDate', () {
    final now = DateTime.utc(2026, 11, 20, 13, 31);

    test('resolves "default" to yesterday in UTC', () {
      expect(resolveSatelliteDate('default', now), '2026-11-19');
    });

    test('resolves empty string to yesterday in UTC', () {
      expect(resolveSatelliteDate('', now), '2026-11-19');
    });

    test('returns explicit YYYY-MM-DD date unchanged', () {
      expect(resolveSatelliteDate('2026-11-15', now), '2026-11-15');
    });

    test('falls back to yesterday for invalid date formats', () {
      expect(resolveSatelliteDate('2026/11/15', now), '2026-11-19');
    });

    test('handles month boundary in UTC', () {
      expect(
        resolveSatelliteDate('default', DateTime.utc(2026, 12, 1, 0, 5)),
        '2026-11-30',
      );
    });
  });
}
