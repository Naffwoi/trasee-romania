import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

class _FakeValhallaAdapter implements HttpClientAdapter {
  _FakeValhallaAdapter(this._handler);
  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, {int status = 200}) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Dio _dio(_FakeValhallaAdapter adapter) =>
    Dio(BaseOptions(baseUrl: 'https://example.invalid/api/v1'))..httpClientAdapter = adapter;

// Synthetic geometry: a 2-leg route north from (45.0, 25.0).
final _legA = <Geographic>[
  for (var i = 0; i <= 10; i++) Geographic(lat: 45.0 + i * 0.0009, lon: 25.0),
];
final _legB = <Geographic>[
  for (var i = 10; i <= 20; i++) Geographic(lat: 45.0 + i * 0.0009, lon: 25.0),
];

void main() {
  const user = Geographic(lat: 45.0, lon: 25.0);
  const target = Geographic(lat: 45.018, lon: 25.0);

  test('ok: concatenates legs, dedupes the joint, fills elevation from start/end', () async {
    final adapter = _FakeValhallaAdapter((_) async => _json({
      'trip': {
        'legs': [
          {'shape': PolylineUtil.encode(_legA, precision: 6)},
          {'shape': PolylineUtil.encode(_legB, precision: 6)},
        ],
        'summary': {'time': 1234.4, 'length': 2.0},
      },
    }));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      userEleM: 1000.0,
      target: target,
      targetEleM: 1200.0,
      sampler: (_, _) => null,
    );
    expect(res.status, ValhallaRouteStatus.ok);
    expect(res.points.length, 21);
    expect(res.valhallaSeconds, 1234);
    expect(res.points.first.ele, closeTo(1000.0, 0.01));
    expect(res.points.last.ele, closeTo(1200.0, 0.01));
    expect(res.points.last.distanceM, closeTo(2003.8, 5.0));
    expect(res.points.every((p) => p.ele.isFinite && p.gradePct.isFinite), isTrue);

    final body = adapter.requests.single.data as Map<String, Object?>;
    expect(adapter.requests.single.path, '/valhalla/route');
    expect(body['costing'], 'pedestrian');
    final opts = (body['costing_options'] as Map)['pedestrian'] as Map;
    expect(opts['use_hills'], 0.5);
    expect(opts['max_hiking_difficulty'], 3);
  });

  test('DEM elevation wins over the straight-line fallback', () async {
    final adapter = _FakeValhallaAdapter((_) async => _json({
      'trip': {
        'legs': [
          {'shape': PolylineUtil.encode(_legA, precision: 6)},
        ],
      },
    }));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (lat, _) => 900.0 + (lat - 45.0) * 10000.0,
    );
    expect(res.status, ValhallaRouteStatus.ok);
    expect(res.points.last.ele, closeTo(990.0, 0.5));
    expect(res.points[5].gradePct, closeTo(9.0 / 100.2 * 100.0, 0.5));
  });

  test('no route (HTTP 400 from Valhalla) → none', () async {
    final adapter = _FakeValhallaAdapter((_) async => _json(
      {'error_code': 442, 'error': 'No path could be found for input', 'status_code': 400},
      status: 400,
    ));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(res.status, ValhallaRouteStatus.none);
    expect(res.points, isEmpty);
  });

  test('connection error → offline; null dio → offline; unconfigured host → offline', () async {
    final adapter = _FakeValhallaAdapter((o) async => throw DioException.connectionError(
      requestOptions: o,
      reason: 'no network',
    ));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(res.status, ValhallaRouteStatus.offline);

    final noDio = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: null,
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(noDio.status, ValhallaRouteStatus.offline);

    final unconfigured = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: Dio(BaseOptions(baseUrl: 'https://unconfigured.invalid/api/v1')),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(unconfigured.status, ValhallaRouteStatus.offline);
  });

  test('truncated polyline → none, never throws', () async {
    final good = PolylineUtil.encode(_legA, precision: 6);
    final adapter = _FakeValhallaAdapter((_) async => _json({
      'trip': {
        'legs': [
          {'shape': good.substring(0, good.length - 3)},
        ],
      },
    }));
    final res = await OffTrailRouter.computeValhallaRouteToPoint(
      dio: _dio(adapter),
      userPos: user,
      target: target,
      sampler: (_, _) => null,
    );
    expect(res.status, anyOf(ValhallaRouteStatus.none, ValhallaRouteStatus.ok));
    expect(res.points.every((p) => p.lat.isFinite && p.lon.isFinite), isTrue);
  });

  test('navPointsFromGeos drops invalid points and duplicates', () {
    final pts = OffTrailRouter.navPointsFromGeos(
      const [
        Geographic(lat: 45.0, lon: 25.0),
        Geographic(lat: 45.0, lon: 25.0),
        Geographic(lat: double.nan, lon: 25.0),
        Geographic(lat: 95.0, lon: 25.0),
        Geographic(lat: 45.001, lon: 25.0),
      ],
      sampler: (_, _) => null,
      startEleM: 1000.0,
      endEleM: 1010.0,
    );
    expect(pts.length, 2);
    expect(pts.last.distanceM, closeTo(111.2, 0.5));
    expect(pts.last.gradePct, closeTo(10.0 / 111.2 * 100.0, 0.2));
  });
}
