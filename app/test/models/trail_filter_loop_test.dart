import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg, Wpt;
import 'package:hiiko/components/trail/nearby_trail_row.dart';
import 'package:hiiko/components/trail/page/trail_stats_row.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/trail/filter.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

Widget _wrapWithApp(Widget child) {
  return ProviderScope(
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
}

void main() {
  test(
    'TrailFilter.isLoop emits Meilisearch clause when true and omits when false',
    () {
      final baseFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
      expect(baseFilter.isLoop, isFalse);
      expect(baseFilter.toFilterText().contains('is_loop'), isFalse);

      final loopFilter = baseFilter.copyWith(isLoop: true);
      expect(loopFilter.toFilterText(), contains('is_loop = true'));
    },
  );

  test(
    'applyTrailFilter keeps only trails with isLoop == true when filter.isLoop is true',
    () {
      final baseFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
      final loopFilter = baseFilter.copyWith(isLoop: true);
      final now = DateTime.utc(2026, 11, 20);

      final loopTrail = Trail(
        id: 'loop-1',
        name: 'Circuit Piatra Craiului',
        created: now,
        updated: now,
        isLoop: true,
      );
      final linearTrail = Trail(
        id: 'linear-1',
        name: 'Bușteni – Babele',
        created: now,
        updated: now,
        isLoop: false,
      );

      final filtered = applyTrailFilter([loopTrail, linearTrail], loopFilter);
      expect(filtered.map((t) => t.id).toList(), ['loop-1']);

      final unfiltered = applyTrailFilter([loopTrail, linearTrail], baseFilter);
      expect(unfiltered.map((t) => t.id).toList(), containsAll(['loop-1', 'linear-1']));
    },
  );

  testWidgets(
    'TrailStatsRow shows Circuit when trail.isLoop is true even without GPX',
    (tester) async {
      final now = DateTime.utc(2026, 11, 20);
      final trail = Trail(
        id: 'loop-no-gpx',
        name: 'Circuit fără GPX',
        distance: 8400,
        elevationGain: 420,
        duration: 10800,
        created: now,
        updated: now,
        isLoop: true,
      );

      await tester.pumpWidget(_wrapWithApp(TrailStatsRow(trail: trail)));
      await tester.pumpAndSettle();

      expect(find.text('Circuit'), findsOneWidget);
    },
  );

  testWidgets(
    'TrailStatsRow falls back to GPX geometry when trail.isLoop is false',
    (tester) async {
      final now = DateTime.utc(2026, 11, 20);
      final trail = Trail(
        id: 'local-gpx-loop',
        name: 'Înregistrare locală',
        distance: 5200,
        elevationGain: 210,
        duration: 5400,
        created: now,
        updated: now,
        isLoop: false,
      );
      // ~50 m apart in latitude (~0.00045 deg)
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.4000, lon: 25.5000),
                  Wpt(lat: 45.4100, lon: 25.5100),
                  Wpt(lat: 45.40045, lon: 25.5000),
                ],
              ),
            ],
          ),
        ];

      await tester.pumpWidget(
        _wrapWithApp(TrailStatsRow(trail: trail, gpx: gpx)),
      );
      await tester.pumpAndSettle();

      expect(find.text('Circuit'), findsOneWidget);
    },
  );

  testWidgets(
    'NearbyTrailRow appends lowercase loop label to stats line only when isLoop is true',
    (tester) async {
      const loopHit = TrailSearchResult(
        id: 'hit-loop',
        author: 'a1',
        authorName: 'Tester',
        authorAvatar: '',
        name: 'Circuit Ciucaș',
        description: '',
        location: 'Ciucaș',
        distance: 10000,
        elevationGain: 600,
        elevationLoss: 600,
        duration: 14400,
        difficulty: 1,
        completed: false,
        date: 0,
        created: 0,
        public: true,
        thumbnail: '',
        likeCount: 0,
        gpx: '',
        geo: GeoLocation(lat: 45.5, lng: 25.9),
        isLoop: true,
      );
      final linearHit = loopHit.copyWith(
        id: 'hit-linear',
        name: 'Linear Ciucaș',
        isLoop: false,
      );

      await tester.pumpWidget(
        _wrapWithApp(
          Column(
            children: [
              const NearbyTrailRow(trail: loopHit),
              NearbyTrailRow(trail: linearHit),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('· circuit'), findsOneWidget);
    },
  );
}
