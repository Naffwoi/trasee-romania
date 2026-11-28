import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/cluster_trail_picker_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/trail_live_service.dart';

TrailSearchResult _trail(String id, String name) => TrailSearchResult(
  id: id,
  author: 'u1',
  authorName: 'Andrei',
  authorAvatar: '',
  name: name,
  description: '',
  location: 'Bușteni',
  distance: 8500,
  elevationGain: 620,
  elevationLoss: 620,
  duration: 14400,
  difficulty: 1,
  completed: false,
  date: 0,
  created: 0,
  public: true,
  thumbnail: '',
  likeCount: 0,
  gpx: '',
  geo: const GeoLocation(lat: 45.418, lng: 25.531),
);

void main() {
  testWidgets(
    'ClusterTrailPickerSheet shows "Alege traseul" and calls onSelect when tapped',
    (tester) async {
      TrailSearchResult? picked;
      final trails = [
        _trail('t1', 'Valea Cerbului'),
        _trail('t2', 'Valea Albă'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            unitProvider.overrideWithValue('metric'),
            trailLiveServiceProvider.overrideWithValue(null),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: Builder(
                builder: (context) => ElevatedButton(
                  onPressed: () => showClusterTrailPickerSheet(
                    context,
                    trails: trails,
                    onSelect: (t) => picked = t,
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.text('Alege traseul'), findsOneWidget);
      expect(find.text('Valea Cerbului'), findsOneWidget);
      expect(find.text('Valea Albă'), findsOneWidget);

      await tester.tap(find.text('Valea Albă'));
      await tester.pumpAndSettle();

      expect(picked?.id, 't2');
      expect(find.text('Alege traseul'), findsNothing);
    },
  );
}
