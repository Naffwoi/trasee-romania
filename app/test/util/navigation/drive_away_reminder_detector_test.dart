import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/navigation/drive_away_reminder_detector.dart';

void main() {
  group('DriveAwayReminderDetector', () {
    test('does not trigger for 9.0 m/s ski descent even over 60 seconds', () {
      final detector = DriveAwayReminderDetector();
      final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

      for (var sec = 0; sec <= 60; sec += 5) {
        final snapshot = detector.evaluate(
          speedMps: 9.0,
          timestamp: t0.add(Duration(seconds: sec)),
        );
        expect(snapshot.shouldPromptStopRecording, isFalse);
        expect(snapshot.sustainedDuration, Duration.zero);
        expect(snapshot.lastSpeedMps, 9.0);
      }
      expect(detector.hasTriggered, isFalse);
    });

    test(
      'does not trigger on brief 45 m/s spike (3 s) or impossible GPS spike > 55 m/s',
      () {
        final detector = DriveAwayReminderDetector();
        final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

        // Brief 45 m/s burst for 3 seconds, then back to walking speed.
        final s0 = detector.evaluate(speedMps: 45.0, timestamp: t0);
        final s3 = detector.evaluate(
          speedMps: 45.0,
          timestamp: t0.add(const Duration(seconds: 3)),
        );
        expect(s0.shouldPromptStopRecording, isFalse);
        expect(s3.shouldPromptStopRecording, isFalse);
        expect(s3.sustainedDuration, const Duration(seconds: 3));

        // Reset via > 10 s stationary
        detector.evaluate(
          speedMps: 1.0,
          timestamp: t0.add(const Duration(seconds: 4)),
        );
        final sReset = detector.evaluate(
          speedMps: 1.0,
          timestamp: t0.add(const Duration(seconds: 15)),
        );
        expect(sReset.sustainedDuration, Duration.zero);

        // Impossible GPS teleport spikes (> 55 m/s) over 50 seconds are ignored.
        final sSpike1 = detector.evaluate(
          speedMps: 80.0,
          timestamp: t0.add(const Duration(seconds: 20)),
        );
        final sSpike2 = detector.evaluate(
          speedMps: 120.0,
          timestamp: t0.add(const Duration(seconds: 70)),
        );
        expect(sSpike1.shouldPromptStopRecording, isFalse);
        expect(sSpike2.shouldPromptStopRecording, isFalse);
        expect(sSpike2.sustainedDuration, Duration.zero);
        expect(sSpike2.lastSpeedMps, 1.0);
      },
    );

    test(
      'ignores invalid speeds (NaN, infinity, negative) without disrupting active streak',
      () {
        final detector = DriveAwayReminderDetector();
        final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

        detector.evaluate(speedMps: 11.5, timestamp: t0);

        final sNan = detector.evaluate(
          speedMps: double.nan,
          timestamp: t0.add(const Duration(seconds: 10)),
        );
        final sInf = detector.evaluate(
          speedMps: double.infinity,
          timestamp: t0.add(const Duration(seconds: 20)),
        );
        final sNeg = detector.evaluate(
          speedMps: -2.0,
          timestamp: t0.add(const Duration(seconds: 30)),
        );
        expect(sNan.shouldPromptStopRecording, isFalse);
        expect(sInf.shouldPromptStopRecording, isFalse);
        expect(sNeg.shouldPromptStopRecording, isFalse);
        expect(sNeg.lastSpeedMps, 11.5);

        final s46 = detector.evaluate(
          speedMps: 11.5,
          timestamp: t0.add(const Duration(seconds: 46)),
        );
        expect(s46.shouldPromptStopRecording, isTrue);
      },
    );

    test(
      'triggers once for sustained 11.5 m/s over 46 s and stays false until reset()',
      () {
        final detector = DriveAwayReminderDetector();
        final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

        final s0 = detector.evaluate(speedMps: 11.5, timestamp: t0);
        expect(s0.shouldPromptStopRecording, isFalse);
        expect(s0.sustainedDuration, Duration.zero);
        expect(s0.lastSpeedMps, 11.5);

        final s44 = detector.evaluate(
          speedMps: 11.5,
          timestamp: t0.add(const Duration(seconds: 44)),
        );
        expect(s44.shouldPromptStopRecording, isFalse);
        expect(s44.sustainedDuration, const Duration(seconds: 44));

        // 46 s >= 45 s threshold -> fires exactly once
        final s46 = detector.evaluate(
          speedMps: 11.5,
          timestamp: t0.add(const Duration(seconds: 46)),
        );
        expect(s46.shouldPromptStopRecording, isTrue);
        expect(s46.sustainedDuration, const Duration(seconds: 46));
        expect(s46.lastSpeedMps, 11.5);
        expect(detector.hasTriggered, isTrue);

        // Subsequent samples and dismiss() stay false
        detector.dismiss();
        final s50 = detector.evaluate(
          speedMps: 12.0,
          timestamp: t0.add(const Duration(seconds: 50)),
        );
        expect(s50.shouldPromptStopRecording, isFalse);
        expect(s50.lastSpeedMps, 12.0);
        expect(detector.hasTriggered, isTrue);

        // reset() allows a new session to trigger again
        detector.reset();
        expect(detector.hasTriggered, isFalse);

        final t1 = t0.add(const Duration(minutes: 10));
        detector.evaluate(speedMps: 11.5, timestamp: t1);
        final sAgain = detector.evaluate(
          speedMps: 11.5,
          timestamp: t1.add(const Duration(seconds: 46)),
        );
        expect(sAgain.shouldPromptStopRecording, isTrue);
      },
    );

    test('dismiss() before triggering suppresses reminder for the session', () {
      final detector = DriveAwayReminderDetector();
      final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

      detector.evaluate(speedMps: 11.5, timestamp: t0);
      detector.dismiss();

      final s46 = detector.evaluate(
        speedMps: 11.5,
        timestamp: t0.add(const Duration(seconds: 46)),
      );
      expect(s46.shouldPromptStopRecording, isFalse);
      expect(detector.hasTriggered, isTrue);
    });

    test(
      'tolerates brief drop < 6 m/s (<= 10 s red light) without resetting streak',
      () {
        final detector = DriveAwayReminderDetector();
        final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

        detector.evaluate(speedMps: 11.5, timestamp: t0);
        detector.evaluate(
          speedMps: 11.5,
          timestamp: t0.add(const Duration(seconds: 20)),
        );

        // Red light: 0.0 m/s for exactly 10 seconds (t=21..31)
        detector.evaluate(
          speedMps: 0.0,
          timestamp: t0.add(const Duration(seconds: 21)),
        );
        final sRedLight = detector.evaluate(
          speedMps: 0.0,
          timestamp: t0.add(const Duration(seconds: 31)),
        );
        expect(sRedLight.shouldPromptStopRecording, isFalse);
        expect(sRedLight.sustainedDuration, const Duration(seconds: 31));

        // Drive resumes and hits >= 45 s from t0
        final s46 = detector.evaluate(
          speedMps: 11.5,
          timestamp: t0.add(const Duration(seconds: 46)),
        );
        expect(s46.shouldPromptStopRecording, isTrue);
      },
    );

    test('resets streak cleanly when speed < 6 m/s for > 10 s', () {
      final detector = DriveAwayReminderDetector();
      final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

      detector.evaluate(speedMps: 11.5, timestamp: t0);
      detector.evaluate(
        speedMps: 11.5,
        timestamp: t0.add(const Duration(seconds: 30)),
      );

      // Slow/stationary for 11 seconds (t=31..42 -> 11 s > 10 s)
      detector.evaluate(
        speedMps: 2.0,
        timestamp: t0.add(const Duration(seconds: 31)),
      );
      final sReset = detector.evaluate(
        speedMps: 2.0,
        timestamp: t0.add(const Duration(seconds: 42)),
      );
      expect(sReset.shouldPromptStopRecording, isFalse);
      expect(sReset.sustainedDuration, Duration.zero);

      // Resuming at t=45 for 20s (t=65) must NOT trigger because streak restarted at t=45
      detector.evaluate(
        speedMps: 11.5,
        timestamp: t0.add(const Duration(seconds: 45)),
      );
      final sPartial = detector.evaluate(
        speedMps: 11.5,
        timestamp: t0.add(const Duration(seconds: 65)),
      );
      expect(sPartial.shouldPromptStopRecording, isFalse);
      expect(sPartial.sustainedDuration, const Duration(seconds: 20));

      // Full 45 s from t=45 (t=90) triggers
      final sDone = detector.evaluate(
        speedMps: 11.5,
        timestamp: t0.add(const Duration(seconds: 90)),
      );
      expect(sDone.shouldPromptStopRecording, isTrue);
      expect(sDone.sustainedDuration, const Duration(seconds: 45));
    });

    test('handles out-of-order timestamps safely', () {
      final detector = DriveAwayReminderDetector();
      final t1 = DateTime.utc(2026, 11, 26, 14, 1, 0);
      final t0 = DateTime.utc(2026, 11, 26, 14, 0, 0);

      detector.evaluate(speedMps: 11.5, timestamp: t1);
      final sBack = detector.evaluate(speedMps: 11.5, timestamp: t0);
      expect(sBack.shouldPromptStopRecording, isFalse);
      expect(sBack.sustainedDuration, Duration.zero);
    });
  });
}
