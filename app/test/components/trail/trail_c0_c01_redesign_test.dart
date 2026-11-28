import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/components/trail/avalanche_exposure_summary_banner.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/components/trail/page/trail_ascents_section.dart';
import 'package:hiiko/components/trail/page/trail_fact_rows.dart';
import 'package:hiiko/components/trail/page/trail_panel_header.dart';
import 'package:hiiko/components/trail/page/trail_panel_sections.dart';
import 'package:hiiko/components/trail/page/trail_reviews_section.dart';
import 'package:hiiko/components/trail/page/trail_sticky_cta_bar.dart';
import 'package:hiiko/components/trail/page/trail_weather_light_card.dart';
import 'package:hiiko/components/trail/trail_day_periods_card.dart';
import 'package:hiiko/components/trail/trail_environment_section.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/trail_detail_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _OnlineStub extends OnlineStatus {
  @override
  bool build() => true;
}

class _AuthStub extends Auth {
  @override
  UserEntity? build() => null;
}

class _CommentsStub extends CommentNotifier {
  _CommentsStub(this._items);
  final List<Comment> _items;

  @override
  Future<List<Comment>> build(String trailId) async => _items;
}

class _SummitLogsStub extends SummitLogListNotifier {
  @override
  Future<List<SummitLog>> build(String trailId) async => const [];
}

class _TrailSyncStub extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _LibraryStub extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _DownloadingStub extends DownloadingTrailIds {
  @override
  Set<String> build() => const {};
}

class _TrailStub extends TrailNotifier {
  _TrailStub(this._trail);
  final Trail _trail;

  @override
  Future<Trail> build(String id) async => _trail;
}

Widget _appShell(
  Widget child, {
  Key? scopeKey,
  List<dynamic> overrides = const [],
}) {
  return ProviderScope(
    key: scopeKey,
    overrides: overrides.cast(),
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

Gpx _sampleGpx() {
  final gpx = Gpx();
  gpx.trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(lat: 45.410, lon: 25.530, ele: 900),
            Wpt(lat: 45.425, lon: 25.510, ele: 1500),
            Wpt(lat: 45.445, lon: 25.490, ele: 2505),
          ],
        ),
      ],
    ),
  ];
  return gpx;
}

void main() {
  group('VF2-2 C0 + C01 redesign', () {
    testWidgets(
      'TrailPhotoPlaceholder uses CustomPaint topography without app icon asset',
      (tester) async {
        await tester.pumpWidget(
          _appShell(
            const SizedBox(
              width: 360,
              height: 260,
              child: TrailPhotoPlaceholder(),
            ),
          ),
        );
        expect(find.byType(TrailPhotoPlaceholder), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TrailPhotoPlaceholder),
            matching: find.byType(CustomPaint),
          ),
          findsWidgets,
        );
        expect(find.byType(Image), findsNothing);
      },
    );

    testWidgets(
      'TrailPanelHeader renders C0 single meta row and hides rating at 0 reviews',
      (tester) async {
        final zeroRatingTrail = Trail.empty().copyWith(
          id: 't-zero',
          name: 'Creasta Balaurului',
          location: 'Bucegi',
          difficulty: TrailDifficulty.moderate,
          ratingAvg: 0,
          ratingCount: 0,
          distance: 12400,
          elevationGain: 1420,
          duration: 22200,
          expand: TrailExpand(gpx: _sampleGpx()),
        );
        await tester.pumpWidget(
          _appShell(
            TrailPanelHeader(
              trail: zeroRatingTrail,
              availableOffline: false,
              isSkeleton: false,
              showsServerSections: true,
            ),
            overrides: [
              unitProvider.overrideWithValue('metric'),
              trailLiveServiceProvider.overrideWithValue(null),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Mediu'), findsOneWidget);
        expect(find.text('Bucegi'), findsOneWidget);
        expect(find.textContaining('★'), findsNothing);
        expect(find.text('Distanță'), findsOneWidget);
        expect(find.text('Urcare'), findsOneWidget);
        expect(find.text('Timp'), findsOneWidget);
        expect(find.textContaining('↑'), findsNothing);
        expect(find.byKey(const ValueKey('trail-pace-switcher-chip')), findsNothing);

        await tester.tap(find.byKey(const ValueKey('trail-stats-time-cell')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('trail-pace-option-relaxed')), findsOneWidget);
      },
    );

    testWidgets(
      'TrailFactRows renders only real train/marking/water data',
      (tester) async {
        final withFacts = Trail.empty().copyWith(
          id: 't-facts',
          name: 'Valea Cerbului',
          trainAccessible: true,
          railStationName: 'Bușteni',
          railStationDistanceM: 900,
          expand: TrailExpand(
            tags: const [Tag(id: 'tg-1', name: 'Bandă Roșie')],
            waypointsViaTrail: [
              Waypoint(
                id: 'w1',
                name: 'Izvorul Mare',
                lat: 45.4,
                lon: 25.5,
                created: DateTime(2026),
                updated: DateTime(2026),
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          _appShell(
            TrailFactRows(trail: withFacts),
            overrides: [unitProvider.overrideWithValue('metric')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('trail-fact-train')), findsOneWidget);
        expect(find.textContaining('Bușteni'), findsOneWidget);
        expect(find.byKey(const ValueKey('trail-fact-marking')), findsOneWidget);
        expect(find.byKey(const ValueKey('trail-fact-water')), findsOneWidget);

        final noFacts = Trail.empty().copyWith(id: 't-nofacts', name: 'Test');
        await tester.pumpWidget(
          _appShell(
            TrailFactRows(trail: noFacts),
            scopeKey: const ValueKey('scope-nofacts'),
            overrides: [unitProvider.overrideWithValue('metric')],
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('trail-fact-rows')), findsNothing);
      },
    );

    testWidgets(
      'TrailReviewsSection shows 0-review row at 0 reviews and HikersSaySummaryCard when >= 3 reviews',
      (tester) async {
        final trailEmpty = Trail.empty().copyWith(
          id: 't-rev-0',
          name: 'Traseu 0',
          ratingCount: 0,
        );
        await tester.pumpWidget(
          _appShell(
            TrailReviewsSection(trail: trailEmpty),
            overrides: [
              commentProvider('t-rev-0').overrideWith(
                () => _CommentsStub(const []),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('trail-reviews-be-first-row')),
          findsOneWidget,
        );
        expect(find.text('Fii primul care scrie o recenzie'), findsOneWidget);
        expect(find.byKey(const ValueKey('trail-hikers-say-card')), findsNothing);

        final now = DateTime(2026, 11, 20, 10, 0);
        final comments = List.generate(
          3,
          (i) => Comment(
            id: 'c-$i',
            text: 'Potecă uscată și panoramă clară #$i',
            author: 'u-$i',
            trail: 't-rev-3',
            rating: 5,
            created: now.subtract(Duration(days: i)),
            updated: now.subtract(Duration(days: i)),
          ),
        );
        final trailThree = Trail.empty().copyWith(
          id: 't-rev-3',
          name: 'Traseu 3',
          ratingAvg: 4.9,
          ratingCount: 3,
        );
        await tester.pumpWidget(
          _appShell(
            SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  HikersSaySummaryCard(trail: trailThree, comments: comments),
                  TrailReviewsSection(trail: trailThree),
                ],
              ),
            ),
            scopeKey: const ValueKey('scope-rev-3'),
            overrides: [
              commentProvider('t-rev-3').overrideWith(
                () => _CommentsStub(comments),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('trail-reviews-be-first-row')),
          findsNothing,
        );
        expect(find.byType(HikersSaySummaryCard), findsOneWidget);
        expect(find.text('Ce zic drumeții'), findsOneWidget);
        expect(find.text('Rezumat din 3 recenzii'), findsOneWidget);
      },
    );

    testWidgets(
      'TrailEnvironmentSection renders 7-day cells and hides min temp when hasMinTemp is false',
      (tester) async {
        final payload = TrailEnvironmentPayload(
          weather: const MountainWeatherSummary(
            elevationM: 2100,
            temperatureC: 8,
            apparentTempC: 6,
            windGustsKmh: 20,
            ridgeWindPeakKmh: 25,
            ridgeWindSeverity: 'calm',
            freezingLevelM: 2800,
            freezingOnTrail: false,
            snowDepthCm: 0,
            thunderstormRisk: false,
            attribution: 'Open-Meteo',
            daily: [
              DailyWeatherForecast(
                date: '2026-11-20',
                weatherCode: 0,
                tMaxC: 12,
                tMinC: 4,
                hasMinTemp: true,
                precipMm: 0,
              ),
              DailyWeatherForecast(
                date: '2026-11-21',
                weatherCode: 3,
                tMaxC: 7,
                tMinC: 0,
                hasMinTemp: false,
                precipMm: 1,
              ),
            ],
          ),
        );

        await tester.pumpWidget(
          _appShell(
            TrailEnvironmentSection(
              trailId: 't-env',
              initialData: payload,
              clock: () => DateTime(2026, 11, 20, 10, 0),
              showOuterCard: false,
            ),
            overrides: [apiProvider.overrideWithValue(Dio())],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Azi'), findsOneWidget);
        expect(find.text('12°'), findsOneWidget);
        expect(find.text('4°'), findsOneWidget);
        expect(find.text('7°'), findsOneWidget);
        // Day 1 has hasMinTemp: false -> min 0° must be omitted.
        expect(find.text('0°'), findsNothing);
      },
    );

    testWidgets(
      'TrailPanel hides empty TrailAscentsSection & empty AvalancheExposureSummaryBanner, shows Detalii tehnice, and transitions bottom CTA C0 -> C01 on scroll',
      (tester) async {
        final trail = Trail.empty().copyWith(
          id: 't-scroll',
          name: 'Piatra Mare Clasic',
          location: 'Piatra Mare',
          public: true,
          difficulty: TrailDifficulty.moderate,
          distance: 10000,
          elevationGain: 900,
          duration: 14400,
          syncState: TrailSyncState.synced,
          expand: TrailExpand(gpx: _sampleGpx()),
        );

        await tester.pumpWidget(
          _appShell(
            TrailDetailScreen(id: 't-scroll'),
            overrides: [
              authProvider.overrideWith(_AuthStub.new),
              onlineStatusProvider.overrideWith(_OnlineStub.new),
              unitProvider.overrideWithValue('metric'),
              localeProvider.overrideWithValue(const Locale('ro')),
              apiProvider.overrideWithValue(Dio()),
              trailProvider('t-scroll').overrideWith(() => _TrailStub(trail)),
              ownLiveCaptureProvider(null).overrideWithValue(false),
              trailLibraryProvider.overrideWith(_LibraryStub.new),
              downloadingTrailIdsProvider.overrideWith(_DownloadingStub.new),
              trailSyncProvider.overrideWith(_TrailSyncStub.new),
              trailLiveServiceProvider.overrideWithValue(null),
              commentProvider('t-scroll').overrideWith(
                () => _CommentsStub(const []),
              ),
              summitLogListProvider('t-scroll').overrideWith(_SummitLogsStub.new),
              trailLeaderboardProvider(
                't-scroll',
                LeaderboardPeriod.month,
              ).overrideWith(
                (ref) async => const TrailLeaderboard(
                  trailId: 't-scroll',
                  period: LeaderboardPeriod.month,
                  totalAscents: 0,
                ),
              ),
              trailNearbyPlacesProvider.overrideWith(
                (ref, req) async => const TrailNearbyPlaces(),
              ),
              salvamontDatasetProvider.overrideWith(
                (ref) async => const SalvamontDataset(
                  version: 1,
                  emergency112: '112',
                  nationalDispatchPhone: '+40725826668',
                  nationalDispatchLabel: 'Salvamont',
                  services: {},
                  points: [],
                ),
              ),
            ],
          ),
        );
        await tester.pumpAndSettle();

        // Empty ascents collapses to 0 height & empty avalanche exposure is hidden.
        expect(tester.getSize(find.byType(TrailAscentsSection)).height, 0);
        expect(find.text('Jurnalul urcărilor'), findsNothing);
        expect(find.byType(AvalancheExposureSummaryBanner), findsNothing);
        expect(find.text('Detalii tehnice'), findsOneWidget);

        // C0 bottom bar at top (scroll = 0): Hărți fără net + Pornește, no Save pill.
        expect(find.text('Hărți fără net'), findsOneWidget);
        expect(find.text('Pornește'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('trail-detail-sticky-save-btn')),
          findsNothing,
        );

        // Scroll past hero to trigger C01 sticky bar.
        final scrollable = find.byType(Scrollable).first;
        await tester.drag(scrollable, const Offset(0, -400));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('trail-detail-sticky-save-btn')),
          findsOneWidget,
        );
        expect(find.text('Salvează'), findsOneWidget);
        expect(find.text('Pornește'), findsOneWidget);

        // Item 1: SOS 48x48 lives inside TrailStickyCtaBar on the left, not floating.
        final sosFinder = find.byType(SosFloatingButton);
        expect(sosFinder, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TrailStickyCtaBar),
            matching: sosFinder,
          ),
          findsOneWidget,
        );
        expect(tester.getSize(sosFinder), const Size(48, 48));
        expect(
          tester.getTopLeft(sosFinder).dx,
          lessThan(tester.getTopLeft(find.byKey(const ValueKey('trail-detail-download-btn'))).dx),
        );
      },
    );

    test('splitTrailDescription strips all imported metadata lines case-insensitively across HTML tags', () {
      const mixedHtml = '<p><strong>Marcaj turistic:</strong> Triunghi Albastru</p>'
          '<p>traseu: Bușteni -> Cabana Piatra Arsă<br/>'
          'Diferență de nivel: +1171 m / -103 m</p>'
          '<ul><li>Rețea: Traseu Local</li><li>acces cu trenul: Gara Bușteni</li></ul>'
          '<p>Potecă panoramică prin pădurea de molid până la platou.</p>';
      final mixed = splitTrailDescription(mixedHtml);
      expect(
        mixed.narrative,
        'Potecă panoramică prin pădurea de molid până la platou.',
      );

      const metadataOnly = '<p>Marcaj turistic: Triunghi Albastru</p>'
          '<p>Traseu: Bușteni -> Cabana Piatra Arsă</p>'
          '<p>Diferență de nivel: +1171 m / -103 m</p>'
          '<p>Rețea: Traseu Local</p>'
          '<p>Acces cu trenul: Gara Bușteni</p>'
          '<p>Lungime: 8.3 km</p>'
          '<p>Altitudine: 1992 m</p>'
          '<p>Durată: 4 h</p>'
          '<p>Dificultate: Greu</p>';
      final onlyMeta = splitTrailDescription(metadataOnly);
      expect(onlyMeta.narrative, isEmpty);

      final srcOnly = splitTrailDescription(
        'Sursă: OpenStreetMap (osm:relation:1154490)',
      );
      expect(srcOnly.narrative, isEmpty);
      expect(srcOnly.sourceAttribution, 'OpenStreetMap');
    });

    testWidgets(
      'TrailPanel hides Despre traseu when metadata-only and shows only prose when mixed',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        List<dynamic> baseOverrides(String id, Trail t) => [
          authProvider.overrideWith(_AuthStub.new),
          onlineStatusProvider.overrideWith(_OnlineStub.new),
          unitProvider.overrideWithValue('metric'),
          localeProvider.overrideWithValue(const Locale('ro')),
          apiProvider.overrideWithValue(Dio()),
          trailLiveServiceProvider.overrideWithValue(null),
          commentProvider(id).overrideWith(() => _CommentsStub(const [])),
          summitLogListProvider(id).overrideWith(_SummitLogsStub.new),
          trailNearbyPlacesProvider.overrideWith(
            (ref, req) async => const TrailNearbyPlaces(),
          ),
          salvamontDatasetProvider.overrideWith(
            (ref) async => const SalvamontDataset(
              version: 1,
              emergency112: '112',
              nationalDispatchPhone: '+40725826668',
              nationalDispatchLabel: 'Salvamont',
              services: {},
              points: [],
            ),
          ),
        ];

        final metaOnlyTrail = Trail.empty().copyWith(
          id: 't-meta-only',
          name: 'Bușteni – Cabana Piatra Arsă',
          location: 'Bușteni',
          lat: 45.418,
          lon: 25.510,
          syncState: TrailSyncState.synced,
          description:
              '<p>Marcaj turistic: Triunghi Albastru</p>'
              '<p>Traseu: Bușteni → Cabana Piatra Arsă</p>'
              '<p>Rețea: Traseu Local</p>'
              '<p>Acces cu trenul: Bușteni</p>',
        );

        await tester.pumpWidget(
          _appShell(
            TrailPanel(
              trail: metaOnlyTrail,
              scrollController: scroll,
              embedNativeMap: false,
            ),
            scopeKey: const ValueKey('scope-meta-only'),
            overrides: baseOverrides('t-meta-only', metaOnlyTrail),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('trail-about-section')), findsNothing);
        expect(find.text('Despre traseu'), findsNothing);
        expect(find.textContaining('Marcaj turistic:'), findsNothing);
        // Item 3: Massif resolved from coordinates (Bucegi, not Bușteni).
        expect(find.text('Bucegi'), findsOneWidget);
        expect(find.text('Bușteni'), findsNothing);

        final mixedTrail = metaOnlyTrail.copyWith(
          id: 't-mixed-prose',
          description:
              '${metaOnlyTrail.description}\nUrcare frumoasă prin pădure spre platoul Bucegilor.',
        );
        await tester.pumpWidget(
          _appShell(
            TrailPanel(
              trail: mixedTrail,
              scrollController: scroll,
              embedNativeMap: false,
            ),
            scopeKey: const ValueKey('scope-mixed-prose'),
            overrides: baseOverrides('t-mixed-prose', mixedTrail),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('trail-about-section')), findsOneWidget);
        expect(find.text('Despre traseu'), findsOneWidget);
        expect(
          find.text('Urcare frumoasă prin pădure spre platoul Bucegilor.'),
          findsOneWidget,
        );
        expect(find.textContaining('Marcaj turistic:'), findsNothing);
      },
    );

    testWidgets(
      'TrailPanelHeader resolves Romanian massif from coordinates and falls back to trail.location outside massifs',
      (tester) async {
        final bucegiTownTrail = Trail.empty().copyWith(
          id: 't-bucegi-town',
          name: 'Cabana Omu – Padina',
          location: 'Cabana Omu',
          lat: 45.4457,
          lon: 25.4563,
          difficulty: TrailDifficulty.moderate,
        );
        await tester.pumpWidget(
          _appShell(
            TrailPanelHeader(
              trail: bucegiTownTrail,
              availableOffline: false,
              isSkeleton: false,
              showsServerSections: false,
            ),
            scopeKey: const ValueKey('scope-massif-bucegi'),
            overrides: [unitProvider.overrideWithValue('metric')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Bucegi'), findsOneWidget);
        expect(find.text('Cabana Omu'), findsNothing);

        final foreignTrail = Trail.empty().copyWith(
          id: 't-alps',
          name: 'Eiger Trail',
          location: 'Lauterbrunnen',
          lat: 46.5935,
          lon: 7.9091,
          difficulty: TrailDifficulty.moderate,
        );
        await tester.pumpWidget(
          _appShell(
            TrailPanelHeader(
              trail: foreignTrail,
              availableOffline: false,
              isSkeleton: false,
              showsServerSections: false,
            ),
            scopeKey: const ValueKey('scope-massif-fallback'),
            overrides: [unitProvider.overrideWithValue('metric')],
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Lauterbrunnen'), findsOneWidget);
      },
    );

    testWidgets(
      'TrailWeatherLightCard fits all 7 days cleanly at 390 pt width with zero clipping and no outer card border',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final payload = TrailEnvironmentPayload(
          weather: MountainWeatherSummary(
            elevationM: 2100,
            temperatureC: 2,
            apparentTempC: -3,
            windGustsKmh: 18,
            ridgeWindPeakKmh: 25,
            ridgeWindSeverity: 'none',
            freezingLevelM: 1800,
            freezingOnTrail: true,
            snowDepthCm: 10,
            thunderstormRisk: false,
            attribution: 'Open-Meteo',
            daily: [
              for (var i = 0; i < 7; i++)
                DailyWeatherForecast(
                  date: '2026-11-${20 + i}',
                  weatherCode: i % 4,
                  tMaxC: 2.0 - i,
                  tMinC: -10.0 - i,
                  hasMinTemp: true,
                  precipMm: 0,
                ),
            ],
          ),
        );

        await tester.pumpWidget(
          _appShell(
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TrailWeatherLightCard(
                trailId: 't-7days',
                showsServerSections: true,
                isLiveSummaryEligible: true,
                showTodayStrip: false,
                initialEnvironmentData: payload,
                clock: () => DateTime(2026, 11, 20, 10, 0),
              ),
            ),
            scopeKey: const ValueKey('scope-weather-7d'),
            overrides: [apiProvider.overrideWithValue(Dio())],
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(SingleChildScrollView), findsNothing);
        for (var i = 0; i < 7; i++) {
          final dayFinder = find.byKey(ValueKey('trail-weather-day-$i'));
          expect(dayFinder, findsOneWidget);
          final rect = tester.getRect(dayFinder);
          expect(rect.left, greaterThanOrEqualTo(20));
          expect(rect.right, lessThanOrEqualTo(370));
        }
      },
    );

    testWidgets('TrailDayPeriodsCard shows zăpadă at sub-zero temperature', (
      tester,
    ) async {
      await tester.pumpWidget(
        _appShell(
          TrailDayPeriodsCard(
            periods: const [
              DayPeriodWeatherSummary(
                period: MountainDayPeriod.overnight,
                tempMinC: -6,
                tempMaxC: -2,
                maxWindGustKmh: 21,
                precipMm: 3.4,
                precipProbabilityPct: 90,
                hasData: true,
              ),
            ],
          ),
          scopeKey: const ValueKey('scope-periods-snow'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('90% · 3,4 mm zăpadă'), findsOneWidget);
    });
  });
}
