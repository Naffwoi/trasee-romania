import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

List<NavTrackPoint> _buildNorthTrail({int count = 25}) {
  final pts = <NavTrackPoint>[];
  var cumDist = 0.0;
  for (var i = 0; i < count; i++) {
    final lat = 45.4400 + i * 0.00045; // ~50 m per step north
    const lon = 25.5500;
    final ele = 1000.0 + i * 2.0;
    if (i > 0) {
      cumDist += SphericalGreatCircle(
        Geographic(lat: pts[i - 1].lat, lon: pts[i - 1].lon),
      ).distanceTo(Geographic(lat: lat, lon: lon));
    }
    pts.add(
      NavTrackPoint(
        lat: lat,
        lon: lon,
        ele: ele,
        distanceM: cumDist,
        gradePct: 4.0,
      ),
    );
  }
  return pts;
}

void main() {
  group('GpsPaceCoaster off-trail coasting guard (XDUP-15)', () {
    test('returns null from tickCoasting when genuinely off-trail with good accuracy', () {
      final track = _buildNorthTrail();
      final coaster = GpsPaceCoaster(track, isCycling: false);
      const t0 = 1700000000000;

      // Good accuracy (8 m), 80 m cross-track (> max(35, min(140, 1.5 * 8)) = 35 m).
      final snap = coaster.ingestFix(
        lat: track[4].lat,
        lon: 25.5510,
        accuracy: 8.0,
        matchedAlongM: track[4].distanceM,
        crossTrackM: 80.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0,
      );
      expect(snap.suppressOffTrail, isFalse);

      final alongBefore = coaster.currentAlongM;
      final coast = coaster.tickCoasting(t0 + 30000, 1.0, false);
      expect(coast, isNull);
      expect(coaster.currentAlongM, closeTo(alongBefore, 1e-6));
    });

    test('still coasts under degraded canopy GPS when off-trail is suppressed', () {
      final track = _buildNorthTrail();
      final coaster = GpsPaceCoaster(track, isCycling: false);
      const t0 = 1700000000000;

      final snap = coaster.ingestFix(
        lat: track[4].lat,
        lon: 25.5507,
        accuracy: 65.0,
        matchedAlongM: track[4].distanceM,
        crossTrackM: 55.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0,
      );
      expect(snap.suppressOffTrail, isTrue);

      final coast = coaster.tickCoasting(t0 + 20000, 1.0, false);
      expect(coast, isNotNull);
      expect(coast!.signalState, GpsSignalState.coasting);
      expect(coast.effectiveAlongM, greaterThan(snap.effectiveAlongM));
    });

    test('resumes coasting once a fix brings the user back on-trail', () {
      final track = _buildNorthTrail();
      final coaster = GpsPaceCoaster(track, isCycling: false);
      const t0 = 1700000000000;

      coaster.ingestFix(
        lat: track[4].lat,
        lon: 25.5510,
        accuracy: 8.0,
        matchedAlongM: track[4].distanceM,
        crossTrackM: 80.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0,
      );
      expect(coaster.tickCoasting(t0 + 15000, 1.0, false), isNull);

      final onTrail = coaster.ingestFix(
        lat: track[5].lat,
        lon: track[5].lon,
        accuracy: 8.0,
        matchedAlongM: track[5].distanceM,
        crossTrackM: 5.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0 + 20000,
      );
      final coast = coaster.tickCoasting(t0 + 40000, 1.0, false);
      expect(coast, isNotNull);
      expect(coast!.effectiveAlongM, greaterThan(onTrail.effectiveAlongM));
    });

    test('suppresses coasting when caller passes confirmed isOffTrail even within 35 m hysteresis', () {
      final track = _buildNorthTrail();
      final coaster = GpsPaceCoaster(track, isCycling: false);
      const t0 = 1700000000000;

      // 28 m cross-track is <= 35 m entry floor, but matcher may still hold
      // confirmed off-trail state until cross-track drops <= 22 m.
      coaster.ingestFix(
        lat: track[4].lat,
        lon: 25.55035,
        accuracy: 8.0,
        matchedAlongM: track[4].distanceM,
        crossTrackM: 28.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0,
      );

      final alongBefore = coaster.currentAlongM;
      final coast = coaster.tickCoasting(t0 + 30000, 1.0, false, true);
      expect(coast, isNull);
      expect(coaster.currentAlongM, closeTo(alongBefore, 1e-6));
    });
  });

  group('XDUP-21: unified computeOffTrailEntryThreshold parity', () {
    test('computeOffTrailEntryThreshold matches TrackPositionMatcher formula and handles invalid accuracy', () {
      expect(computeOffTrailEntryThreshold(10.0), closeTo(35.0, 1e-9));
      expect(computeOffTrailEntryThreshold(25.0), closeTo(37.5, 1e-9));
      expect(computeOffTrailEntryThreshold(30.0), closeTo(66.0, 1e-9));
      expect(computeOffTrailEntryThreshold(50.0), closeTo(110.0, 1e-9));
      expect(computeOffTrailEntryThreshold(100.0), closeTo(140.0, 1e-9));
      expect(computeOffTrailEntryThreshold(double.nan), closeTo(35.0, 1e-9));
      expect(computeOffTrailEntryThreshold(-10.0), closeTo(35.0, 1e-9));
      expect(
        computeOffTrailEntryThreshold(5.0, offTrailEntryFloorMeters: 5.0),
        closeTo(7.5, 1e-9),
      );
    });

    test('GpsPaceCoaster uses shared threshold without 95m uncapped canopy divergence', () {
      final track = _buildNorthTrail();
      final coaster = GpsPaceCoaster(track, isCycling: false);
      const t0 = 1700000000000;

      // accuracy 30m -> shared threshold 66m (NOT old 95m floor): 80m must NOT suppress or coast.
      final beyond30 = coaster.ingestFix(
        lat: track[3].lat,
        lon: 25.5510,
        accuracy: 30.0,
        matchedAlongM: track[3].distanceM,
        crossTrackM: 80.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0,
      );
      expect(beyond30.signalState, GpsSignalState.degraded);
      expect(beyond30.suppressOffTrail, isFalse);
      expect(coaster.tickCoasting(t0 + 20000, 1.0, false), isNull);

      // accuracy 100m -> shared threshold capped at 140m (NOT uncapped 220m): 160m must NOT suppress or coast.
      final beyondCap = coaster.ingestFix(
        lat: track[4].lat,
        lon: 25.5520,
        accuracy: 100.0,
        matchedAlongM: track[4].distanceM,
        crossTrackM: 160.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0 + 30000,
      );
      expect(beyondCap.signalState, GpsSignalState.degraded);
      expect(beyondCap.suppressOffTrail, isFalse);
      expect(coaster.tickCoasting(t0 + 50000, 1.0, false), isNull);

      // accuracy 50m -> shared threshold 110m: 95m suppresses off-trail and coasts cleanly.
      final withinCanopy = coaster.ingestFix(
        lat: track[5].lat,
        lon: 25.5512,
        accuracy: 50.0,
        matchedAlongM: track[5].distanceM,
        crossTrackM: 95.0,
        isPaused: false,
        paceFactor: 1.0,
        nowMs: t0 + 60000,
      );
      expect(withinCanopy.signalState, GpsSignalState.degraded);
      expect(withinCanopy.suppressOffTrail, isTrue);
      final coast = coaster.tickCoasting(t0 + 80000, 1.0, false);
      expect(coast, isNotNull);
      expect(coast!.signalState, GpsSignalState.coasting);
    });
  });
}
