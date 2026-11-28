import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/nearby_trail_row.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/trail_live_service.dart';

TrailSearchResult _sampleTrail({
  double? geoDistanceM = 3240.0,
  String thumbnail = '',
}) =>
    TrailSearchResult(
      id: 'trail-bucegi-1',
      author: 'author-1',
      authorName: 'Tester',
      authorAvatar: '',
      name: 'Jepii Mici spre Caraiman',
      description: '',
      location: 'Bucegi',
      distance: 12400.0,
      elevationGain: 1420.0,
      elevationLoss: 1420.0,
      duration: 21600.0,
      difficulty: 2,
      completed: false,
      date: 0,
      created: 0,
      public: true,
      thumbnail: thumbnail,
      likeCount: 0,
      gpx: '',
      geo: const GeoLocation(lat: 45.4, lng: 25.5),
      geoDistanceM: geoDistanceM,
    );

Widget _wrap(Widget child) => ProviderScope(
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
    home: Scaffold(body: child),
  ),
);

void main() {
  group('NearbyTrailRow', () {
    testWidgets('shows the logo placeholder (no bundled photo) without a real photo', (
      tester,
    ) async {
      for (final thumb in ['', 'wanderer_route_placeholder_1.svg']) {
        await tester.pumpWidget(
          _wrap(NearbyTrailRow(trail: _sampleTrail(thumbnail: thumb), onTap: () {})),
        );
        await tester.pump();
        expect(find.byType(TrailPhotoPlaceholder), findsOneWidget);
        expect(
          find.byWidgetPredicate(
            (w) =>
                w is Image &&
                w.image is AssetImage &&
                (w.image as AssetImage).assetName.contains('carpathians'),
          ),
          findsNothing,
        );
      }
    });

    testWidgets('shows the real photo and no placeholder when a photo exists', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          NearbyTrailRow(trail: _sampleTrail(thumbnail: 'real.jpg'), onTap: () {}),
        ),
      );
      await tester.pump();
      expect(find.byType(TrailPhotoPlaceholder), findsNothing);
    });

    testWidgets('renders name, location + km from you, stats, and difficulty badge', (
      tester,
    ) async {
      int taps = 0;
      await tester.pumpWidget(
        _wrap(
          NearbyTrailRow(
            trail: _sampleTrail(geoDistanceM: 3240.0),
            onTap: () => taps++,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Jepii Mici spre Caraiman'), findsOneWidget);
      expect(find.text('Bucegi · 3,2 km de tine'), findsOneWidget);
      expect(find.text('12,4 km · ↑1 420 m · 6 h'), findsOneWidget);
      expect(find.text('Greu'), findsOneWidget);

      await tester.tap(find.text('Jepii Mici spre Caraiman'));
      expect(taps, 1);
    });

    testWidgets('omits "de tine" when _geoDistance is null or showDistance is false', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(NearbyTrailRow(trail: _sampleTrail(geoDistanceM: null))),
      );
      await tester.pump();

      expect(find.text('Bucegi'), findsOneWidget);
      expect(find.textContaining('de tine'), findsNothing);

      await tester.pumpWidget(
        _wrap(
          NearbyTrailRow(
            trail: _sampleTrail(geoDistanceM: 3240.0),
            showDistance: false,
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Bucegi'), findsOneWidget);
      expect(find.textContaining('de tine'), findsNothing);
    });
  });
}
