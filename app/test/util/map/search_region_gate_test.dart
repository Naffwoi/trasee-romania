import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/search_region_gate.dart';

void main() {
  test('returns true for identical region and zoom', () {
    expect(
      isSameSearchRegion(
        lastWest: 25.0,
        lastSouth: 45.0,
        lastEast: 26.0,
        lastNorth: 46.0,
        lastZoom: 10.0,
        west: 25.0,
        south: 45.0,
        east: 26.0,
        north: 46.0,
        zoom: 10.0,
      ),
      isTrue,
    );
  });

  test('returns true for a small 5% pan and tiny zoom jitter', () {
    expect(
      isSameSearchRegion(
        lastWest: 25.0,
        lastSouth: 45.0,
        lastEast: 26.0,
        lastNorth: 46.0,
        lastZoom: 10.0,
        west: 25.05,
        south: 45.05,
        east: 26.05,
        north: 46.05,
        zoom: 10.1,
      ),
      isTrue,
    );
  });

  test('returns false when panned by 30%', () {
    expect(
      isSameSearchRegion(
        lastWest: 25.0,
        lastSouth: 45.0,
        lastEast: 26.0,
        lastNorth: 46.0,
        lastZoom: 10.0,
        west: 25.3,
        south: 45.0,
        east: 26.3,
        north: 46.0,
        zoom: 10.0,
      ),
      isFalse,
    );
  });

  test('returns false when zoom changes by 1.0', () {
    expect(
      isSameSearchRegion(
        lastWest: 25.0,
        lastSouth: 45.0,
        lastEast: 26.0,
        lastNorth: 46.0,
        lastZoom: 10.0,
        west: 25.0,
        south: 45.0,
        east: 26.0,
        north: 46.0,
        zoom: 11.0,
      ),
      isFalse,
    );
  });

  test('returns false when span changes by 25% with same center and zoom', () {
    expect(
      isSameSearchRegion(
        lastWest: 25.0,
        lastSouth: 45.0,
        lastEast: 26.0,
        lastNorth: 46.0,
        lastZoom: 10.0,
        west: 24.875,
        south: 45.0,
        east: 26.125,
        north: 46.0,
        zoom: 10.0,
      ),
      isFalse,
    );
  });

  test('returns false for degenerate zero-span previous bounds', () {
    expect(
      isSameSearchRegion(
        lastWest: 25.0,
        lastSouth: 45.0,
        lastEast: 25.0,
        lastNorth: 45.0,
        lastZoom: 10.0,
        west: 25.0,
        south: 45.0,
        east: 25.0,
        north: 45.0,
        zoom: 10.0,
      ),
      isFalse,
    );
  });
}
