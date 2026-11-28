import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/store/breadcrumb_slab_store.dart';
import 'package:hiiko/util/geo/polyline.dart';

final _now = DateTime.utc(2026, 11, 22, 10);
final _response = NavigateResponse(
  maneuvers: const [
    NavigateManeuver(instruction: 'a', length: 0.1, beginShapeIndex: 0),
    NavigateManeuver(instruction: 'b', length: 0.0, beginShapeIndex: 1),
  ],
  shape: const [
    [45.0, 25.0],
    [45.001, 25.0],
  ],
);

ActiveNavigationEntity _row({
  String? polyline,
  List<double>? elevations,
  List<int>? timestamps,
  double distance = 1200,
  double gain = 80,
  double loss = 20,
  int elapsed = 1800,
  int paused = 60,
  int? maneuver = 1,
}) => ActiveNavigationEntity(
  obxId: 7,
  trailId: 't',
  currentManeuverIndex: maneuver,
  breadcrumbPolyline: polyline,
  elevations: elevations,
  timestampsUtc: timestamps,
  navResponseJson: jsonEncode(_response.toJson()),
  distanceMeters: distance,
  elevationGainMeters: gain,
  elevationLossMeters: loss,
  currentElapsedSeconds: elapsed,
  pausedAccumSeconds: paused,
  updatedAtUtc: _now,
);

void main() {
  late List<(String, String, Map<String, Object?>)> issues;
  late NavSessionIssueSink previousSink;

  setUp(() {
    issues = [];
    previousSink = navSessionIssueSink;
    navSessionIssueSink = (kind, message, data) => issues.add((kind, message, data));
  });

  tearDown(() => navSessionIssueSink = previousSink);

  NavResumeSeeds decode(ActiveNavigationEntity row, {BreadcrumbSlabStore? slab}) => NavResumeSeeds.decode(
    isRecording: false,
    response: _response,
    resumeSession: row,
    slab: slab,
    clock: () => _now,
  );

  final goodPts = <ml.Geographic>[
    for (var i = 0; i < 6; i++) ml.Geographic(lat: 45.0 + i * 0.0002, lon: 25.0),
  ];

  test('truncated polyline → no throw, no breadcrumb, one bad_session line', () {
    final enc = PolylineUtil.encode(goodPts);
    final seeds = decode(_row(polyline: enc.substring(0, enc.length - 2)));
    expect(seeds.breadcrumb ?? const <Wpt>[], isEmpty);
    expect(seeds.issues, contains('breadcrumb_polyline_unreadable'));
    expect(issues.where((i) => i.$1 == 'bad_session'), hasLength(1));
    expect(seeds.statsSeed!.distanceMeters, 1200);
  });

  test('NaN / infinite / absurd elevations become null, times out of range become null', () {
    final seeds = decode(_row(
      polyline: PolylineUtil.encode(goodPts),
      elevations: [1000, double.nan, double.infinity, -9999, 1004, 1005],
      timestamps: [
        _now.millisecondsSinceEpoch,
        0,
        _now.add(const Duration(days: 3)).millisecondsSinceEpoch,
        9000000000000000,
        _now.millisecondsSinceEpoch,
        _now.millisecondsSinceEpoch,
      ],
    ));
    final b = seeds.breadcrumb!;
    expect(b, hasLength(6));
    expect(b.map((w) => w.ele).toList(), [1000, null, null, null, 1004, 1005]);
    expect(b[1].time, isNull);
    expect(b[2].time, isNull);
    expect(b[3].time, isNull);
    expect(b[0].time, isNotNull);
  });

  test('out-of-range latitude in the polyline is dropped', () {
    final pts = [...goodPts, const ml.Geographic(lat: 89.5, lon: 25.0)];
    final seeds = decode(_row(polyline: PolylineUtil.encode(pts)));
    expect(seeds.breadcrumb, hasLength(6));
    expect(seeds.droppedPoints, 1);
    expect(issues, hasLength(1));
  });

  test('out-of-range latitude in the slab is dropped', () async {
    final dir = await Directory.systemTemp.createTemp('slab_');
    addTearDown(() => dir.delete(recursive: true));
    final slab = BreadcrumbSlabStore.forDirectory(dir);
    slab.appendFromBreadcrumb([
      Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now),
      Wpt(lat: 120.0, lon: 25.0, ele: 1000, time: _now),
      Wpt(lat: 45.0002, lon: 25.0, ele: 1001, time: _now),
    ]);
    final seeds = decode(_row(polyline: ''), slab: slab);
    expect(seeds.breadcrumb, hasLength(2));
    expect(seeds.droppedPoints, 1);
  });

  test('NaN / negative / huge stats become 0; paused is clamped to elapsed', () {
    final seeds = decode(_row(distance: double.nan, gain: double.infinity, loss: -5, elapsed: 99999999, paused: 500));
    final s = seeds.statsSeed!;
    expect(s.distanceMeters, 0);
    expect(s.elevationGainMeters, 0);
    expect(s.elevationLossMeters, 0);
    expect(s.elapsed, Duration.zero);
    expect(s.pausedAccum, Duration.zero);
    expect(issues, hasLength(1));
  });

  test('maneuver index out of range → 0', () {
    expect(decode(_row(maneuver: 99)).maneuverIndex, 0);
    expect(decode(_row(maneuver: -3)).maneuverIndex, 0);
    expect(decode(_row(maneuver: 1)).maneuverIndex, 1);
  });

  test('a clean row reports nothing', () {
    final seeds = decode(_row(polyline: PolylineUtil.encode(goodPts)));
    expect(seeds.issues, isEmpty);
    expect(issues, isEmpty);
  });

  group('save', () {
    NavPersistSnapshot snap(List<Wpt> pts, {double distance = 100, int elapsed = 60}) => NavPersistSnapshot(
      breadcrumb: pts,
      currentManeuverIndex: 0,
      distanceMeters: distance,
      elevationGainMeters: 1,
      elevationLossMeters: 1,
      elapsedSeconds: elapsed,
      pausedAccumSeconds: 0,
      isPaused: false,
    );

    test('NaN points and stats never reach the row (polyline mode)', () {
      final saved = <ActiveNavigationEntity>[];
      final p = NavSessionPersistence(
        isRecording: false,
        trailId: 't',
        recordingCosting: null,
        sessionNavJson: null,
        saveSession: (e) {
          saved.add(e);
          return 1;
        },
        clearSession: () {},
        clock: () => _now,
      );
      p.persistNow(snap([Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now)], distance: 250));
      expect(
        () => p.persistNow(snap([
          Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now),
          Wpt(lat: double.nan, lon: 25.0, ele: 1000, time: _now),
          Wpt(lat: 45.0002, lon: 25.0, ele: double.nan, time: _now),
        ], distance: double.nan, elapsed: 61)),
        returnsNormally,
      );
      final row = saved.last;
      expect(PolylineUtil.decode(row.breadcrumbPolyline!), hasLength(2));
      expect(row.elevations, [1000, 0.0]);
      expect(row.distanceMeters, 250, reason: 'last good value');
      expect(issues, hasLength(1));
    });

    test('slab mode: invalid points are skipped, valid ones kept, cursor intact', () async {
      final dir = await Directory.systemTemp.createTemp('slab_save_');
      addTearDown(() => dir.delete(recursive: true));
      final slab = BreadcrumbSlabStore.forDirectory(dir);
      final p = NavSessionPersistence(
        isRecording: false,
        trailId: 't',
        recordingCosting: null,
        sessionNavJson: null,
        saveSession: (_) => 1,
        clearSession: () {},
        slab: slab,
        clock: () => _now,
      );
      final pts = <Wpt>[
        Wpt(lat: 45.0, lon: 25.0, ele: 1000, time: _now),
        Wpt(lat: 100.0, lon: 25.0, ele: 1000, time: _now),
      ];
      p.persistNow(snap(pts));
      pts.add(Wpt(lat: 45.0002, lon: 25.0, ele: 1001, time: _now));
      p.persistNow(snap(pts, elapsed: 61));
      final back = slab.readAllWaypoints();
      expect(back.map((w) => w.lat), [45.0, 45.0002]);
    });
  });

  group('isUsableRoute', () {
    test('valid route', () => expect(NavSessionValidator.isUsableRoute(_response), isTrue));

    test('NaN or out-of-range shape point', () {
      expect(
        NavSessionValidator.isUsableRoute(_response.copyWith(shape: const [
          [45.0, 25.0],
          [double.nan, 25.0],
        ])),
        isFalse,
      );
      expect(
        NavSessionValidator.isUsableRoute(_response.copyWith(shape: const [
          [45.0, 25.0],
          [91.0, 25.0],
        ])),
        isFalse,
      );
    });

    test('maneuver pointing outside the shape', () {
      expect(
        NavSessionValidator.isUsableRoute(_response.copyWith(maneuvers: const [
          NavigateManeuver(instruction: 'x', length: 0.1, beginShapeIndex: 5),
        ])),
        isFalse,
      );
    });
  });

  group('route override file', () {
    late Directory docs;
    setUp(() async {
      docs = await Directory.systemTemp.createTemp('override_');
      ActiveRouteOverrideStore.debugResetProcessState();
    });
    tearDown(() => docs.delete(recursive: true));

    File file() => File('${docs.path}/${ActiveRouteOverrideStore.fileName}');

    test('truncated JSON → null and deleted', () async {
      file().writeAsStringSync('{"reason":"alternatePath","points":[[45.0,25.0,1000],[45.0');
      expect(await ActiveRouteOverrideStore(directoryPath: docs.path).load(), isNull);
      expect(file().existsSync(), isFalse);
      expect(issues, hasLength(1));
    });

    test('out-of-range point → null and deleted', () async {
      file().writeAsStringSync(jsonEncode({
        'reason': 'alternatePath',
        'points': [
          [45.0, 25.0, 1000],
          [95.0, 25.0, 1000],
        ],
      }));
      expect(await ActiveRouteOverrideStore(directoryPath: docs.path).load(), isNull);
      expect(file().existsSync(), isFalse);
    });

    test('NaN-like elevation is repaired, not fatal', () async {
      file().writeAsStringSync(jsonEncode({
        'reason': 'alternatePath',
        'points': [
          [45.0, 25.0, 1000],
          [45.001, 25.0, null],
          [45.002, 25.0, 1010],
        ],
      }));
      final o = await ActiveRouteOverrideStore(directoryPath: docs.path).load();
      expect(o, isNotNull);
      expect(o!.points.every((p) => p.ele.isFinite && p.distanceM.isFinite), isTrue);
      expect(o.points[1].ele, closeTo(1005, 0.01));
    });
  });
}
