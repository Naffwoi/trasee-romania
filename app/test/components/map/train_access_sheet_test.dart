import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/map/rail_station_layer.dart';
import 'package:hiiko/components/map/train_access_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';

void main() {
  Widget harness({
    required String station,
    required double distanceM,
    required double stationLat,
    required double stationLon,
    required TrainUrlLauncher urlLauncher,
    required TrainDirectionsLauncher directionsLauncher,
  }) {
    return MaterialApp(
      locale: const Locale('ro'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        body: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () => showTrainAccessSheet(
              context,
              station: station,
              distanceM: distanceM,
              stationLat: stationLat,
              stationLon: stationLon,
              urlLauncher: urlLauncher,
              directionsLauncher: directionsLauncher,
            ),
            child: const Text('Open'),
          ),
        ),
      ),
    );
  }

  group('showTrainAccessSheet', () {
    testWidgets(
      'displays title, body and triggers injected launchers for station & timetable',
      (tester) async {
        final launchedUrls = <(Uri, LaunchMode)>[];
        final directionsCalls = <(double, double)>[];

        await tester.pumpWidget(
          harness(
            station: 'Bușteni',
            distanceM: 900,
            stationLat: 45.4119,
            stationLon: 25.5378,
            urlLauncher: (uri, {LaunchMode mode = LaunchMode.platformDefault}) async {
              launchedUrls.add((uri, mode));
              return true;
            },
            directionsLauncher: (_, lat, lon) async {
              directionsCalls.add((lat, lon));
            },
          ),
        );

        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Cu trenul până la start'), findsOneWidget);
        expect(
          find.text('Gara Bușteni · 900 m pe jos · linia albastră'),
          findsOneWidget,
        );

        await tester.tap(find.text('Du-mă la gară'));
        await tester.pumpAndSettle();
        expect(directionsCalls, [(45.4119, 25.5378)]);

        // Re-open sheet to test timetable button
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        await tester.tap(find.text('Vezi trenurile'));
        await tester.pumpAndSettle();

        expect(launchedUrls.length, 1);
        expect(
          launchedUrls.single.$1,
          Uri.parse('https://mersultrenurilor.infofer.ro/ro-RO/Statie/Busteni'),
        );
      },
    );

    test('buildTrainTimetableUrl strips diacritics and replaces spaces with dashes', () {
      expect(
        buildTrainTimetableUrl('Bușteni'),
        Uri.parse('https://mersultrenurilor.infofer.ro/ro-RO/Statie/Busteni'),
      );
      expect(
        buildTrainTimetableUrl('Băile Tușnad'),
        Uri.parse(
          'https://mersultrenurilor.infofer.ro/ro-RO/Statie/Baile-Tusnad',
        ),
      );
      expect(
        buildTrainTimetableUrl('Brașov  Nord'),
        Uri.parse(
          'https://mersultrenurilor.infofer.ro/ro-RO/Statie/Brasov-Nord',
        ),
      );
    });
  });

  group('RailStationLayer helpers', () {
    test('buildRailWalkLayers builds dashed blue LineString layer', () {
      final layers = buildRailWalkLayers(
        stationLat: 45.4119,
        stationLon: 25.5378,
        trailLat: 45.4150,
        trailLon: 25.5310,
      );
      expect(layers.length, 1);
      final layer = layers.single as RailWalkLineLayer;
      final paint = layer.getPaint();
      expect(paint['line-color'], '#4A9183');
      expect(paint['line-width'], 3.5);
      expect(paint['line-dasharray'], [1.4, 1.7]);
      expect(layer.list.length, 1);
    });

    testWidgets('buildRailStationMarker renders localized station label', (
      tester,
    ) async {
      late Widget markerChild;
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ro'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                final marker = buildRailStationMarker(
                  context,
                  stationName: 'Bușteni',
                  stationLat: 45.4119,
                  stationLon: 25.5378,
                );
                markerChild = marker.child;
                return SizedBox(width: 200, height: 60, child: markerChild);
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Gara Bușteni'), findsOneWidget);
      expect(find.byIcon(Icons.train_outlined), findsOneWidget);
    });

    testWidgets(
      'railWalkLayers and railStationMarkers return empty without coords and populate with coords',
      (tester) async {
        final noCoords = TrailSearchResult.mock().copyWith(
          trainAccessible: true,
          railStationName: 'Bușteni',
        );
        expect(railWalkLayers(noCoords), isEmpty);

        final withCoords = noCoords.copyWith(
          railStationLat: 45.4119,
          railStationLon: 25.5378,
          geo: const GeoLocation(lat: 45.4150, lng: 25.5310),
        );
        final walk = railWalkLayers(withCoords);
        expect(walk.length, 1);
        expect(walk.single, isA<RailWalkLineLayer>());

        await tester.pumpWidget(
          MaterialApp(
            locale: const Locale('ro'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  expect(railStationMarkers(context, noCoords), isEmpty);
                  final markers = railStationMarkers(context, withCoords);
                  expect(markers.length, 1);
                  return SizedBox(
                    width: 200,
                    height: 60,
                    child: markers.single.child,
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Gara Bușteni'), findsOneWidget);
      },
    );
  });
}
