import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/live/ridge_wind_alert_gate.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';

void main() {
  group('RidgeWindAlertGate', () {
    test('fires wind card at most once per (segmentKey, YYYY-MM-DD) when danger and ETA < 60m', () {
      final gate = RidgeWindAlertGate();
      final day1Morning = DateTime(2026, 11, 26, 9, 0);
      final day1Afternoon = DateTime(2026, 11, 26, 15, 0);
      final day2Morning = DateTime(2026, 11, 27, 9, 0);

      // Non-danger severities never trigger.
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'none',
          etaToRidgeMinutes: 30,
          now: day1Morning,
        ),
        isFalse,
      );
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'caution',
          etaToRidgeMinutes: 25,
          now: day1Morning,
        ),
        isFalse,
      );

      // ETA >= 60 or null does not trigger.
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'danger',
          etaToRidgeMinutes: null,
          now: day1Morning,
        ),
        isFalse,
      );
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'danger',
          etaToRidgeMinutes: 60,
          now: day1Morning,
        ),
        isFalse,
      );

      // First trigger for (trail-1:ridge, 2026-11-26) with ETA 45 < 60 -> true.
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'danger',
          etaToRidgeMinutes: 45,
          now: day1Morning,
        ),
        isTrue,
      );

      // Second trigger same day & same segmentKey -> false.
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'danger',
          etaToRidgeMinutes: 20,
          now: day1Afternoon,
        ),
        isFalse,
      );

      // Different segmentKey same day -> true.
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-2:ridge',
          ridgeWindSeverity: 'danger',
          etaToRidgeMinutes: 35,
          now: day1Afternoon,
        ),
        isTrue,
      );

      // Next calendar day for original segmentKey -> true again.
      expect(
        gate.shouldShowWindCard(
          segmentKey: 'trail-1:ridge',
          ridgeWindSeverity: 'danger',
          etaToRidgeMinutes: 59,
          now: day2Morning,
        ),
        isTrue,
      );
    });

    test('gates freezingOnTrail chip once per (trailKey, YYYY-MM-DD)', () {
      final gate = RidgeWindAlertGate();
      final day1 = DateTime(2026, 11, 26, 8, 30);
      final day2 = DateTime(2026, 11, 27, 8, 30);

      expect(
        gate.shouldShowFreezingChip(
          trailKey: 'trail-bucegi',
          freezingOnTrail: false,
          now: day1,
        ),
        isFalse,
      );
      expect(
        gate.shouldShowFreezingChip(
          trailKey: 'trail-bucegi',
          freezingOnTrail: true,
          now: day1,
        ),
        isTrue,
      );
      expect(
        gate.shouldShowFreezingChip(
          trailKey: 'trail-bucegi',
          freezingOnTrail: true,
          now: day1.add(const Duration(hours: 2)),
        ),
        isFalse,
      );
      expect(
        gate.shouldShowFreezingChip(
          trailKey: 'trail-bucegi',
          freezingOnTrail: true,
          now: day2,
        ),
        isTrue,
      );
    });
  });

  group('estimateUpcomingRidgeSegment', () {
    List<NavTrackPoint> buildClimbRidgeDescent() {
      // 0..10 km: climbs from 1200 m to 2200 m ridge at 5..7 km, descends to 1400 m.
      final eles = <double>[
        1200, 1400, 1600, 1800, 2000, // 0..4 km
        2150, 2200, 2160, // 5..7 km ridge
        1900, 1650, 1400, // 8..10 km descent
      ];
      return <NavTrackPoint>[
        for (var i = 0; i < eles.length; i++)
          NavTrackPoint(
            lat: 45.4 + i * 0.009,
            lon: 25.4,
            ele: eles[i],
            distanceM: i * 1000.0,
            gradePct: 0.0,
          ),
      ];
    }

    test('finds upcoming ridge span and estimates ETA from remaining route fraction', () {
      final pts = buildClimbRidgeDescent();
      // Hiker at 3000 m, remaining distance = 7000 m, remainingSeconds = 8400 s (140 min).
      // Ridge starts at 5000 m -> delta = 2000 m -> fraction 2/7 -> 2400 s = 40 min.
      final first = estimateUpcomingRidgeSegment(
        points: pts,
        currentAlongM: 3000.0,
        remainingSeconds: 8400,
        trailKey: 'bucegi-1',
      );
      expect(first, isNotNull);
      expect(first!.etaMinutes, 40);

      // Moving closer (4000 m) keeps the exact same segmentKey and lowers ETA.
      final closer = estimateUpcomingRidgeSegment(
        points: pts,
        currentAlongM: 4000.0,
        remainingSeconds: 7200,
        trailKey: 'bucegi-1',
      );
      expect(closer, isNotNull);
      expect(closer!.segmentKey, first.segmentKey);
      expect(closer.etaMinutes, 20);
    });

    test('returns null once hiker has passed the ridge span', () {
      final pts = buildClimbRidgeDescent();
      final past = estimateUpcomingRidgeSegment(
        points: pts,
        currentAlongM: 8000.0,
        remainingSeconds: 1800,
        trailKey: 'bucegi-1',
      );
      expect(past, isNull);
    });

    test('falls back to speed estimate when remainingSeconds is absent', () {
      final pts = buildClimbRidgeDescent();
      // Hiker at 3200 m -> 1800 m to ridge at 1.0 m/s -> 1800 s = 30 min.
      final res = estimateUpcomingRidgeSegment(
        points: pts,
        currentAlongM: 3200.0,
        fallbackSpeedMps: 1.0,
        trailKey: 'bucegi-1',
      );
      expect(res, isNotNull);
      expect(res!.etaMinutes, 30);
    });

    test('returns null for empty or zero-elevation tracks', () {
      expect(
        estimateUpcomingRidgeSegment(
          points: const <NavTrackPoint>[],
          currentAlongM: 0,
        ),
        isNull,
      );
      const flatZero = <NavTrackPoint>[
        NavTrackPoint(lat: 45.4, lon: 25.4, ele: 0, distanceM: 0, gradePct: 0),
        NavTrackPoint(
          lat: 45.41,
          lon: 25.4,
          ele: 0,
          distanceM: 1000,
          gradePct: 0,
        ),
      ];
      expect(
        estimateUpcomingRidgeSegment(points: flatZero, currentAlongM: 0),
        isNull,
      );
    });
  });
}
