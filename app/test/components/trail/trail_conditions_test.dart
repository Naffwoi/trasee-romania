import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/trail_leaderboard_provider.dart';
import 'package:hiiko/provider/trail/trail_nearby_places_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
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

class _NoopApiAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{}),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _SummaryAdapter implements HttpClientAdapter {
  _SummaryAdapter(this._payloads);

  final List<Map<String, Object?>> _payloads;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final idx = requestCount < _payloads.length
        ? requestCount
        : _payloads.length - 1;
    requestCount++;
    return ResponseBody.fromString(
      jsonEncode(_payloads[idx]),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

TrailLiveService _makeService(_SummaryAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
    ..httpClientAdapter = adapter;
  return TrailLiveService(
    dio: dio,
    tokenLoader: () async =>
        '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
  );
}

Widget _panelHarness({
  required Trail trail,
  required ScrollController scrollController,
  required TrailLiveService liveService,
  Locale locale = const Locale('ro'),
}) {
  final noopDio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
    ..httpClientAdapter = _NoopApiAdapter();

  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_StubAuth.new),
      unitProvider.overrideWithValue('metric'),
      onlineStatusProvider.overrideWith(_StubOnline.new),
      trailSyncProvider.overrideWith(_StubTrailSync.new),
      apiProvider.overrideWithValue(noopDio),
      trailLiveServiceProvider.overrideWithValue(liveService),
      commentProvider(trail.id).overrideWith(_StubCommentNotifier.new),
      summitLogListProvider(trail.id).overrideWith(_StubSummitLogNotifier.new),
      trailLeaderboardProvider(
        trail.id,
        LeaderboardPeriod.month,
      ).overrideWith(
        (ref) async => TrailLeaderboard(
          trailId: trail.id,
          period: LeaderboardPeriod.month,
          totalAscents: 0,
        ),
      ),
      trailNearbyPlacesProvider.overrideWith(
        (ref, req) async => TrailNearbyPlaces.empty,
      ),
      salvamontDatasetProvider.overrideWith(
        (ref) async => const SalvamontDataset(
          version: 1,
          emergency112: '112',
          nationalDispatchPhone: '+40725826668',
          nationalDispatchLabel: 'Salvamont 0725 826 668',
          services: {},
          points: [],
        ),
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(
        body: TrailPanel(trail: trail, scrollController: scrollController),
      ),
    ),
  );
}

void main() {
  group('TrailLiveSummary.envHazards parsing (H2 BC)', () {
    test(
      'parses envHazards list and stays backward-compatible when absent',
      () {
        final withoutHazards = TrailLiveSummary.fromJson(<String, dynamic>{
          'trailId': 'tr-1',
          'activeHikers30m': 0,
        });
        expect(withoutHazards.envHazards, isEmpty);

        final withHazards = TrailLiveSummary.fromJson(<String, dynamic>{
          'trailId': 'tr-1',
          'activeHikers30m': 2,
          'envHazards': <Object?>[
            <String, Object?>{
              'id': 'hz-1',
              'source': 'nasa_firms',
              'hazardType': 'wildfire',
              'severity': 'danger',
              'title': 'Incendiu de vegetație la 1.2 km',
              'lat': 45.44,
              'lon': 25.45,
              'radiusM': 1200,
              'detectedAt': '2026-11-19T08:00:00Z',
              'expiresAt': '2026-11-20T08:00:00Z',
            },
            <String, Object?>{
              'id': 'hz-2',
              'source': 'gfw_dist_alert',
              'hazard_type': 'forest_disturbance',
              'severity': 'warning',
              'title': 'Doborâturi de vânt recente',
            },
          ],
        });

        expect(withHazards.envHazards, hasLength(2));
        expect(withHazards.envHazards[0].id, 'hz-1');
        expect(withHazards.envHazards[0].hazardType, 'wildfire');
        expect(withHazards.envHazards[0].severity, 'danger');
        expect(
          withHazards.envHazards[0].title,
          'Incendiu de vegetație la 1.2 km',
        );
        expect(withHazards.envHazards[1].hazardType, 'forest_disturbance');
        expect(withHazards.envHazards[1].title, 'Doborâturi de vânt recente');

        final copied = withHazards.copyWith(activeHikers30m: 5);
        expect(copied.envHazards, hasLength(2));
      },
    );
  });

  group('TrailPanel trail conditions section (H1 + H2 BC + D2)', () {
    final syncedTrail = Trail.empty().copyWith(
      id: 'trail-bucegi',
      name: 'Bușteni - Cabana Omu',
      expand: null,
      photos: const [],
      localPhotos: const [],
      description: '',
      category: null,
      syncState: TrailSyncState.synced,
      lat: 45.44,
      lon: 25.45,
    );

    testWidgets(
      'reuses single summary call for badge (Nimeni acum at 0) and renders TrailConditionsSection with located reports + envHazards',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        final now = DateTime.now().toUtc();
        final future = now.add(const Duration(hours: 6)).toIso8601String();
        final adapter = _SummaryAdapter([
          <String, Object?>{
            'trailId': 'trail-bucegi',
            'activeHikers30m': 0,
            'reports': <Object?>[
              <String, Object?>{
                'id': 'r-1',
                'category': 'bear',
                'isPermanent': false,
                'note': 'Urme de urs la izvor',
                'lat': 45.44,
                'lon': 25.45,
                'alongTrackM': 1400,
                'lastConfirmedAt': now
                    .subtract(const Duration(minutes: 10))
                    .toIso8601String(),
                'expiresAt': future,
              },
              <String, Object?>{
                'id': 'r-2',
                'category': 'fallen_tree_terrain',
                'isPermanent': false,
                'note': 'Brad căzut pe potecă',
                'lat': 45.44,
                'lon': 25.45,
                'alongTrackM': 2800,
                'lastConfirmedAt': now
                    .subtract(const Duration(minutes: 30))
                    .toIso8601String(),
                'expiresAt': future,
              },
              <String, Object?>{
                'id': 'r-3',
                'category': 'spring',
                'isPermanent': true,
                'note': 'Izvor cu debit bun',
                'lat': 45.44,
                'lon': 25.45,
                'lastConfirmedAt': now
                    .subtract(const Duration(hours: 1))
                    .toIso8601String(),
              },
            ],
            'envHazards': <Object?>[
              <String, Object?>{
                'id': 'hz-fire',
                'hazardType': 'wildfire',
                'severity': 'danger',
                'title': 'Incendiu de vegetație în apropiere',
              },
            ],
          },
        ]);

        await tester.pumpWidget(
          _panelHarness(
            trail: syncedTrail,
            scrollController: scroll,
            liveService: _makeService(adapter),
            locale: const Locale('ro'),
          ),
        );
        await tester.pumpAndSettle();

        // Single /live/trail/{id}/summary call shared by badge and conditions!
        expect(adapter.requestCount, 1);

        // H1: showWhenZero is true on trail detail -> Nimeni acum
        expect(find.text('Nimeni acum'), findsOneWidget);

        // D2: TrailConditionsSection renders trail-conditions-today + located chips + envHazards
        expect(
          find.byKey(const ValueKey('trail-conditions-today')),
          findsOneWidget,
        );
        expect(find.text('Starea traseului azi'), findsOneWidget);
        expect(find.textContaining('la km 1,4'), findsOneWidget);
        expect(find.textContaining('la km 2,8'), findsOneWidget);
        expect(find.text('Incendiu de vegetație în apropiere'), findsOneWidget);
      },
    );

    testWidgets(
      'hides trail conditions section when reports, comments, and envHazards are all empty',
      (tester) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);

        final adapter = _SummaryAdapter([
          <String, Object?>{
            'trailId': 'trail-bucegi',
            'activeHikers30m': 0,
            'reports': const <Object?>[],
            'envHazards': const <Object?>[],
          },
        ]);

        await tester.pumpWidget(
          _panelHarness(
            trail: syncedTrail,
            scrollController: scroll,
            liveService: _makeService(adapter),
            locale: const Locale('ro'),
          ),
        );
        await tester.pumpAndSettle();

        expect(adapter.requestCount, 1);
        expect(find.text('Nimeni acum'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('trail-conditions-today')),
          findsNothing,
        );
        expect(find.text('Starea traseului azi'), findsNothing);
      },
    );
  });
}
