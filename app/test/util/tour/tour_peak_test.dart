import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/tour/tour_peak.dart';

void main() {
  final finder = OfflinePeakFinder.fromPeaks(const [
    PeakEntryModel(
      id: 1,
      name: 'Vârful Omu',
      lat: 45.4458,
      lon: 25.4563,
      ele: 2505,
      prominenceM: 500,
      kind: 'peak',
    ),
    PeakEntryModel(
      id: 2,
      name: 'Vârful Bucura Dumbravă',
      lat: 45.4461,
      lon: 25.4567,
      ele: 2503,
      prominenceM: 40,
      kind: 'peak',
    ),
    PeakEntryModel(
      id: 3,
      name: 'Vârful Caraiman',
      lat: 45.4165,
      lon: 25.4976,
      ele: 2384,
      prominenceM: 120,
      kind: 'peak',
    ),
  ]);

  final cases = <({
    String description,
    List<Wpt> points,
    TourPeak? expected,
  })>[
    (
      description: 'matches nearest peak within 80 m of highest track point',
      points: [
        Wpt(lat: 45.4100, lon: 25.4500, ele: 1800),
        // ~15 m from Vârful Omu (closer to Omu than Bucura Dumbravă)
        Wpt(lat: 45.44585, lon: 25.45635, ele: 2502),
        Wpt(lat: 45.4300, lon: 25.4520, ele: 2100),
      ],
      expected: const TourPeak(name: 'Vârful Omu', ele: 2505),
    ),
    (
      description: 'picks closer peak when two peaks lie within 80 m',
      points: [
        Wpt(lat: 45.4200, lon: 25.4500, ele: 1900),
        // Right on Bucura Dumbravă
        Wpt(lat: 45.4461, lon: 25.4567, ele: 2504),
      ],
      expected: const TourPeak(name: 'Vârful Bucura Dumbravă', ele: 2503),
    ),
    (
      description: 'returns null when highest point is > 80 m from any peak',
      points: [
        // Lower point happens to pass near Caraiman, but highest point does not
        Wpt(lat: 45.4165, lon: 25.4976, ele: 2000),
        // ~220 m north of Omu
        Wpt(lat: 45.4478, lon: 25.4563, ele: 2490),
      ],
      expected: null,
    ),
    (
      description: 'returns null when track has no elevation data',
      points: [
        Wpt(lat: 45.4458, lon: 25.4563),
        Wpt(lat: 45.4460, lon: 25.4565),
      ],
      expected: null,
    ),
    (
      description: 'returns null for empty track',
      points: const [],
      expected: null,
    ),
  ];

  group('matchTourPeakFromGpx table tests', () {
    for (final c in cases) {
      test(c.description, () {
        final gpx = Gpx()
          ..trks = [
            Trk(trksegs: [Trkseg(trkpts: c.points)]),
          ];
        expect(matchTourPeakFromGpx(gpx, finder), c.expected);
      });
    }
  });

  test('findTourPeakForGpxData parses raw GPX XML and matches peak', () async {
    const xml = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test">
  <trk><trkseg>
    <trkpt lat="45.4100" lon="25.4900"><ele>1950</ele></trkpt>
    <trkpt lat="45.41655" lon="25.49762"><ele>2381</ele></trkpt>
  </trkseg></trk>
</gpx>''';

    final matched = await findTourPeakForGpxData(xml, finder: finder);
    expect(matched, const TourPeak(name: 'Vârful Caraiman', ele: 2384));
  });
}
