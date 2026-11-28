import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/util/trail/trail_shape.dart';

void main() {
  group('isLoop', () {
    test('returns true when track start and end are identical', () {
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.5000, lon: 25.5700),
                  Wpt(lat: 45.5100, lon: 25.5800),
                  Wpt(lat: 45.5000, lon: 25.5700),
                ],
              ),
            ],
          ),
        ];
      expect(isLoop(gpx), isTrue);
    });

    test('returns true when start-to-end distance is <= 200 m', () {
      // ~150 m north of 45.5000 (1 deg lat ≈ 111.195 km -> 0.00135 deg ≈ 150 m)
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.5000, lon: 25.5700),
                  Wpt(lat: 45.5200, lon: 25.5900),
                  Wpt(lat: 45.50135, lon: 25.5700),
                ],
              ),
            ],
          ),
        ];
      expect(isLoop(gpx), isTrue);
    });

    test('returns false when start-to-end distance exceeds 200 m', () {
      // ~500 m north
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.5000, lon: 25.5700),
                  Wpt(lat: 45.5200, lon: 25.5900),
                  Wpt(lat: 45.5045, lon: 25.5700),
                ],
              ),
            ],
          ),
        ];
      expect(isLoop(gpx), isFalse);
    });

    test('supports route points (rtes) when trks are empty', () {
      final loopRte = Gpx()
        ..rtes = [
          Rte(
            rtepts: [
              Wpt(lat: 45.5000, lon: 25.5700),
              Wpt(lat: 45.5150, lon: 25.5850),
              Wpt(lat: 45.5005, lon: 25.5700),
            ],
          ),
        ];
      expect(isLoop(loopRte), isTrue);

      final pointToPointRte = Gpx()
        ..rtes = [
          Rte(
            rtepts: [
              Wpt(lat: 45.5000, lon: 25.5700),
              Wpt(lat: 45.5150, lon: 25.5850),
            ],
          ),
        ];
      expect(isLoop(pointToPointRte), isFalse);
    });

    test('returns false for empty or single-point GPX', () {
      expect(isLoop(Gpx()), isFalse);
      final single = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(trkpts: [Wpt(lat: 45.5, lon: 25.5)]),
            ],
          ),
        ];
      expect(isLoop(single), isFalse);
    });
  });
}
