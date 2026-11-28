import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/heading_math.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

void main() {
  group('OfflinePeakFinder (Dart)', () {
    test(
      'keeps foreground peak visible and culls occluded lower-angle background peak',
      () {
        const peaks = [
          PeakEntryModel(
            id: 1,
            name: 'Vf. Apropiat',
            lat: 45.48170,
            lon: 25.45628,
            ele: 1750,
            prominenceM: 300,
            kind: 'peak',
          ),
          PeakEntryModel(
            id: 2,
            name: 'Vf. Ascuns',
            lat: 45.55360,
            lon: 25.45628,
            ele: 2150,
            prominenceM: 500,
            kind: 'peak',
          ),
          PeakEntryModel(
            id: 3,
            name: 'Vf. Înalt',
            lat: 45.55360,
            lon: 25.46800,
            ele: 2540,
            prominenceM: 1200,
            kind: 'peak',
          ),
        ];
        final dem = DemTileGrid(
          customSampler: (lat, _) =>
              (lat - 45.4817).abs() < 0.0025 ? 1750.0 : 1500.0,
        );
        final finder = OfflinePeakFinder.fromPeaks(peaks);
        final pano = finder.computePanorama(dem, 45.44572, 25.45628, 1500.0);
        final names = pano.visiblePeaks.map((p) => p.peak.name).toList();

        expect(names, contains('Vf. Apropiat'));
        expect(names, contains('Vf. Înalt'));
        expect(names, isNot(contains('Vf. Ascuns')));
      },
    );
  });

  group('Wave F A10', () {
    // Observer at 45.40 N 25.50 E on flat ground at 1000 m. 1° lat = 111 195 m.
    const obsLat = 45.40;
    const obsLon = 25.50;
    // Ridge band 12 km north (45.5079 ± 300 m) at 2000 m.
    bool inRidge(double lat) => lat >= 45.50522 && lat <= 45.51061;
    const hidden = PeakEntryModel(
      id: 10,
      name: 'Vf. Spate',
      lat: 45.57986, // 20 km north
      lon: obsLon,
      ele: 2400,
      prominenceM: 600,
      kind: 'peak',
    );
    const east = PeakEntryModel(
      id: 11,
      name: 'Vf. Est',
      lat: obsLat,
      lon: 25.6280, // ≈ 10 km east
      ele: 1800,
      prominenceM: 400,
      kind: 'peak',
    );
    const north = PeakEntryModel(
      id: 12,
      name: 'Vf. Nord',
      lat: 45.49000, // ≈ 10 km north, in front of the ridge
      lon: obsLon,
      ele: 1800,
      prominenceM: 400,
      kind: 'peak',
    );

    HorizonPanorama run(double? Function(double, double) sample) =>
        computeHorizonPanorama(
          sample: sample,
          peaks: const [hidden, east, north],
          lat: obsLat,
          lon: obsLon,
        );

    test('2000 m ridge at 12 km hides a 2400 m peak at 20 km', () {
      final pano = run((lat, _) => inRidge(lat) ? 2000.0 : 1000.0);
      final names = pano.visiblePeaks.map((p) => p.peak.name).toList();
      expect(names, isNot(contains('Vf. Spate')));
      expect(names, containsAll(['Vf. Est', 'Vf. Nord']));
      expect(pano.observerEleM, 1000.0, reason: 'DEM height, no GPS');
    });

    test('missing terrain on the line of sight -> unverified, not visible', () {
      final pano = run(
        (lat, _) => lat >= 45.45 && lat <= 45.55 ? null : 1000.0,
      );
      final spate = pano.visiblePeaks.singleWhere(
        (p) => p.peak.name == 'Vf. Spate',
      );
      expect(spate.visibility, PeakVisibility.unverified);
      final est = pano.visiblePeaks.singleWhere(
        (p) => p.peak.name == 'Vf. Est',
      );
      expect(est.visibility, PeakVisibility.visible);
    });

    test(
      'observer height comes from the caller (barometer), not max(GPS, DEM)',
      () {
        final pano = computeHorizonPanorama(
          sample: (_, _) => 1000.0,
          peaks: const [east],
          lat: obsLat,
          lon: obsLon,
          observerGroundEleM: 950.0,
        );
        expect(pano.observerEleM, 950.0);
      },
    );

    test('upright phone facing east puts the east peak in the middle', () {
      final pano = run((_, _) => 1000.0);
      final heading = headingFromRotationMatrix(
        const [0, 0, -1, -1, 0, 0, 0, 1, 0],
      )!;
      expect(heading.upright, isTrue);
      final finder = OfflinePeakFinder.fromPeaks(const [hidden, east, north]);
      final view = finder.selectViewportPeaks(pano, heading.deg);
      expect(view.map((p) => p.peak.name), ['Vf. Est']);
      expect(
        shortestAngleDelta(heading.deg, view.single.bearingDeg).abs(),
        lessThan(1.0),
      );
      expect(kPeakFinderFovDeg, 60.0);
    });

    test('background computation matches the synchronous one', () async {
      // Top-level sampler: the closure sent to the isolate must be sendable.
      final dem = DemTileGrid(customSampler: _ridgeSampler);
      final finder = OfflinePeakFinder.fromPeaks(const [hidden, east, north]);
      final sync = finder.computePanorama(dem, obsLat, obsLon, null);
      final bg = await finder.computePanoramaInBackground(
        dem.terrainSnapshotAround(obsLat, obsLon),
        obsLat,
        obsLon,
        null,
      );
      expect(
        bg.visiblePeaks.map((p) => p.peak.id).toList(),
        sync.visiblePeaks.map((p) => p.peak.id).toList(),
      );
      expect(bg.farDeg, sync.farDeg);
    });
  });

  group('I3-5: formatPanoramaCaption', () {
    test('formats main peak name, elevation, and observer altitude cleanly', () {
      const omu = PeakEntryModel(
        id: 1,
        name: 'Vârful Omu',
        lat: 45.4458,
        lon: 25.4563,
        ele: 2505,
        prominenceM: 500,
        kind: 'peak',
      );
      final caption = formatPanoramaCaption(omu, 1850.4);
      expect(caption, contains('Vârful Omu'));
      expect(caption, contains('2505 m'));
      expect(caption, contains('1850 m'));

      final noPeakCaption = formatPanoramaCaption(null, 1420.0);
      expect(noPeakCaption, contains('1420 m'));
    });
  });
}

double? _ridgeSampler(double lat, double _) =>
    lat >= 45.50522 && lat <= 45.51061 ? 2000.0 : 1000.0;
