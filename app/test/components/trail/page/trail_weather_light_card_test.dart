import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/page/trail_weather_light_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/live/trail_environment_models.dart';
import 'package:hiiko/services/route_weather_timeline_service.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';
import 'package:hiiko/util/weather/day_period_weather_aggregator.dart';

Gpx _sampleGpx() => Gpx()
  ..trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(lat: 45.41, lon: 25.53, ele: 900),
            Wpt(lat: 45.45, lon: 25.46, ele: 2505),
          ],
        ),
      ],
    ),
  ];

Widget _wrap(
  Widget child, {
  ThemeData? theme,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
}) {
  return ProviderScope(
    child: MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      locale: locale,
      supportedLocales: AppLocalizations.supportedLocales,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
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
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('TrailWeatherLightCard', () {
    testWidgets('returns SizedBox.shrink when no sub-blocks would render', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrap(
          const TrailWeatherLightCard(
            trailId: '',
            showsServerSections: false,
            isLiveSummaryEligible: false,
            gpx: null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Vremea și lumina'), findsNothing);
      expect(find.byKey(const ValueKey('trail-time')), findsNothing);
      expect(find.byKey(const ValueKey('trail-today-strip')), findsNothing);
    });

    testWidgets(
      'collapses cleanly when unsynced with GPX after sunset (timeCheck == null)',
      (tester) async {
        await tester.pumpWidget(
          _wrap(
            TrailWeatherLightCard(
              trailId: '',
              showsServerSections: false,
              isLiveSummaryEligible: false,
              gpx: _sampleGpx(),
              clock: () => DateTime(2026, 11, 20, 19, 0),
              timeCheckFn: ({required gpx, required now, displayDurationSec}) =>
                  null,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Vremea și lumina'), findsNothing);
      },
    );

    testWidgets(
      'renders unified header, sunset verdict (trail-time), 14d conditions, environment, day periods, and route weather in order',
      (tester) async {
        final now = DateTime(2026, 11, 20, 9, 0);
        final comments = [
          Comment(
            id: 'c1',
            text: 'Noroi pe urcare',
            author: 'a1',
            trail: 'trail-omu',
            created: now.subtract(const Duration(days: 2)),
            updated: now.subtract(const Duration(days: 2)),
            conditions: const ['noroi'],
          ),
        ];
        const envData = TrailEnvironmentPayload(
          weather: MountainWeatherSummary(
            elevationM: 2505,
            temperatureC: 2.0,
            apparentTempC: -3.0,
            windGustsKmh: 35,
            ridgeWindPeakKmh: 40,
            ridgeWindSeverity: 'none',
            freezingLevelM: 2100,
            freezingOnTrail: true,
            snowDepthCm: 10,
            thunderstormRisk: false,
            attribution: 'Open-Meteo',
          ),
          hazards: [],
        );
        final dayPeriods = [
          DayPeriodWeatherSummary(
            period: MountainDayPeriod.morning,
            tempMinC: 1,
            tempMaxC: 4,
            maxWindGustKmh: 25,
            precipMm: 0,
            precipProbabilityPct: 10,
            hasData: true,
          ),
        ];
        final timeline = RouteWeatherTimeline(
          generatedAt: now,
          isOfflineFallback: true,
          checkpoints: [
            RouteWeatherCheckpoint(
              labelKey: 'start',
              distanceM: 0,
              elevationM: 900,
              estimatedTime: now,
              ridgeSunset: DateTime(2026, 11, 20, 16, 45),
              isAfterRidgeSunset: false,
            ),
            RouteWeatherCheckpoint(
              labelKey: 'finish',
              distanceM: 12000,
              elevationM: 900,
              estimatedTime: now.add(const Duration(hours: 5)),
              ridgeSunset: DateTime(2026, 11, 20, 16, 45),
              isAfterRidgeSunset: false,
            ),
          ],
        );

        await tester.pumpWidget(
          _wrap(
            TrailWeatherLightCard(
              trailId: 'trail-omu',
              gpx: _sampleGpx(),
              displayDurationSec: 18000,
              showsServerSections: true,
              isLiveSummaryEligible: true,
              recentComments: comments,
              dayPeriods: dayPeriods,
              weatherPoints: const [
                (lat: 45.41, lon: 25.53, ele: 900.0),
                (lat: 45.45, lon: 25.46, ele: 2505.0),
              ],
              initialEnvironmentData: envData,
              initialRouteTimeline: timeline,
              clock: () => now,
              timeCheckFn: ({required gpx, required now, displayDurationSec}) =>
                  TrailTimeCheck(
                    arriveTop: DateTime(2026, 11, 20, 12, 0),
                    finishAt: DateTime(2026, 11, 20, 14, 0),
                    sunset: DateTime(2026, 11, 20, 16, 45),
                    latestStart: DateTime(2026, 11, 20, 11, 45),
                    status: TrailTimeStatus.tight,
                    topLat: 45.45,
                    topLon: 25.46,
                    topEle: 2505,
                  ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Vremea'), findsOneWidget);
        expect(find.text('Pe ore'), findsOneWidget);
        expect(find.byKey(const ValueKey('trail-time')), findsOneWidget);
        expect(find.byKey(const ValueKey('trail-today-strip')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('trail-day-periods-card')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('route-weather-strip')),
          findsOneWidget,
        );

        final timeY = tester.getTopLeft(find.byKey(const ValueKey('trail-time'))).dy;
        final todayY = tester.getTopLeft(find.byKey(const ValueKey('trail-today-strip'))).dy;
        final dayPeriodsY = tester.getTopLeft(find.byKey(const ValueKey('trail-day-periods-card'))).dy;
        final routeWeatherY = tester.getTopLeft(find.byKey(const ValueKey('route-weather-strip'))).dy;

        expect(timeY, lessThan(todayY));
        expect(todayY, lessThan(dayPeriodsY));
        expect(dayPeriodsY, lessThan(routeWeatherY));
      },
    );

    testWidgets('zero overflow at 320x568 with textScaleFactor 1.3', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime(2026, 11, 20, 12, 30);
      await tester.pumpWidget(
        _wrap(
          TrailWeatherLightCard(
            trailId: 'trail-narrow',
            gpx: _sampleGpx(),
            displayDurationSec: 14400,
            showsServerSections: true,
            isLiveSummaryEligible: false,
            recentComments: [
              Comment(
                id: 'c1',
                text: 'Zăpadă',
                author: 'a1',
                trail: 'trail-narrow',
                created: now.subtract(const Duration(days: 1)),
                updated: now.subtract(const Duration(days: 1)),
                conditions: const ['zapada', 'gheata'],
              ),
            ],
            clock: () => now,
            timeCheckFn: ({required gpx, required now, displayDurationSec}) =>
                TrailTimeCheck(
                  arriveTop: DateTime(2026, 11, 20, 14, 30),
                  finishAt: DateTime(2026, 11, 20, 16, 30),
                  sunset: DateTime(2026, 11, 20, 16, 45),
                  latestStart: DateTime(2026, 11, 20, 12, 45),
                  status: TrailTimeStatus.tight,
                  topLat: 45.45,
                  topLon: 25.46,
                  topEle: 2505,
                ),
          ),
          textScale: 1.3,
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Vremea'), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-time')), findsOneWidget);
      expect(find.byKey(const ValueKey('trail-today-strip')), findsOneWidget);
    });
  });
}
