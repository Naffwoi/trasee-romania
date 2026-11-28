import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/routes/trail_detail_map_screen.dart';

void main() {
  group('TRAIL-05 TrailDetailMapScreen memoization helpers', () {
    test('RawTrackPointCache returns cached list for identical Gpx and invalidates on new Gpx', () {
      var buildCount = 0;
      final cache = RawTrackPointCache(
        builder: (gpx) {
          buildCount++;
          return buildRawTrackPoints(gpx);
        },
      );

      final gpxA = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.400, lon: 25.400, ele: 1000),
                  Wpt(lat: 45.401, lon: 25.401, ele: 1020),
                ],
              ),
            ],
          ),
        ];
      final gpxB = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.500, lon: 25.500, ele: 1200),
                  Wpt(lat: 45.501, lon: 25.501, ele: 1250),
                ],
              ),
            ],
          ),
        ];

      final first = cache.get(gpxA);
      final second = cache.get(gpxA);
      expect(identical(first, second), isTrue);
      expect(buildCount, 1);

      final third = cache.get(gpxB);
      expect(identical(third, first), isFalse);
      expect(buildCount, 2);
    });
  });
}
