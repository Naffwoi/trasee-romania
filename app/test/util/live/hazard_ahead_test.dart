import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/util/live/hazard_ahead.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

void main() {
  TrackPositionMatcher buildStraightNorthMatcher() {
    // 20 points running north along lon=25.0, spaced ~111.32 m apart (~2.1 km).
    final shape = <ml.Geographic>[
      for (var i = 0; i <= 20; i++)
        ml.Geographic(lat: 45.0 + i * 0.001, lon: 25.0),
    ];
    final cumulative = <double>[0.0];
    for (var i = 1; i < shape.length; i++) {
      final step = ml.SphericalGreatCircle(shape[i - 1]).distanceTo(shape[i]);
      cumulative.add(cumulative.last + step);
    }
    return TrackPositionMatcher(shape: shape, cumulativeMeters: cumulative);
  }

  TrailReportModel makeReport({
    required String id,
    required TrailReportCategory category,
    required double lat,
    required double lon,
    double? alongTrackM,
    String conditionStatus = 'active',
    DateTime? expiresAt,
    DateTime? now,
  }) {
    final base = now ?? DateTime.utc(2026, 11, 26, 10, 0);
    return TrailReportModel(
      id: id,
      trailId: 'trail-rd11-2',
      category: category,
      kind: category.defaultKind,
      isPermanent: category.isPermanent,
      conditionStatus: conditionStatus,
      lat: lat,
      lon: lon,
      alongTrackM: alongTrackM,
      createdAt: base,
      lastConfirmedAt: base,
      expiresAt: category.isPermanent
          ? null
          : (expiresAt ?? base.add(const Duration(hours: 3))),
    );
  }

  group('findNearestHazardAhead', () {
    test('exposes expected distance constants', () {
      expect(kHazardAheadAlongRouteMeters, 500.0);
      expect(kHazardAheadCorridorMeters, 60.0);
      expect(kHazardMapTapFallbackMeters, 150.0);
    });

    test('triggers for hazard 400 m ahead along route with TrackPositionMatcher', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      final matcher = buildStraightNorthMatcher();
      // User at lat 45.0050 (~556 m along route).
      const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
      final userAlong = matcher.projectAlongTrack(userFix)!;
      // Bear ~400 m ahead (lat + 0.0036 deg ~= 400.3 m).
      final bear400m = makeReport(
        id: 'bear-400',
        category: TrailReportCategory.bear,
        lat: 45.0086,
        lon: 25.0,
        now: now,
      );

      final result = findNearestHazardAhead(
        reports: <TrailReportModel>[bear400m],
        userFix: userFix,
        now: now,
        trackMatcher: matcher,
        userAlongM: userAlong,
      );

      expect(result, isNotNull);
      expect(result!.report.id, 'bear-400');
      expect(result.distanceM, inInclusiveRange(390.0, 415.0));
    });

    test('rejects hazard beyond 500 m ahead along route', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      final matcher = buildStraightNorthMatcher();
      const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
      final userAlong = matcher.projectAlongTrack(userFix)!;
      // Bear ~600 m ahead (lat + 0.0054 deg ~= 600 m).
      final bear600m = makeReport(
        id: 'bear-600',
        category: TrailReportCategory.bear,
        lat: 45.0104,
        lon: 25.0,
        now: now,
      );

      final result = findNearestHazardAhead(
        reports: <TrailReportModel>[bear600m],
        userFix: userFix,
        now: now,
        trackMatcher: matcher,
        userAlongM: userAlong,
      );

      expect(result, isNull);
    });

    test('rejects hazard outside 60 m cross-track corridor', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      final matcher = buildStraightNorthMatcher();
      const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
      final userAlong = matcher.projectAlongTrack(userFix)!;
      // At lat 45, 0.001 deg lon is ~78.7 m cross-track (> 60 m).
      final offCorridorBear = makeReport(
        id: 'bear-off-corridor',
        category: TrailReportCategory.bear,
        lat: 45.0070,
        lon: 25.0010,
        now: now,
      );
      // 0.0005 deg lon is ~39.3 m cross-track (<= 60 m).
      final inCorridorDogs = makeReport(
        id: 'dogs-in-corridor',
        category: TrailReportCategory.shepherdDogs,
        lat: 45.0075,
        lon: 25.0005,
        now: now,
      );

      final result = findNearestHazardAhead(
        reports: <TrailReportModel>[offCorridorBear, inCorridorDogs],
        userFix: userFix,
        now: now,
        trackMatcher: matcher,
        userAlongM: userAlong,
      );

      expect(result, isNotNull);
      expect(result!.report.id, 'dogs-in-corridor');
    });

    test('rejects hazard behind hiker so passing a hazard clears the prompt', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      final matcher = buildStraightNorthMatcher();
      final bear = makeReport(
        id: 'bear-pass',
        category: TrailReportCategory.bear,
        lat: 45.0060,
        lon: 25.0,
        now: now,
      );

      // Before passing: hiker at 45.0050 -> ~111 m ahead.
      const beforeFix = ml.Geographic(lat: 45.0050, lon: 25.0);
      final before = findNearestHazardAhead(
        reports: <TrailReportModel>[bear],
        userFix: beforeFix,
        now: now,
        trackMatcher: matcher,
        userAlongM: matcher.projectAlongTrack(beforeFix),
      );
      expect(before?.report.id, 'bear-pass');

      // After passing: hiker at 45.0065 -> ~55 m past bear.
      const afterFix = ml.Geographic(lat: 45.0065, lon: 25.0);
      final after = findNearestHazardAhead(
        reports: <TrailReportModel>[bear],
        userFix: afterFix,
        now: now,
        trackMatcher: matcher,
        userAlongM: matcher.projectAlongTrack(afterFix),
      );
      expect(after, isNull);
    });

    test('picks nearest ahead hazard by along-track delta and ignores non-hazards, expired, dismissed', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      final matcher = buildStraightNorthMatcher();
      const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
      final userAlong = matcher.projectAlongTrack(userFix)!;

      final spring = makeReport(
        id: 'spring-near',
        category: TrailReportCategory.spring,
        lat: 45.0055,
        lon: 25.0,
        now: now,
      );
      final expiredBear = makeReport(
        id: 'bear-expired',
        category: TrailReportCategory.bear,
        lat: 45.0056,
        lon: 25.0,
        now: now,
        expiresAt: now.subtract(const Duration(minutes: 1)),
      );
      final dismissedDogs = makeReport(
        id: 'dogs-dismissed',
        category: TrailReportCategory.shepherdDogs,
        lat: 45.0060,
        lon: 25.0,
        now: now,
      );
      final closerIce = makeReport(
        id: 'ice-220m',
        category: TrailReportCategory.iceMud,
        lat: 45.0070,
        lon: 25.0,
        now: now,
      );
      final fartherSnow = makeReport(
        id: 'snow-440m',
        category: TrailReportCategory.snow,
        lat: 45.0090,
        lon: 25.0,
        now: now,
      );

      final result = findNearestHazardAhead(
        reports: <TrailReportModel>[
          spring,
          expiredBear,
          dismissedDogs,
          fartherSnow,
          closerIce,
        ],
        userFix: userFix,
        now: now,
        trackMatcher: matcher,
        userAlongM: userAlong,
        dismissedIds: const <String>{'dogs-dismissed'},
      );

      expect(result, isNotNull);
      expect(result!.report.id, 'ice-220m');
    });

    test('without TrackPositionMatcher uses alongTrackM window [0, 500] when both exist', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);

      final behind = makeReport(
        id: 'behind',
        category: TrailReportCategory.bear,
        lat: 45.0049,
        lon: 25.0,
        alongTrackM: 990.0,
        now: now,
      );
      final ahead380 = makeReport(
        id: 'ahead-380',
        category: TrailReportCategory.fallenTreeTerrain,
        lat: 45.0084,
        lon: 25.0,
        alongTrackM: 1380.0,
        now: now,
      );
      final ahead520 = makeReport(
        id: 'ahead-520',
        category: TrailReportCategory.snow,
        lat: 45.0096,
        lon: 25.0,
        alongTrackM: 1520.0,
        now: now,
      );

      final result = findNearestHazardAhead(
        reports: <TrailReportModel>[behind, ahead520, ahead380],
        userFix: userFix,
        now: now,
        userAlongM: 1000.0,
      );

      expect(result, isNotNull);
      expect(result!.report.id, 'ahead-380');
      expect(result.distanceM, closeTo(380.0, 0.01));
    });

    test('without TrackPositionMatcher or alongTrackM falls back to 150 m straight-line', () {
      final now = DateTime.utc(2026, 11, 26, 10, 0);
      const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);

      // ~111 m away (<= 150 m)
      final near = makeReport(
        id: 'near-111m',
        category: TrailReportCategory.bear,
        lat: 45.0060,
        lon: 25.0,
        now: now,
      );
      // ~222 m away (> 150 m)
      final far = makeReport(
        id: 'far-222m',
        category: TrailReportCategory.shepherdDogs,
        lat: 45.0070,
        lon: 25.0,
        now: now,
      );

      final farOnly = findNearestHazardAhead(
        reports: <TrailReportModel>[far],
        userFix: userFix,
        now: now,
      );
      expect(farOnly, isNull);

      final withNear = findNearestHazardAhead(
        reports: <TrailReportModel>[far, near],
        userFix: userFix,
        now: now,
      );
      expect(withNear, isNotNull);
      expect(withNear!.report.id, 'near-111m');
      expect(withNear.distanceM, lessThanOrEqualTo(150.0));
    });
  });
}
