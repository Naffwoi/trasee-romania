import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/util/format.dart';

Gpx _gpxWithSpan(Duration span) {
  final start = DateTime.utc(2026, 11, 17, 9, 0);
  const count = 8;
  final step = Duration(
    milliseconds: span.inMilliseconds ~/ (count - 1),
  );
  return Gpx()
    ..trks = [
      Trk(
        trksegs: [
          Trkseg(
            trkpts: [
              for (var i = 0; i < count; i++)
                Wpt(
                  lat: 45.4 + i * 0.001,
                  lon: 25.4 + i * 0.001,
                  ele: 1000 + i * 20.0,
                  time: start.add(step * i),
                ),
            ],
          ),
        ],
      ),
    ];
}

Widget _harness({required Gpx gpx, Trail? trail}) {
  return ProviderScope(
    overrides: [unitProvider.overrideWithValue('metric')],
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(
        body: SizedBox(
          width: 400,
          height: 300,
          child: ElevationProfile(gpx: gpx, trail: trail),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'uses trail duration (25 min) instead of GPX timestamp span (35 min)',
    (tester) async {
      final gpx = _gpxWithSpan(const Duration(minutes: 35));
      final now = DateTime.utc(2026, 11, 17);
      final trail = Trail(
        id: 't1',
        name: 'Bușteni → Omu',
        duration: 25 * 60,
        elevationGain: 180,
        elevationLoss: 0,
        created: now,
        updated: now,
      );

      await tester.pumpWidget(_harness(gpx: gpx, trail: trail));
      await tester.pumpAndSettle();

      final expected = formatDuration(const Duration(minutes: 25));
      final unexpected = formatDuration(const Duration(minutes: 35));

      expect(find.text(expected), findsOneWidget);
      expect(find.text(unexpected), findsNothing);
    },
  );

  testWidgets(
    'falls back to GPX timestamp span when trail has no duration',
    (tester) async {
      final gpx = _gpxWithSpan(const Duration(minutes: 35));
      final now = DateTime.utc(2026, 11, 17);
      final trail = Trail(
        id: 't2',
        name: 'No duration',
        duration: 0,
        elevationGain: 180,
        elevationLoss: 0,
        created: now,
        updated: now,
      );

      await tester.pumpWidget(_harness(gpx: gpx, trail: trail));
      await tester.pumpAndSettle();

      final expected = formatDuration(const Duration(minutes: 35));
      expect(find.text(expected), findsOneWidget);
    },
  );
}
