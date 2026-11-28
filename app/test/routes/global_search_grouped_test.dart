import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/map_trails_sheet.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/components/search/search_result_tiles.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/search_history_item.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/search/global_search_provider.dart';
import 'package:hiiko/provider/search/search_history_provider.dart';
import 'package:hiiko/routes/global_search_screen.dart';
import 'package:hiiko/util/journal/massifs.dart';

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubSearchHistory extends SearchHistoryNotifier {
  _StubSearchHistory(this._items);
  final List<SearchHistoryItem> _items;

  @override
  List<SearchHistoryItem> build() => _items;

  @override
  void record(SearchHistoryItem item) {}

  @override
  void remove(Iterable<SearchHistoryItem> items) {}
}

class _StubPositionStream extends ForegroundPositionStream {
  _StubPositionStream(this._fix);
  final LocationMarkerPosition? _fix;

  @override
  LocationMarkerPosition? get latestFix => _fix;

  @override
  Stream<LocationMarkerPosition?> build() => Stream.value(_fix);
}

class _MockSearchAdapter implements HttpClientAdapter {
  _MockSearchAdapter({
    required this.trailHits,
    required this.massifTrainHits,
    required this.geocodingFeatures,
  });

  final List<Map<String, dynamic>> trailHits;
  final List<Map<String, dynamic>> massifTrainHits;
  final List<Map<String, dynamic>> geocodingFeatures;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final path = options.path;
    final Object body;
    if (path == '/search/trails') {
      final data = options.data as Map<String, dynamic>? ?? const {};
      final q = (data['q'] as String? ?? '').trim();
      body = {'hits': q.isEmpty ? massifTrainHits : trailHits};
    } else if (path == '/search/lists') {
      body = {'hits': <dynamic>[]};
    } else if (path == '/geocoding/search') {
      body = {'type': 'FeatureCollection', 'features': geocodingFeatures};
    } else if (path == '/search/actor') {
      body = {'hits': <dynamic>[]};
    } else {
      body = <String, dynamic>{};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

TrailSearchResult _trail({
  required String id,
  required String name,
  double lat = 45.41,
  double lon = 25.49,
  bool trainAccessible = false,
  String railStationName = '',
  double? railStationLat,
  double? railStationLon,
}) => TrailSearchResult(
  id: id,
  author: 'a1',
  authorName: 'Ana',
  authorAvatar: '',
  name: name,
  description: '',
  location: 'Munții Bucegi',
  distance: 8100,
  elevationGain: 950,
  elevationLoss: 950,
  duration: 14400,
  difficulty: 1,
  completed: false,
  date: 1700000000,
  created: 1700000000,
  public: true,
  thumbnail: '',
  likeCount: 0,
  gpx: '',
  geo: GeoLocation(lat: lat, lng: lon),
  trainAccessible: trainAccessible,
  railStationName: railStationName,
  railStationLat: railStationLat,
  railStationLon: railStationLon,
);

Map<String, dynamic> _trailJson({
  required String id,
  required String name,
  double lat = 45.41,
  double lon = 25.49,
  bool trainAccessible = false,
  String railStationName = '',
  double? railStationLat,
  double? railStationLon,
}) => {
  'id': id,
  'author': 'a1',
  'author_name': 'Ana',
  'author_avatar': '',
  'name': name,
  'description': '',
  'location': 'Munții Bucegi',
  'distance': 8100.0,
  'elevation_gain': 950.0,
  'elevation_loss': 950.0,
  'duration': 14400.0,
  'difficulty': 1,
  'completed': false,
  'date': 1700000000,
  'created': 1700000000,
  'public': true,
  'thumbnail': '',
  'like_count': 0,
  'gpx': '',
  '_geo': {'lat': lat, 'lng': lon},
  'train_accessible': trainAccessible,
  'rail_station_name': railStationName,
  'rail_station_lat': railStationLat,
  'rail_station_lon': railStationLon,
};

void main() {
  group('VF2-1 B01 grouping helpers', () {
    test('searchLocalMassifs matches diacritic-insensitively', () {
      final fagaras = searchLocalMassifs(kDefaultRomaniaMassifs, 'fagaras');
      expect(fagaras.map((m) => m.id), ['fagaras']);

      final bucegi = searchLocalMassifs(kDefaultRomaniaMassifs, 'Bucegi');
      expect(bucegi.map((m) => m.id), ['bucegi']);
    });

    test('collectStationsFromTrails deduplicates and counts trails', () {
      final stations = collectStationsFromTrails([
        _trail(
          id: 't1',
          name: 'T1',
          trainAccessible: true,
          railStationName: 'Bușteni',
          railStationLat: 45.4159,
          railStationLon: 25.5374,
        ),
        _trail(
          id: 't2',
          name: 'T2',
          trainAccessible: true,
          railStationName: 'Busteni',
          railStationLat: 45.4159,
          railStationLon: 25.5374,
        ),
        _trail(
          id: 't3',
          name: 'T3',
          trainAccessible: true,
          railStationName: 'Sinaia',
          railStationLat: 45.3526,
          railStationLon: 25.5528,
        ),
      ]);
      expect(stations.length, 2);
      expect(stations.first.name, 'Bușteni');
      expect(stations.first.trailCount, 2);
      expect(stations.last.trailCount, 1);
    });

    test('isCabinGeocodingResult classifies huts and excludes shops', () {
      expect(
        isCabinGeocodingResult(
          const LocationSearchResult(
            name: 'Cabana Babele',
            description: 'Prahova',
            lat: 45.406,
            lon: 25.472,
            category: 'tourism',
            type: 'alpine_hut',
          ),
        ),
        isTrue,
      );
      expect(
        isCabinGeocodingResult(
          const LocationSearchResult(
            name: 'Bucegi Market',
            description: 'Piatra Neamț',
            lat: 46.93,
            lon: 26.36,
            category: 'shop',
            type: 'general',
          ),
        ),
        isFalse,
      );
    });
  });

  group('VF2-1 B01 GlobalSearchScreen grouped UI', () {
    testWidgets(
      'renders Recente, Masive, Cabane, Gări, Trasee in canvas order with right-aligned Romanian distances',
      (tester) async {
        final dio = Dio(BaseOptions(baseUrl: 'https://server.example/api/v1'));
        dio.httpClientAdapter = _MockSearchAdapter(
          trailHits: [
            _trailJson(id: 'tr1', name: 'Cota 1400 – Vârful cu Dor'),
          ],
          massifTrainHits: [
            _trailJson(
              id: 'tr-rail-1',
              name: 'Bușteni – Babele',
              trainAccessible: true,
              railStationName: 'Bușteni',
              railStationLat: 45.41588,
              railStationLon: 25.53736,
            ),
          ],
          geocodingFeatures: [
            {
              'properties': {
                'name': 'Cabana Babele',
                'category': 'tourism',
                'type': 'alpine_hut',
                'address': {'state': 'Prahova', 'country': 'România'},
              },
              'geometry': {
                'coordinates': [25.47191, 45.40640],
              },
            },
          ],
        );

        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWithValue(dio),
            massifCatalogProvider.overrideWith(
              (ref) async => kDefaultRomaniaMassifs,
            ),
            searchHistoryProvider.overrideWith(
              () => _StubSearchHistory([
                TrailHistoryItem(_trail(id: 'hist-1', name: 'Canionul 7 Scări')),
              ]),
            ),
            foregroundPositionStreamProvider.overrideWith(
              () => _StubPositionStream(
                const LocationMarkerPosition(
                  latitude: 45.4180,
                  longitude: 25.5310,
                  accuracy: 10,
                ),
              ),
            ),
            unitProvider.overrideWithValue('metric'),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: GlobalSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('search-screen-input')),
          'Bucegi',
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        final recentTop = tester.getTopLeft(find.text('Recente')).dy;
        final massifsTop = tester.getTopLeft(find.text('Masive')).dy;
        final cabinsTop = tester.getTopLeft(find.text('Cabane')).dy;
        final stationsTop = tester.getTopLeft(find.text('Gări')).dy;
        final trailsTop = tester.getTopLeft(find.text('Trasee')).dy;

        expect(recentTop, lessThan(massifsTop));
        expect(massifsTop, lessThan(cabinsTop));
        expect(cabinsTop, lessThan(stationsTop));
        expect(stationsTop, lessThan(trailsTop));

        expect(find.byType(SearchMassifTile), findsOneWidget);
        expect(find.byType(SearchCabinTile), findsOneWidget);
        expect(find.byType(SearchStationTile), findsOneWidget);
        expect(find.text('Gara Bușteni'), findsOneWidget);
        expect(find.text('4,8 km'), findsOneWidget);
        expect(find.textContaining(RegExp(r'^5[45]\d m$')), findsOneWidget);
      },
    );

    testWidgets(
      'omits Cabane and Recente sections when neither has data',
      (tester) async {
        final dio = Dio(BaseOptions(baseUrl: 'https://server.example/api/v1'));
        dio.httpClientAdapter = _MockSearchAdapter(
          trailHits: [
            _trailJson(id: 'tr1', name: 'Cota 1400 – Vârful cu Dor'),
          ],
          massifTrainHits: const [],
          geocodingFeatures: const [],
        );

        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWithValue(dio),
            massifCatalogProvider.overrideWith(
              (ref) async => kDefaultRomaniaMassifs,
            ),
            searchHistoryProvider.overrideWith(() => _StubSearchHistory(const [])),
            foregroundPositionStreamProvider.overrideWith(
              () => _StubPositionStream(null),
            ),
            unitProvider.overrideWithValue('metric'),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: GlobalSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('search-screen-input')),
          'Bucegi',
        );
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        expect(find.text('Recente'), findsNothing);
        expect(find.text('Cabane'), findsNothing);
        expect(find.text('Gări'), findsNothing);
        expect(find.text('Masive'), findsOneWidget);
        expect(find.text('Trasee'), findsOneWidget);
      },
    );

    test('computeMapSheetSizes keeps peek sheet compact above capsule', () {
      final sizes = computeMapSheetSizes(
        screenHeight: 874,
        shellBottom: 114,
        topInset: 59,
      );
      expect(sizes.mediumSize * 874, closeTo(352, 1));
    });
  });
}
