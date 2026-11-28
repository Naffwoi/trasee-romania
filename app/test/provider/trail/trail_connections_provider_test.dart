import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/trail/page/trail_connections_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_connections_provider.dart';
import 'package:hiiko/util/geo/polyline.dart';

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter({this.throwNetworkError = false});

  final bool throwNetworkError;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (throwNetworkError) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: 'offline',
      );
    }
    return ResponseBody.fromString(
      jsonEncode({
        'hits': [
          {
            'id': 'trail-next-1',
            'name': 'Cabana Caraiman',
            'lat': 45.4201,
            'lon': 25.4901,
            'distance': 4200,
            'duration': 5400,
            'polyline': '',
            'train_accessible': false,
            'rail_station_name': '',
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Gpx _sampleGpx(double endLat, double endLon) {
  final gpx = Gpx();
  gpx.trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(lat: 45.4000, lon: 25.5000),
            Wpt(lat: endLat, lon: endLon),
          ],
        ),
      ],
    ),
  ];
  return gpx;
}

Widget _wrapCard(Trail trail, Dio dio) {
  return ProviderScope(
    overrides: [
      unitProvider.overrideWithValue('metric'),
      apiProvider.overrideWithValue(dio),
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
      home: Scaffold(body: TrailConnectionsCard(trail: trail)),
    ),
  );
}

void main() {
  testWidgets(
    'request has 4 bbox clauses, polyline in attributesToRetrieve, and no map query param',
    (tester) async {
      final adapter = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;
      final trail = Trail.empty().copyWith(
        id: 'trail-self',
        name: 'Valea Cerbului',
        expand: TrailExpand(gpx: _sampleGpx(45.4200, 25.4900)),
      );

      await tester.pumpWidget(_wrapCard(trail, dio));
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(1));
      final req = adapter.requests.single;
      expect(req.path, '/search/trails');
      expect(req.queryParameters.containsKey('map'), isFalse);

      final body = req.data as Map<String, dynamic>;
      final options = body['options'] as Map<String, dynamic>;
      final filter = List<String>.from(options['filter'] as List);
      expect(filter, hasLength(4));
      expect(filter[0], startsWith('min_lat <= '));
      expect(filter[1], startsWith('max_lat >= '));
      expect(filter[2], startsWith('min_lon <= '));
      expect(filter[3], startsWith('max_lon >= '));

      final attrs = List<String>.from(options['attributesToRetrieve'] as List);
      expect(attrs, contains('polyline'));
    },
  );

  testWidgets('network error yields empty list (renders nothing)', (
    tester,
  ) async {
    final adapter = _RecordingAdapter(throwNetworkError: true);
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
      ..httpClientAdapter = adapter;
    final trail = Trail.empty().copyWith(
      id: 'trail-self',
      name: 'Valea Cerbului',
      expand: TrailExpand(gpx: _sampleGpx(45.4200, 25.4900)),
    );

    await tester.pumpWidget(_wrapCard(trail, dio));
    await tester.pumpAndSettle();

    expect(adapter.requests, hasLength(1));
    expect(find.byKey(const ValueKey('trail-connections-title')), findsNothing);
  });

  testWidgets(
    'reading connections for trail and trail.copyWith(likeCount: 9) performs one request',
    (tester) async {
      final adapter = _RecordingAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;
      final trail = Trail.empty().copyWith(
        id: 'trail-self',
        name: 'Valea Cerbului',
        likeCount: 1,
        expand: TrailExpand(gpx: _sampleGpx(45.4200, 25.4900)),
      );
      final updatedTrail = trail.copyWith(likeCount: 9);

      final trailNotifier = ValueNotifier<Trail>(trail);
      addTearDown(trailNotifier.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            unitProvider.overrideWithValue('metric'),
            apiProvider.overrideWithValue(dio),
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
              body: ValueListenableBuilder<Trail>(
                valueListenable: trailNotifier,
                builder: (_, current, _) => TrailConnectionsCard(trail: current),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      trailNotifier.value = updatedTrail;
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(1));
    },
  );

  test(
    'TrailConnectionsRequest rounds coordinates to 5 decimals for equality',
    () {
      const a = TrailConnectionsRequest(
        trailId: 't1',
        endLat: 45.420001,
        endLon: 25.490002,
      );
      const b = TrailConnectionsRequest(
        trailId: 't1',
        endLat: 45.420004,
        endLon: 25.489999,
      );
      const c = TrailConnectionsRequest(
        trailId: 't1',
        endLat: 45.420100,
        endLon: 25.490002,
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    },
  );

  test(
    'trailConnectionsRequestFor prefers GPX last point, falls back to polyline, else null',
    () {
      final poly = PolylineUtil.encode(const [
        Geographic(lat: 45.1, lon: 25.1),
        Geographic(lat: 45.2, lon: 25.2),
      ]);
      final withBoth = Trail.empty().copyWith(
        id: 't1',
        polyline: poly,
        expand: TrailExpand(gpx: _sampleGpx(45.42, 25.49)),
      );
      final reqGpx = trailConnectionsRequestFor(withBoth);
      expect(reqGpx?.endLat, closeTo(45.42, 1e-6));
      expect(reqGpx?.endLon, closeTo(25.49, 1e-6));

      final withPoly = Trail.empty().copyWith(id: 't1', polyline: poly);
      final reqPoly = trailConnectionsRequestFor(withPoly);
      expect(reqPoly?.endLat, closeTo(45.2, 1e-4));
      expect(reqPoly?.endLon, closeTo(25.2, 1e-4));

      final withNeither = Trail.empty().copyWith(id: 't1');
      expect(trailConnectionsRequestFor(withNeither), isNull);
    },
  );
}
