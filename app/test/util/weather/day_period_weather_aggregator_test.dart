import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trail_day_periods_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

void main() {
  group('DayPeriodWeatherAggregator', () {
    test(
      'aggregates 24 hourly slots into exact 4 periods in deterministic order',
      () {
        final day = DateTime(2026, 11, 26);
        final slots = List<HourlyWeatherPoint>.generate(24, (hour) {
          // Vary metrics by bucket so boundaries (5/6, 9/10, 12/13, 15/16) are verified.
          if (hour <= 5 || hour >= 16) {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: hour == 4 ? 1.0 : 4.0,
              windGustKmh: hour == 22 ? 32.0 : 20.0,
              precipMm: 0.2,
              precipProbabilityPct: hour == 20 ? 45 : 15,
            );
          } else if (hour <= 9) {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: hour == 6 ? 3.0 : 7.0,
              windGustKmh: hour == 9 ? 38.0 : 25.0,
              precipMm: 0.5,
              precipProbabilityPct: hour == 8 ? 60 : 30,
            );
          } else if (hour <= 12) {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: hour == 12 ? 11.0 : 9.0,
              windGustKmh: hour == 11 ? 42.0 : 30.0,
              precipMm: 0.1,
              precipProbabilityPct: 25,
            );
          } else {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: hour == 14 ? 13.0 : 10.0,
              windGustKmh: hour == 15 ? 48.0 : 35.0,
              precipMm: 1.0,
              precipProbabilityPct: hour == 15 ? 70 : 50,
            );
          }
        });

        final summaries = DayPeriodWeatherAggregator.aggregate(slots);

        expect(summaries.length, 4);
        expect(summaries.map((s) => s.period).toList(), [
          MountainDayPeriod.overnight,
          MountainDayPeriod.morning,
          MountainDayPeriod.midday,
          MountainDayPeriod.afternoon,
        ]);

        final overnight = summaries[0];
        expect(overnight.hasData, isTrue);
        expect(overnight.tempMinC, 1.0);
        expect(overnight.tempMaxC, 4.0);
        expect(overnight.maxWindGustKmh, 32.0);
        expect(overnight.precipMm, closeTo(14 * 0.2, 1e-6));
        expect(overnight.precipProbabilityPct, 45);
        expect(overnight.overnightFreezeWarning, isFalse);
        expect(overnight.windHoldWarning, isFalse);

        final morning = summaries[1];
        expect(morning.hasData, isTrue);
        expect(morning.tempMinC, 3.0);
        expect(morning.tempMaxC, 7.0);
        expect(morning.maxWindGustKmh, 38.0);
        expect(morning.precipMm, closeTo(4 * 0.5, 1e-6));
        expect(morning.precipProbabilityPct, 60);
        expect(morning.overnightFreezeWarning, isFalse);
        expect(morning.windHoldWarning, isFalse);

        final midday = summaries[2];
        expect(midday.hasData, isTrue);
        expect(midday.tempMinC, 9.0);
        expect(midday.tempMaxC, 11.0);
        expect(midday.maxWindGustKmh, 42.0);
        expect(midday.precipMm, closeTo(3 * 0.1, 1e-6));
        expect(midday.precipProbabilityPct, 25);
        expect(midday.overnightFreezeWarning, isFalse);
        expect(midday.windHoldWarning, isFalse);

        final afternoon = summaries[3];
        expect(afternoon.hasData, isTrue);
        expect(afternoon.tempMinC, 10.0);
        expect(afternoon.tempMaxC, 13.0);
        expect(afternoon.maxWindGustKmh, 48.0);
        expect(afternoon.precipMm, closeTo(3 * 1.0, 1e-6));
        expect(afternoon.precipProbabilityPct, 70);
        expect(afternoon.overnightFreezeWarning, isFalse);
        expect(afternoon.windHoldWarning, isFalse);
      },
    );

    test(
      'flags overnightFreezeWarning on freeze-thaw (-4C to +5C) and windHoldWarning at 62 km/h midday',
      () {
        final day = DateTime(2026, 11, 26);
        final slots = List<HourlyWeatherPoint>.generate(24, (hour) {
          if (hour <= 5 || hour >= 16) {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: hour == 4 ? -4.0 : -1.0,
              windGustKmh: 30.0,
              precipMm: 0.0,
              precipProbabilityPct: 10,
            );
          } else if (hour <= 9) {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: 1.0,
              windGustKmh: 40.0,
              precipMm: 0.0,
              precipProbabilityPct: 15,
            );
          } else if (hour <= 12) {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: 5.0,
              windGustKmh: hour == 11 ? 62.0 : 48.0,
              precipMm: 0.4,
              precipProbabilityPct: 40,
            );
          } else {
            return HourlyWeatherPoint(
              time: day.add(Duration(hours: hour)),
              tempC: 5.0,
              windGustKmh: 54.9,
              precipMm: 0.0,
              precipProbabilityPct: 20,
            );
          }
        });

        final summaries = DayPeriodWeatherAggregator.aggregate(slots);
        final overnight = summaries[0];
        final morning = summaries[1];
        final midday = summaries[2];
        final afternoon = summaries[3];

        expect(overnight.tempMinC, -4.0);
        expect(overnight.overnightFreezeWarning, isTrue);
        expect(morning.overnightFreezeWarning, isTrue);
        expect(midday.overnightFreezeWarning, isFalse);
        expect(afternoon.overnightFreezeWarning, isFalse);

        expect(midday.maxWindGustKmh, 62.0);
        expect(midday.windHoldWarning, isTrue);
        expect(overnight.windHoldWarning, isFalse);
        expect(morning.windHoldWarning, isFalse);
        expect(afternoon.windHoldWarning, isFalse);
      },
    );

    test(
      'triggers windHoldWarning at exact 55.0 km/h threshold and handles empty/partial slots gracefully',
      () {
        final empty = DayPeriodWeatherAggregator.aggregate(const []);
        expect(empty.length, 4);
        expect(empty.map((s) => s.period).toList(), MountainDayPeriod.values);
        for (final s in empty) {
          expect(s.hasData, isFalse);
          expect(s.overnightFreezeWarning, isFalse);
          expect(s.windHoldWarning, isFalse);
        }

        final day = DateTime(2026, 11, 26);
        final partial = DayPeriodWeatherAggregator.aggregate([
          HourlyWeatherPoint(
            time: day.add(const Duration(hours: 2)),
            tempC: -2.0,
            windGustKmh: 55.0,
            precipMm: 0.0,
            precipProbabilityPct: 0,
          ),
          HourlyWeatherPoint(
            time: day.add(const Duration(hours: 7)),
            tempC: 2.0,
            windGustKmh: 20.0,
            precipMm: 0.0,
            precipProbabilityPct: 0,
          ),
        ]);

        expect(partial.length, 4);
        expect(partial[0].hasData, isTrue);
        expect(partial[0].windHoldWarning, isTrue);
        expect(partial[0].overnightFreezeWarning, isTrue);
        // Morning is +2C with no thaw (>0 before/daytime) and no precip, so no morning freeze alert.
        expect(partial[1].hasData, isTrue);
        expect(partial[1].overnightFreezeWarning, isFalse);
        expect(partial[2].hasData, isFalse);
        expect(partial[3].hasData, isFalse);
      },
    );
  });

  group('TrailDayPeriodsCard', () {
    Future<void> pumpCard(
      WidgetTester tester, {
      required Locale locale,
      required List<DayPeriodWeatherSummary> periods,
      Size size = const Size(320, 640),
      double textScale = 1.0,
      ThemeData? theme,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        MaterialApp(
          theme: theme ?? ThemeData.light(),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          builder: (context, child) {
            final data = MediaQuery.of(context);
            return MediaQuery(
              data: data.copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: TrailDayPeriodsCard(periods: periods),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    List<DayPeriodWeatherSummary> buildAlertPeriods() {
      final day = DateTime(2026, 11, 26);
      return DayPeriodWeatherAggregator.aggregate([
        HourlyWeatherPoint(
          time: day.add(const Duration(hours: 3)),
          tempC: -4.0,
          windGustKmh: 35.0,
          precipMm: 0.4,
          precipProbabilityPct: 30,
        ),
        HourlyWeatherPoint(
          time: day.add(const Duration(hours: 8)),
          tempC: 1.0,
          windGustKmh: 44.0,
          precipMm: 0.0,
          precipProbabilityPct: 20,
        ),
        HourlyWeatherPoint(
          time: day.add(const Duration(hours: 11)),
          tempC: 5.0,
          windGustKmh: 62.0,
          precipMm: 1.2,
          precipProbabilityPct: 65,
        ),
        HourlyWeatherPoint(
          time: day.add(const Duration(hours: 14)),
          tempC: 4.0,
          windGustKmh: 48.0,
          precipMm: 0.5,
          precipProbabilityPct: 45,
        ),
      ]);
    }

    for (final locale in const [Locale('en'), Locale('ro')]) {
      testWidgets(
        'renders at 320px width with textScale 1.3 and active alerts in ${locale.languageCode} without overflow',
        (tester) async {
          final periods = buildAlertPeriods();
          await pumpCard(
            tester,
            locale: locale,
            periods: periods,
            size: const Size(320, 640),
            textScale: 1.3,
          );

          expect(tester.takeException(), isNull);

          final l10n = lookupAppLocalizations(locale);
          expect(find.text(l10n.dayPeriodTitle), findsOneWidget);
          expect(find.text(l10n.dayPeriodOvernight), findsOneWidget);
          expect(find.text(l10n.dayPeriodMorning), findsOneWidget);
          expect(find.text(l10n.dayPeriodMidday), findsOneWidget);
          expect(find.text(l10n.dayPeriodAfternoon), findsOneWidget);
          expect(
            find.text(l10n.rideVerdictOvernightFreezeAlert),
            findsOneWidget,
          );
          expect(find.text(l10n.rideVerdictWindHoldRisk), findsOneWidget);
        },
      );
    }

    testWidgets(
      'supports dark and sun OutdoorTokens themes and empty periods safely',
      (tester) async {
        final periods = buildAlertPeriods();
        await pumpCard(
          tester,
          locale: const Locale('en'),
          periods: periods,
          theme: ThemeData.dark().copyWith(
            extensions: const [OutdoorTokens.dark()],
          ),
        );
        expect(tester.takeException(), isNull);

        await pumpCard(
          tester,
          locale: const Locale('ro'),
          periods: periods,
          theme: ThemeData.light().copyWith(
            extensions: const [OutdoorTokens.sun()],
          ),
        );
        expect(tester.takeException(), isNull);

        await pumpCard(
          tester,
          locale: const Locale('en'),
          periods: const [],
        );
        expect(tester.takeException(), isNull);
        expect(find.byKey(const ValueKey('trail-day-periods-card')), findsNothing);
      },
    );
  });
}
