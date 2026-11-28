import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/map/tile_math.dart';

void main() {
  group('tilesForBounds', () {
    test('clamps zoom to [0, 17] and floors fractional zoom', () {
      final smallBounds = LngLatBounds(
        longitudeWest: 25.0001,
        latitudeSouth: 45.0001,
        longitudeEast: 25.0002,
        latitudeNorth: 45.0002,
      );

      final negativeZoom = tilesForBounds(smallBounds, -3.4);
      expect(negativeZoom, [const TileCoord(z: 0, x: 0, y: 0)]);

      final highZoom = tilesForBounds(smallBounds, 21.9);
      expect(highZoom, isNotEmpty);
      expect(highZoom.every((t) => t.z == 17), isTrue);

      final fractionalZoom = tilesForBounds(smallBounds, 11.8);
      expect(fractionalZoom.every((t) => t.z == 11), isTrue);
    });

    test('steps zoom down repeatedly until tile count is <= 16', () {
      // Whole Romania at zoom 12 would cover > 1000 tiles, so zoom must step
      // down until <= 16 tiles remain.
      final countryBounds = LngLatBounds(
        longitudeWest: 20.2,
        latitudeSouth: 43.6,
        longitudeEast: 29.7,
        latitudeNorth: 48.3,
      );

      final tiles = tilesForBounds(countryBounds, 12.0);
      expect(tiles, isNotEmpty);
      expect(tiles.length, lessThanOrEqualTo(16));
      expect(tiles.first.z, lessThan(12));
      expect(tiles.every((t) => t.z == tiles.first.z), isTrue);
    });

    test('handles world bounds by stepping down to z=0 if needed', () {
      final worldBounds = LngLatBounds(
        longitudeWest: -180.0,
        latitudeSouth: -85.0,
        longitudeEast: 180.0,
        latitudeNorth: 85.0,
      );

      // At z=2 there are 4x4=16 tiles, at z=3 there are 64 -> steps down to z=2.
      final tiles = tilesForBounds(worldBounds, 8.0);
      expect(tiles.length, lessThanOrEqualTo(16));
      expect(tiles.every((t) => t.z == 2), isTrue);
      expect(tiles.length, 16);
    });

    test('splits antimeridian-crossing bounds into [west, 180] and [-180, east]', () {
      final crossingBounds = LngLatBounds(
        longitudeWest: 175.0,
        latitudeSouth: 10.0,
        longitudeEast: -175.0,
        latitudeNorth: 15.0,
      );

      final tiles = tilesForBounds(crossingBounds, 5.0);
      // At z=5 (32x32):
      // lng 175 -> x = 31; lng 180 -> x = 31
      // lng -180 -> x = 0; lng -175 -> x = 0
      // lat 10..15 -> y = 14..15
      final xs = tiles.map((t) => t.x).toSet();
      expect(xs, containsAll([0, 31]));
      expect(xs, hasLength(2));
      expect(tiles.every((t) => t.z == 5), isTrue);
    });

    test('deduplicates tiles when antimeridian split lands on same tile at low zoom', () {
      final crossingBounds = LngLatBounds(
        longitudeWest: 170.0,
        latitudeSouth: -10.0,
        longitudeEast: -170.0,
        latitudeNorth: 10.0,
      );

      final tiles = tilesForBounds(crossingBounds, 0.0);
      expect(tiles, [const TileCoord(z: 0, x: 0, y: 0)]);
    });
    test('wraps unwrapped longitudes beyond +180 across the antimeridian', () {
      final bounds = LngLatBounds(
        longitudeWest: 175.0,
        latitudeSouth: 10.0,
        longitudeEast: 185.0,
        latitudeNorth: 15.0,
      );
      final xs = tilesForBounds(bounds, 5.0).map((t) => t.x).toSet();
      // 175..180 -> x 31; 180..185 wraps to -180..-175 -> x 0.
      expect(xs, {0, 31});
    });

    test('wraps unwrapped longitudes below -180 across the antimeridian', () {
      final bounds = LngLatBounds(
        longitudeWest: -185.0,
        latitudeSouth: 10.0,
        longitudeEast: -175.0,
        latitudeNorth: 15.0,
      );
      final xs = tilesForBounds(bounds, 5.0).map((t) => t.x).toSet();
      expect(xs, {0, 31});
    });

    test('fully shifted bounds beyond 180 map to the same tiles as wrapped', () {
      final shifted = LngLatBounds(
        longitudeWest: 385.0,
        latitudeSouth: 10.0,
        longitudeEast: 395.0,
        latitudeNorth: 15.0,
      );
      final plain = LngLatBounds(
        longitudeWest: 25.0,
        latitudeSouth: 10.0,
        longitudeEast: 35.0,
        latitudeNorth: 15.0,
      );
      expect(tilesForBounds(shifted, 5.0), tilesForBounds(plain, 5.0));
    });

    test('spans of 360 degrees or more cover every column', () {
      final bounds = LngLatBounds(
        longitudeWest: -200.0,
        latitudeSouth: 10.0,
        longitudeEast: 200.0,
        latitudeNorth: 12.0,
      );
      final xs = tilesForBounds(bounds, 2.0).map((t) => t.x).toSet();
      expect(xs, {0, 1, 2, 3});
    });
  });
}
