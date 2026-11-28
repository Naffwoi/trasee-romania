import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
// ignore_for_file: depend_on_referenced_packages, implementation_imports
import 'package:maplibre_platform_interface/maplibre_platform_interface.dart'
    as mpi;
import 'package:hiiko/components/trail/avalanche_exposure_summary_banner.dart';
import 'package:hiiko/components/trail/trail_day_periods_card.dart';
import 'package:hiiko/components/trail/trail_how_it_rides_card.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/route_planner_screen.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/services/surface_verdict_repository.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

import '../map/map_test_harness.dart';

Widget _wrapCard({
  required TrailRideVerdict verdict,
  Locale locale = const Locale('en'),
  double width = 360,
  double textScale = 1.0,
  ValueChanged<SurfaceFirmness>? onVoteSelected,
  bool isSubmitting = false,
  SurfaceFirmness? selectedFirmness,
  bool initiallyExpandedPicker = false,
  ThemeData? theme,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme:
        theme ??
        ThemeData.light().copyWith(extensions: const [OutdoorTokens.light()]),
    builder: (context, child) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: Scaffold(
      body: Align(
        alignment: Alignment.topLeft,
        child: SizedBox(
          width: width,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: TrailHowItRidesCard(
              verdict: verdict,
              onVoteSelected: onVoteSelected,
              isSubmitting: isSubmitting,
              selectedFirmness: selectedFirmness,
              initiallyExpandedPicker: initiallyExpandedPicker,
            ),
          ),
        ),
      ),
    ),
  );
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => UserEntity(
    id: 'user-1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-1',
    username: 'tester',
    preferredUsername: 'tester',
    email: 'tester@example.com',
    iri: 'https://example.com/u/tester',
    serverUrl: 'https://example.com',
    created: DateTime(2024),
    updated: DateTime(2024),
    avatar: null,
  );
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _StubCommentNotifier extends CommentNotifier {
  @override
  Future<List<Comment>> build(String trailId) async => const [];
}

class _StubSummitLogNotifier extends SummitLogListNotifier {
  @override
  Future<List<SummitLog>> build(String trailId) async => const [];
}

class _FakeProxy extends Fake implements TileProxyServer {
  _FakeProxy(this.terrainDemGrid);

  @override
  DemTileGrid? terrainDemGrid;
}

class _RecordingSurfaceVerdictRepo extends SurfaceVerdictRepository {
  _RecordingSurfaceVerdictRepo()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://example.com/api/v1')),
        directoryProvider: () async => null,
        tokenLoader: () async => 'test-token',
      );

  final List<({String trailId, SurfaceFirmness firmness, bool cramponsNeeded})>
  submittedVotes = [];

  @override
  Future<TrailRideVerdict> submitVote(
    String trailId, {
    required SurfaceFirmness firmness,
    double? snowDepthCm,
    bool cramponsNeeded = false,
  }) async {
    submittedVotes.add((
      trailId: trailId,
      firmness: firmness,
      cramponsNeeded: cramponsNeeded,
    ));
    return TrailRideVerdict(
      trailId: trailId,
      firmness: firmness,
      firmnessScores: <SurfaceFirmness, double>{firmness: 1.0},
      recentVotesCount: 3,
      isWeatherEstimated: false,
      cramponsRecommended: cramponsNeeded || firmness == SurfaceFirmness.icy,
    );
  }
}

class _MockApiAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.contains('/summary')) {
      return ResponseBody.fromString(
        jsonEncode({
          'trailId': 'trail-k2',
          'activeHikers30m': 0,
          'reports': const [],
          'envHazards': const [],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(const <String, dynamic>{}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingTourPublish extends TourPublish {
  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  @override
  Future<PublishOutcome> publishTour(TourPublishRequest r) async =>
      PublishOutcome.sent;
}

class _FakeStyle extends ml.StyleController {
  @override
  Future<void> addSource(ml.Source source) async {}

  @override
  Future<void> addLayer(
    ml.StyleLayer layer, {
    String? belowLayerId,
    String? aboveLayerId,
    int? atIndex,
  }) async {}

  @override
  Future<void> updateGeoJsonSource({
    required String id,
    required String data,
  }) async {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlannerMapState extends mpi.MapLibreMapState {
  static _FakePlannerMapState? current;

  final fakeStyle = _FakeStyle();
  final controller = FakeMapController();

  @override
  ml.StyleController? get style => fakeStyle;

  @override
  void initState() {
    super.initState();
    current = this;
    camera = cameraFor();
    isInitialized = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.onMapCreated?.call(this);
      widget.onStyleLoaded?.call(fakeStyle);
    });
  }

  void click(ml.Geographic p) => widget.onEvent?.call(
    ml.MapEventClick(point: p, screenPoint: FakeMapController.project(p)),
  );

  @override
  Widget buildPlatformWidget(BuildContext context) => const SizedBox.expand();

  @override
  ml.MapCamera getCamera() => camera!;

  @override
  Offset toScreenLocation(ml.Geographic g) => controller.toScreenLocation(g);

  @override
  ml.Geographic toLngLat(Offset o) => controller.toLngLat(o);

  @override
  List<Offset> toScreenLocations(List<ml.Geographic> l) =>
      controller.toScreenLocations(l);

  @override
  List<ml.RenderedFeature> featuresAtPoint(
    Offset point, {
    List<String>? layerIds,
  }) => const [];

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakePlannerPlatform extends mpi.MapLibrePlatform {
  @override
  mpi.MapLibreMapState createWidgetState() => _FakePlannerMapState();
}

class _PlannerFakeApi extends Api {
  @override
  Dio build() {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
    dio.httpClientAdapter = _MockApiAdapter();
    return dio;
  }
}

void main() {
  group('TrailHowItRidesCard', () {
    testWidgets(
      'renders segmented firmness bar, dominant label, votes count, crampons and wind-hold advisories',
      (tester) async {
        const verdict = TrailRideVerdict(
          trailId: 'trail-1',
          firmness: SurfaceFirmness.icy,
          firmnessScores: <SurfaceFirmness, double>{
            SurfaceFirmness.powder: 0.1,
            SurfaceFirmness.packed: 0.25,
            SurfaceFirmness.granular: 0.15,
            SurfaceFirmness.icy: 0.4,
            SurfaceFirmness.wet: 0.1,
          },
          recentVotesCount: 7,
          isWeatherEstimated: false,
          cramponsRecommended: true,
          windHoldRisk: true,
          snowDepthCm: 45,
        );

        await tester.pumpWidget(_wrapCard(verdict: verdict));
        await tester.pumpAndSettle();

        final en = lookupAppLocalizations(const Locale('en'));
        expect(
          find.byKey(const ValueKey('trail-how-it-rides-card')),
          findsOneWidget,
        );
        expect(find.text(en.rideVerdictTitle), findsOneWidget);
        expect(find.text(en.rideVerdictFirmnessIcy), findsOneWidget);
        expect(find.text(en.rideVerdictVotesCount(7)), findsOneWidget);
        expect(find.text(en.rideVerdictNotEnoughData), findsNothing);
        expect(find.text(en.rideVerdictCramponsAdvisory), findsOneWidget);
        expect(find.text(en.rideVerdictWindHoldRisk), findsOneWidget);
        expect(
          find.byKey(const ValueKey('ride-verdict-firmness-bar')),
          findsOneWidget,
        );
        for (final firmness in const [
          SurfaceFirmness.powder,
          SurfaceFirmness.packed,
          SurfaceFirmness.granular,
          SurfaceFirmness.icy,
          SurfaceFirmness.wet,
        ]) {
          expect(
            find.byKey(ValueKey('ride-verdict-segment-${firmness.wireValue}')),
            findsOneWidget,
          );
        }
      },
    );

    testWidgets(
      'shows rideVerdictNotEnoughData when weather-estimated or fewer than 2 votes',
      (tester) async {
        const estimatedVerdict = TrailRideVerdict(
          trailId: 'trail-2',
          firmness: SurfaceFirmness.packed,
          recentVotesCount: 4,
          isWeatherEstimated: true,
          cramponsRecommended: false,
          windHoldRisk: false,
        );

        await tester.pumpWidget(_wrapCard(verdict: estimatedVerdict));
        await tester.pumpAndSettle();

        final en = lookupAppLocalizations(const Locale('en'));
        expect(find.text(en.rideVerdictNotEnoughData), findsOneWidget);
        expect(find.text(en.rideVerdictVotesCount(4)), findsNothing);
        expect(find.text(en.rideVerdictCramponsAdvisory), findsNothing);
        expect(find.text(en.rideVerdictWindHoldRisk), findsNothing);

        const singleVoteVerdict = TrailRideVerdict(
          trailId: 'trail-3',
          firmness: SurfaceFirmness.powder,
          recentVotesCount: 1,
          isWeatherEstimated: false,
        );
        await tester.pumpWidget(_wrapCard(verdict: singleVoteVerdict));
        await tester.pumpAndSettle();

        expect(find.text(en.rideVerdictNotEnoughData), findsOneWidget);
        expect(find.text(en.rideVerdictVotesCount(1)), findsNothing);
      },
    );

    testWidgets(
      'tapping rideVerdictVoteAction opens firmness picker and triggers callback on selection',
      (tester) async {
        SurfaceFirmness? selected;
        const verdict = TrailRideVerdict(
          trailId: 'trail-4',
          firmness: SurfaceFirmness.packed,
          firmnessScores: <SurfaceFirmness, double>{
            SurfaceFirmness.packed: 0.8,
            SurfaceFirmness.powder: 0.2,
          },
          recentVotesCount: 5,
          isWeatherEstimated: false,
        );

        await tester.pumpWidget(
          _wrapCard(
            verdict: verdict,
            onVoteSelected: (firmness) => selected = firmness,
          ),
        );
        await tester.pumpAndSettle();

        final en = lookupAppLocalizations(const Locale('en'));
        expect(
          find.byKey(const ValueKey('ride-verdict-chip-powder')),
          findsNothing,
        );

        await tester.tap(find.text(en.rideVerdictVoteAction));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('ride-verdict-chip-powder')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ride-verdict-chip-packed')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ride-verdict-chip-granular')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ride-verdict-chip-icy')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('ride-verdict-chip-wet')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('ride-verdict-chip-granular')),
        );
        await tester.pumpAndSettle();

        expect(selected, SurfaceFirmness.granular);
      },
    );

    for (final locale in const [Locale('en'), Locale('ro')]) {
      testWidgets(
        'renders cleanly at 320px width with textScale 1.3 and open picker in ${locale.languageCode} without overflow',
        (tester) async {
          tester.view.physicalSize = const Size(320, 720);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          const verdict = TrailRideVerdict(
            trailId: 'trail-320',
            firmness: SurfaceFirmness.icy,
            firmnessScores: <SurfaceFirmness, double>{
              SurfaceFirmness.powder: 0.15,
              SurfaceFirmness.packed: 0.20,
              SurfaceFirmness.granular: 0.15,
              SurfaceFirmness.icy: 0.35,
              SurfaceFirmness.wet: 0.15,
            },
            recentVotesCount: 12,
            isWeatherEstimated: false,
            cramponsRecommended: true,
            windHoldRisk: true,
          );

          await tester.pumpWidget(
            _wrapCard(
              verdict: verdict,
              locale: locale,
              width: 320,
              textScale: 1.3,
              initiallyExpandedPicker: true,
              onVoteSelected: (_) {},
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);

          final l10n = lookupAppLocalizations(locale);
          expect(find.text(l10n.rideVerdictTitle), findsOneWidget);
          expect(find.text(l10n.rideVerdictVoteAction), findsOneWidget);
          expect(find.text(l10n.rideVerdictVotesCount(12)), findsOneWidget);
          expect(find.text(l10n.rideVerdictCramponsAdvisory), findsOneWidget);
          expect(find.text(l10n.rideVerdictWindHoldRisk), findsOneWidget);
        },
      );
    }
  });

  group('K2-3 Screen Integrations', () {
    testWidgets(
      'TrailPanel mounts TrailHowItRidesCard, TrailDayPeriodsCard, and AvalancheExposureSummaryBanner and submits votes',
      (tester) async {
        final salvamontDs = SalvamontDataset.fromJson(
          jsonDecode(File('assets/data/salvamont_ro.json').readAsStringSync())
              as Map<String, dynamic>,
        );
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
          ..httpClientAdapter = _MockApiAdapter();
        final liveService = TrailLiveService(
          dio: dio,
          tokenLoader: () async =>
              '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
        );
        final recordingRepo = _RecordingSurfaceVerdictRepo();

        final gpx = Gpx()
          ..trks = [
            Trk(
              trksegs: [
                Trkseg(
                  trkpts: [
                    Wpt(lat: 45.4100, lon: 25.5300, ele: 1200),
                    Wpt(lat: 45.4150, lon: 25.5350, ele: 1650),
                  ],
                ),
              ],
            ),
          ];

        final trail = Trail.empty().copyWith(
          id: 'trail-k2',
          name: 'K2 Winter Route',
          lat: 45.4100,
          lon: 25.5300,
          syncState: TrailSyncState.synced,
          expand: TrailExpand(gpx: gpx),
        );

        final periods = DayPeriodWeatherAggregator.aggregate([
          HourlyWeatherPoint(
            time: DateTime(2026, 11, 26, 3),
            tempC: -4.0,
            windGustKmh: 30,
          ),
          HourlyWeatherPoint(
            time: DateTime(2026, 11, 26, 8),
            tempC: -1.0,
            windGustKmh: 35,
          ),
          HourlyWeatherPoint(
            time: DateTime(2026, 11, 26, 11),
            tempC: 2.0,
            windGustKmh: 60,
          ),
          HourlyWeatherPoint(
            time: DateTime(2026, 11, 26, 14),
            tempC: 1.0,
            windGustKmh: 40,
          ),
        ]);

        final demGrid = DemTileGrid(
          customSampler: (lat, _) => 1500.0 + (lat - 45.41) * 111320.0 * 0.7,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              unitProvider.overrideWithValue('metric'),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              trailSyncProvider.overrideWith(_StubTrailSync.new),
              signedInGuestTrailsProvider.overrideWithValue(const []),
              foreignGuestLocalIdsProvider.overrideWithValue(const {}),
              apiProvider.overrideWithValue(dio),
              trailLiveServiceProvider.overrideWithValue(liveService),
              salvamontDatasetProvider.overrideWith((ref) async => salvamontDs),
              commentProvider('trail-k2').overrideWith(_StubCommentNotifier.new),
              summitLogListProvider(
                'trail-k2',
              ).overrideWith(_StubSummitLogNotifier.new),
              trailLeaderboardProvider(
                'trail-k2',
                LeaderboardPeriod.month,
              ).overrideWith(
                (ref) async => const TrailLeaderboard(
                  trailId: 'trail-k2',
                  period: LeaderboardPeriod.month,
                  totalAscents: 0,
                ),
              ),
              trailNearbyPlacesProvider.overrideWith(
                (ref, req) async => const TrailNearbyPlaces(),
              ),
              tileProxyServerProvider.overrideWithValue(_FakeProxy(demGrid)),
              surfaceVerdictRepositoryProvider.overrideWithValue(recordingRepo),
              trailRideVerdictProvider('trail-k2').overrideWith(
                (ref) async => const TrailRideVerdict(
                  trailId: 'trail-k2',
                  firmness: SurfaceFirmness.powder,
                  firmnessScores: <SurfaceFirmness, double>{
                    SurfaceFirmness.powder: 0.7,
                    SurfaceFirmness.packed: 0.3,
                  },
                  recentVotesCount: 4,
                  isWeatherEstimated: false,
                ),
              ),
              trailDayPeriodsProvider((
                lat: 45.4150,
                lon: 25.5350,
                elevationM: 1650.0,
              )).overrideWith((ref) async => periods),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: Scaffold(
                body: TrailPanel(
                  trail: trail,
                  scrollController: scroll,
                  embedNativeMap: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(TrailHowItRidesCard), findsOneWidget);
        expect(find.byType(TrailDayPeriodsCard), findsOneWidget);
        expect(find.byType(AvalancheExposureSummaryBanner), findsOneWidget);

        final voteBtn = find.byKey(
          const ValueKey('trail-how-it-rides-vote-btn'),
        );
        await tester.ensureVisible(voteBtn);
        await tester.tap(voteBtn);
        await tester.pumpAndSettle();

        final icyChip = find.byKey(const ValueKey('ride-verdict-chip-icy'));
        await tester.ensureVisible(icyChip);
        await tester.tap(icyChip);
        await tester.pumpAndSettle();

        expect(recordingRepo.submittedVotes, hasLength(1));
        expect(recordingRepo.submittedVotes.single.trailId, 'trail-k2');
        expect(
          recordingRepo.submittedVotes.single.firmness,
          SurfaceFirmness.icy,
        );
        expect(recordingRepo.submittedVotes.single.cramponsNeeded, isTrue);
      },
    );

    testWidgets(
      'TourDoneScreen shows snow firmness quick-vote chips in winter mode and dispatches vote safely',
      (tester) async {
        final recordingRepo = _RecordingSurfaceVerdictRepo();
        final fakePublish = _RecordingTourPublish();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tourPublishProvider.overrideWith(() => fakePublish),
              tourPeakFinderProvider.overrideWithValue(
                OfflinePeakFinder.fromPeaks(const []),
              ),
              preferredSportModeProvider.overrideWithValue(
                ActivitySportMode.skiTouring,
              ),
              surfaceVerdictRepositoryProvider.overrideWithValue(recordingRepo),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: TourDoneScreen(
                args: TourDoneArgs(
                  localId: 'local-winter-1',
                  originalTrailId: 'trail-winter-99',
                  trailName: 'Sinaia Couloir',
                  stats: const NavigationStats(
                    distanceMeters: 6200,
                    elapsed: Duration(hours: 2, minutes: 15),
                    elevationGainMeters: 780,
                    elevationLossMeters: 780,
                  ),
                  startedAt: DateTime.utc(2026, 1, 20, 8, 0),
                  endedAt: DateTime.utc(2026, 1, 20, 10, 15),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('tour-done-snow-firmness-card')),
          findsOneWidget,
        );

        final chip = find.byKey(const ValueKey('tour-done-snow-chip-powder'));
        await tester.ensureVisible(chip);
        await tester.tap(chip);
        await tester.pumpAndSettle();

        expect(recordingRepo.submittedVotes, hasLength(1));
        expect(recordingRepo.submittedVotes.single.trailId, 'trail-winter-99');
        expect(
          recordingRepo.submittedVotes.single.firmness,
          SurfaceFirmness.powder,
        );
      },
    );

    testWidgets(
      'RoutePlannerScreen mounts AvalancheExposureSummaryBanner when route segments and DemTileGrid exist',
      (tester) async {
        mpi.MapLibrePlatform.instance = _FakePlannerPlatform();
        tester.view.physicalSize = const Size(1080, 2000);
        tester.view.devicePixelRatio = 2.0;
        addTearDown(tester.view.reset);

        final origin = const ml.Geographic(lat: 45.5, lon: 25.5);
        final end = const ml.Geographic(lat: 45.505, lon: 25.505);
        final tan35 = math.tan(35.0 * math.pi / 180.0);
        final demGrid = DemTileGrid(
          customSampler: (lat, _) =>
              2000.0 - (lat - origin.lat) * 111320.0 * tan35,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              apiProvider.overrideWith(_PlannerFakeApi.new),
              mapStyleJsonProvider.overrideWith((ref) => '{}'),
              unitProvider.overrideWithValue('metric'),
              liveLocationProvider.overrideWith((ref) => const Stream.empty()),
              tileProxyServerProvider.overrideWithValue(_FakeProxy(demGrid)),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('en'),
              home: RoutePlannerScreen(
                travelProfile: 'pedestrian',
                initialCenter: origin,
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.pump();
        await tester.pump();

        _FakePlannerMapState.current!.click(origin);
        await tester.pump();
        _FakePlannerMapState.current!.click(end);
        await tester.pump();
        for (var i = 0; i < 3; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 40)),
          );
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump(const Duration(seconds: 2));

        expect(find.byType(AvalancheExposureSummaryBanner), findsOneWidget);
        final en = lookupAppLocalizations(const Locale('en'));
        expect(find.text(en.avalancheExposureTitle), findsOneWidget);
      },
    );
  });
}
