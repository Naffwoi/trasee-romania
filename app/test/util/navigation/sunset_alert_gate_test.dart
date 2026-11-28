import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';
import 'package:hiiko/util/navigation/sunset_alert_gate.dart';

class _RecordedNotificationCall {
  _RecordedNotificationCall.show(this.id, this.title, this.body)
    : isCancel = false;
  _RecordedNotificationCall.cancel(this.id)
    : isCancel = true,
      title = null,
      body = null;

  final bool isCancel;
  final int id;
  final String? title;
  final String? body;
}

class _FakeNotificationsPlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  final List<_RecordedNotificationCall> calls = <_RecordedNotificationCall>[];

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    calls.add(_RecordedNotificationCall.show(id, title, body));
  }

  @override
  Future<void> cancel(int id, {String? tag}) async {
    calls.add(_RecordedNotificationCall.cancel(id));
  }
}

void main() {
  const lat = 45.4457; // Vf. Omu
  const lon = 25.4563;
  final baseDate = DateTime.utc(2026, 6, 21, 14, 0);
  final astroSunset = getSunTimes(baseDate, lat, lon).sunset!;

  TrailSolarForecast forecastWithRidge(DateTime? ridgeSunset) =>
      TrailSolarForecast(
        status: LightSafetyStatus.ridgeShade,
        finishRidgeSunset: RidgeSunsetResult(
          ridgeSunset: ridgeSunset,
          astroSunset: astroSunset,
          civilDusk: astroSunset.add(const Duration(minutes: 35)),
          ridgeHorizonDeg: 14.0,
          minutesBeforeAstroSunset: ridgeSunset == null
              ? 0
              : astroSunset.difference(ridgeSunset).inMinutes,
          partialDemCoverage: false,
        ),
        ridgeShadeAlongM: null,
        ridgeShadeTime: null,
        astroSunsetAlongM: null,
        civilDuskAlongM: null,
        nightRemainingDistanceM: 0.0,
      );

  group('SunsetAlertGate', () {
    test(
      'resolves ridge sunset when available, else falls back to sun_calc getSunTimes',
      () {
        final ridgeTime = astroSunset.subtract(const Duration(minutes: 50));
        final withRidge = SunsetAlertGate.resolveSunset(
          now: baseDate,
          lat: lat,
          lon: lon,
          solarForecast: forecastWithRidge(ridgeTime),
        );
        expect(withRidge, isNotNull);
        expect(withRidge!.sunsetTime, ridgeTime);
        expect(withRidge.isRidgeSunset, isTrue);

        final fallbackNullForecast = SunsetAlertGate.resolveSunset(
          now: baseDate,
          lat: lat,
          lon: lon,
        );
        expect(fallbackNullForecast, isNotNull);
        expect(fallbackNullForecast!.sunsetTime, astroSunset);
        expect(fallbackNullForecast.isRidgeSunset, isFalse);

        final fallbackNullRidge = SunsetAlertGate.resolveSunset(
          now: baseDate,
          lat: lat,
          lon: lon,
          solarForecast: forecastWithRidge(null),
        );
        expect(fallbackNullRidge, isNotNull);
        expect(fallbackNullRidge!.sunsetTime, astroSunset);
        expect(fallbackNullRidge.isRidgeSunset, isFalse);
      },
    );

    test(
      'fires warning30m once in (sunset - 30m, sunset] and afterSunset once for > sunset (max 2 fires)',
      () {
        var now = baseDate;
        final ridgeSunset = astroSunset.subtract(const Duration(minutes: 45));
        final forecast = forecastWithRidge(ridgeSunset);
        final gate = SunsetAlertGate(clock: () => now);
        final fired = <SunsetAlertEvent>[];

        void check(DateTime etaFinish) {
          final ev = gate.evaluate(
            etaFinish: etaFinish,
            lat: lat,
            lon: lon,
            solarForecast: forecast,
          );
          if (ev != null) fired.add(ev);
        }

        // Safely before warning window (including exact boundary sunset - 30m).
        check(ridgeSunset.subtract(const Duration(minutes: 40)));
        check(ridgeSunset.subtract(const Duration(minutes: 30)));
        expect(fired, isEmpty);

        // Inside (sunset - 30m, sunset]: fires warning30m ONCE.
        check(ridgeSunset.subtract(const Duration(minutes: 29)));
        expect(fired, hasLength(1));
        expect(fired.last.tier, SunsetAlertTier.warning30m);
        expect(fired.last.sunsetTime, ridgeSunset);
        expect(fired.last.isRidgeSunset, isTrue);
        expect(fired.last.isAfterSunset, isFalse);

        // Repeated calls within (sunset - 30m, sunset] (including exact sunset) do NOT re-fire.
        check(ridgeSunset.subtract(const Duration(minutes: 10)));
        check(ridgeSunset);
        expect(fired, hasLength(1));

        // Crosses after sunset: fires afterSunset ONCE.
        check(ridgeSunset.add(const Duration(seconds: 1)));
        expect(fired, hasLength(2));
        expect(fired.last.tier, SunsetAlertTier.afterSunset);
        expect(fired.last.isAfterSunset, isTrue);

        // Repeated calls after sunset or dipping back into warning30m do NOT re-fire (total <= 2).
        check(ridgeSunset.add(const Duration(minutes: 25)));
        check(ridgeSunset.subtract(const Duration(minutes: 5)));
        expect(fired, hasLength(2));
      },
    );

    test(
      'jumping straight to afterSunset never later fires warning30m (total <= 1)',
      () {
        final gate = SunsetAlertGate(clock: () => baseDate);

        final first = gate.evaluate(
          etaFinish: astroSunset.add(const Duration(minutes: 10)),
          lat: lat,
          lon: lon,
        );
        expect(first?.tier, SunsetAlertTier.afterSunset);
        expect(first?.isRidgeSunset, isFalse);

        final second = gate.evaluate(
          etaFinish: astroSunset.subtract(const Duration(minutes: 10)),
          lat: lat,
          lon: lon,
        );
        expect(second, isNull);
      },
    );

    test('respects snooze duration before allowing unfired tier to trigger', () {
      var now = baseDate;
      final gate = SunsetAlertGate(clock: () => now);

      // Fire warning30m first.
      final warn = gate.evaluate(
        etaFinish: astroSunset.subtract(const Duration(minutes: 15)),
        lat: lat,
        lon: lon,
      );
      expect(warn?.tier, SunsetAlertTier.warning30m);

      // User snoozes for 30 minutes.
      gate.snooze(const Duration(minutes: 30), now: now);

      // Even if ETA crosses after sunset during snooze, gate stays quiet.
      now = now.add(const Duration(minutes: 29, seconds: 59));
      expect(
        gate.evaluate(
          etaFinish: astroSunset.add(const Duration(minutes: 15)),
          lat: lat,
          lon: lon,
        ),
        isNull,
      );

      // Once snooze expires, unfired afterSunset tier triggers once.
      now = now.add(const Duration(seconds: 1));
      final after = gate.evaluate(
        etaFinish: astroSunset.add(const Duration(minutes: 15)),
        lat: lat,
        lon: lon,
      );
      expect(after?.tier, SunsetAlertTier.afterSunset);
    });
  });

  group('NavAlertNotificationService sunset notification (id 52)', () {
    test('showSunset and clearSunset use sunsetNotificationId = 52', () async {
      final plugin = _FakeNotificationsPlugin();
      final service = NavAlertNotificationService(
        plugin: plugin,
        ensureInitializedOverride: () async => true,
      );

      expect(NavAlertNotificationService.sunsetNotificationId, 52);

      // Before initialization, clearSunset is a safe no-op.
      await service.clearSunset();
      expect(plugin.calls, isEmpty);

      await service.showSunset(
        title: 'Se lasă întunericul curând',
        body: 'Apusul e la 20:15. Pregătește frontala sau grăbește pasul.',
      );
      await service.clearSunset();

      expect(plugin.calls, hasLength(2));
      expect(plugin.calls[0].isCancel, isFalse);
      expect(plugin.calls[0].id, 52);
      expect(plugin.calls[0].title, 'Se lasă întunericul curând');
      expect(
        plugin.calls[0].body,
        'Apusul e la 20:15. Pregătește frontala sau grăbește pasul.',
      );
      expect(plugin.calls[1].isCancel, isTrue);
      expect(plugin.calls[1].id, 52);
    });
  });
}
