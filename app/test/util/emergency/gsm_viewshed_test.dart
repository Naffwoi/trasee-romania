import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

void main() {
  test(
    'recommends safe uphill shoulder <= 400m when valley is blocked by ridge and avoids >35 deg cliffs',
    () {
      final index = EmergencySpatialIndex.fromJson(const {
        'v': 1,
        'towers': [
          [4559000, 2550000, 1800, 35, 15, 1],
        ],
        'peaks': [
          [4550500, 2550200, 1680, 1, 'Vf. Creasta Sudică'],
        ],
      });

      final dem = DemTileGrid(
        customSampler: (lat, lon) {
          if (lon > 25.5008) {
            return 1300.0 + (lon - 25.5000) * 80000.0 * 1.2; // steep East cliff
          }
          if (lat >= 45.5035 && lat <= 45.5055 && lon >= 25.4988) {
            return 1540.0; // ridge blocking valley
          }
          final westGain = (25.5000 - lon) * 78000.0 * 0.25;
          return 1300.0 + (westGain > 0 ? westGain : 0.0);
        },
      );

      final rec = findBestGsm112SignalSpot(
        lat: 45.5000,
        lon: 25.5000,
        dem: dem,
        index: index,
      );

      expect(rec.status, GsmSignalStatus.climbRecommended);
      expect(rec.walkDistanceM, inInclusiveRange(50, 400));
      expect(rec.targetLon, lessThan(25.4995));
      expect(rec.reachableTowerCount, 1);
      expect(rec.nearestTowerDistanceKm, isA<double>());
      expect(rec.nearestTowerDistanceKm, closeTo(10.0, 0.2));
      expect(rec.instructionRo, contains(','));
      expect(rec.instructionRo, isNot(contains(RegExp(r'\d\.\d'))));
    },
  );

  test(
    'alreadyLos keeps nearestTowerDistanceKm as double while instructionRo uses Romanian comma',
    () {
      final index = EmergencySpatialIndex.fromJson(const {
        'v': 1,
        'towers': [
          [4551000, 2550000, 1800, 35, 15, 1],
        ],
        'peaks': <Object>[],
      });
      final flatDem = DemTileGrid(customSampler: (_, _) => 1300.0);

      final rec = findBestGsm112SignalSpot(
        lat: 45.5000,
        lon: 25.5000,
        dem: flatDem,
        index: index,
      );

      expect(rec.status, GsmSignalStatus.alreadyLos);
      expect(rec.nearestTowerDistanceKm, isA<double>());
      expect(rec.nearestTowerDistanceKm, closeTo(1.1, 0.1));
      expect(rec.instructionRo, contains('1,1 km'));
    },
  );

  test(
    'evaluateTowerLos returns terrainUnknown when all terrain samples return null',
    () {
      const tower = CellTowerEntry(
        lat: 45.55,
        lon: 25.50,
        groundEleM: 1800,
        mastHeightM: 35,
        carrierMask: 15,
        isOsm: true,
      );
      final emptyDem = DemTileGrid(customSampler: (_, _) => null);

      final res = evaluateTowerLos(
        userLat: 45.50,
        userLon: 25.50,
        userGroundEleM: 1200.0,
        tower: tower,
        dem: emptyDem,
      );

      expect(res.losClass, GsmLosClass.terrainUnknown);
      expect(res.losClass, isNot(GsmLosClass.clearLos));
      expect(res.terrainGap, isTrue);
    },
  );

  test(
    'evaluateTowerLos returns terrainUnknown when fewer than 25% of samples are valid',
    () {
      const tower = CellTowerEntry(
        lat: 45.55,
        lon: 25.50,
        groundEleM: 1800,
        mastHeightM: 35,
        carrierMask: 15,
        isOsm: true,
      );
      // Only a tiny sliver near the start returns elevation (< 25% of steps).
      final sparseDem = DemTileGrid(
        customSampler: (lat, _) => lat < 45.502 ? 1200.0 : null,
      );

      final res = evaluateTowerLos(
        userLat: 45.50,
        userLon: 25.50,
        userGroundEleM: 1200.0,
        tower: tower,
        dem: sparseDem,
      );

      expect(res.losClass, GsmLosClass.terrainUnknown);
      expect(res.terrainGap, isTrue);
    },
  );

  test(
    'findBestGsm112SignalSpot returns GsmSignalStatus.terrainUnknown when DEM returns null',
    () {
      final index = EmergencySpatialIndex.fromJson(const {
        'v': 1,
        'towers': [
          [4559000, 2550000, 1800, 35, 15, 1],
        ],
        'peaks': <Object>[],
      });

      final allNullDem = DemTileGrid(customSampler: (_, _) => null);
      final recAllNull = findBestGsm112SignalSpot(
        lat: 45.5,
        lon: 25.5,
        dem: allNullDem,
        index: index,
      );
      expect(recAllNull.status, GsmSignalStatus.terrainUnknown);
      expect(recAllNull.status, isNot(GsmSignalStatus.alreadyLos));
      expect(recAllNull.terrainUnknown, isTrue);

      // User elevation is known, but all intermediate path samples are null.
      final pathNullDem = DemTileGrid(
        customSampler: (lat, _) =>
            (lat - 45.5).abs() < 0.0003 ? 1200.0 : null,
      );
      final recPathNull = findBestGsm112SignalSpot(
        lat: 45.5,
        lon: 25.5,
        dem: pathNullDem,
        index: index,
      );
      expect(recPathNull.status, GsmSignalStatus.terrainUnknown);
      expect(recPathNull.status, isNot(GsmSignalStatus.alreadyLos));
      expect(recPathNull.terrainUnknown, isTrue);
    },
  );
}
