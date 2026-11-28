import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/journal/summit_detector.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

void main() {
  const omu = PeakEntryModel(
    id: 1001,
    name: 'Vârful Omu',
    lat: 45.44572,
    lon: 25.45628,
    ele: 2505,
    prominenceM: 500,
    kind: 'peak',
  );
  const caraiman = PeakEntryModel(
    id: 1002,
    name: 'Vârful Caraiman',
    lat: 45.41614,
    lon: 25.48789,
    ele: 2384,
    prominenceM: 200,
    kind: 'peak',
  );
  const saua = PeakEntryModel(
    id: 2001,
    name: 'Șaua Bătrână',
    lat: 45.43000,
    lon: 25.46000,
    ele: 2180,
    prominenceM: 50,
    kind: 'pass',
  );
  const duplicateOmuNode = PeakEntryModel(
    id: 1009,
    name: '  vârful   omu ',
    lat: 45.44575,
    lon: 25.45630,
    ele: 2505,
    prominenceM: 500,
    kind: 'peak',
  );

  group('sampleTrack', () {
    test('handles empty, short, and >400 point tracks preserving endpoints', () {
      expect(sampleTrack<(double, double, double?)>(const []), isEmpty);

      final short = [
        (45.0, 25.0, 1000.0),
        (45.1, 25.1, 1200.0),
      ];
      expect(sampleTrack(short), short);

      final longTrack = List.generate(
        1000,
        (i) => (45.0 + i * 0.0001, 25.0 + i * 0.0001, i.toDouble()),
      );
      final sampled = sampleTrack(longTrack, maxPoints: 400);
      expect(sampled, hasLength(400));
      expect(sampled.first, longTrack.first);
      expect(sampled.last, longTrack.last);
    });
  });

  group('detectPeaks', () {
    test('detects peak within 50 m of Omu, ignores pass, and returns empty for 100 m away or empty track', () {
      final finder = OfflinePeakFinder.fromPeaks([
        omu,
        caraiman,
        saua,
        duplicateOmuNode,
      ]);
      final hikeDate = DateTime(2026, 8, 15);

      // Empty track -> []
      expect(detectPeaks(const [], finder, hikeDate: hikeDate), isEmpty);

      // ~100 m north of Omu (0.0009 deg lat ~ 100.1 m) -> []
      final tooFar = [(45.44572 + 0.00095, 25.45628, 2500.0)];
      expect(detectPeaks(tooFar, finder, hikeDate: hikeDate), isEmpty);

      // Right on Șaua Bătrână (kind == 'pass') -> []
      final passOnly = [(saua.lat, saua.lon, 2180.0)];
      expect(detectPeaks(passOnly, finder, hikeDate: hikeDate), isEmpty);

      // ~40 m north of Omu + passing Caraiman + passing Șaua -> Omu then Caraiman (highest first, deduped)
      final summitTrack = [
        (saua.lat, saua.lon, 2180.0),
        (caraiman.lat + 0.0002, caraiman.lon, 2380.0),
        (omu.lat + 0.00035, omu.lon, 2500.0),
        (omu.lat, omu.lon, 2505.0),
      ];
      final found = detectPeaks(summitTrack, finder, hikeDate: hikeDate);
      expect(found, hasLength(2));
      expect(found[0].name, 'Vârful Omu');
      expect(found[0].ele, 2505);
      expect(found[0].firstDate, hikeDate);
      expect(found[1].name, 'Vârful Caraiman');
      expect(found[1].ele, 2384);
    });
  });
}
