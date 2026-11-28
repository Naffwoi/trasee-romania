import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/emergency/salvamont_resolver.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

void main() {
  group('XDUP-19 Dart/TS emergency parity', () {
    test(
      'findBestGsm112SignalSpot accepts clear/grazing LOS when DEM coverage >= 25% (matches TS)',
      () {
        final index = EmergencySpatialIndex.fromJson(const {
          'v': 1,
          'towers': [
            [4541000, 2540000, 1200, 25, 15, 1],
          ],
          'peaks': <dynamic>[],
        });
        // Small gap band in the middle (~20% missing, ~80% covered >= 25%).
        final partialDem = DemTileGrid(
          customSampler: (lat, _) =>
              (lat > 45.404 && lat < 45.406) ? null : 1000.0,
        );

        final rec = findBestGsm112SignalSpot(
          lat: 45.400,
          lon: 25.400,
          dem: partialDem,
          index: index,
        );
        expect(rec.status, GsmSignalStatus.alreadyLos);
        expect(rec.reachableTowerCount, 1);
      },
    );

    test(
      'resolveNearestSalvamont populates gendarmerieAdvisory near Nehoiu (Buzau)',
      () {
        final raw = File('assets/data/salvamont_ro.json').readAsStringSync();
        final dataset = SalvamontDataset.fromJson(
          jsonDecode(raw) as Map<String, dynamic>,
        );

        // Near Nehoiu (45.4239, 26.2961) — inside 25 km radius & mountain zone.
        final near = resolveNearestSalvamont(dataset, 45.43, 26.30);
        expect(near.isMountainZone, isTrue);
        expect(near.gendarmerieAdvisory, isNotNull);
        expect(near.gendarmerieAdvisory!.service.id, 'ro-bz-jandarmerie');

        // Far from Nehoiu (Munții Măcin) — advisory must be null.
        final far = resolveNearestSalvamont(dataset, 45.2060, 28.1950);
        expect(far.gendarmerieAdvisory, isNull);
      },
    );
  });
}
