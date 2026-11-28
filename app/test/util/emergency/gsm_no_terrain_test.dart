import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/sos_signal_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

EmergencySpatialIndex _index() => EmergencySpatialIndex.fromJson(const {
  'v': 1,
  'towers': [
    [4559000, 2550000, 1800, 35, 15, 1],
  ],
  'peaks': <Object>[],
});

void main() {
  test('no DEM coverage never yields a line-of-sight verdict', () {
    final dem = DemTileGrid(customSampler: (_, _) => null);
    final rec = findBestGsm112SignalSpot(
      lat: 45.5,
      lon: 25.5,
      dem: dem,
      index: _index(),
    );
    expect(rec.status, isNot(GsmSignalStatus.alreadyLos));
    expect(rec.terrainUnknown, isTrue);
  });

  test('missing samples along the path are not treated as clear', () {
    // Known at the user and tower only; everything between is unknown.
    final dem = DemTileGrid(
      customSampler: (lat, lon) =>
          (lat - 45.5).abs() < 0.0005 || lat > 45.5899 ? 1200.0 : null,
    );
    final rec = findBestGsm112SignalSpot(
      lat: 45.5,
      lon: 25.5,
      dem: dem,
      index: _index(),
    );
    expect(rec.status, isNot(GsmSignalStatus.alreadyLos));
  });

  testWidgets('card without a DEM grid does not claim signal', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: Scaffold(
          body: SosSignalCard(
            lat: 45.5,
            lon: 25.5,
            spatialIndex: _index(),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('112'), findsNothing);
    expect(find.textContaining('semnal pentru'), findsNothing);
  });
}
