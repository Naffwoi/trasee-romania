import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/zoom_step.dart';

void main() {
  group('nextZoom', () {
    test('steps by 2 zoom levels in and out', () {
      expect(nextZoom(10, zoomIn: true), 12);
      expect(nextZoom(10, zoomIn: false), 8);
    });

    test('clamps at Romania min zoom (5) and max zoom (18)', () {
      expect(nextZoom(5.5, zoomIn: false), 5);
      expect(nextZoom(17.5, zoomIn: true), 18);
    });
  });
}
