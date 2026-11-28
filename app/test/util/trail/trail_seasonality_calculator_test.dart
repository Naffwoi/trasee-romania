import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_seasonality_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/util/trail/trail_seasonality_calculator.dart';

SummitLog _logInMonth(int index, int month) {
  final dt = DateTime.utc(2026, month, 15, 10, 0);
  return SummitLog(
    id: 'log-$index',
    date: dt.toIso8601String(),
    collectionId: 'summit_logs',
    collectionName: 'summit_logs',
    created: dt,
    updated: dt,
  );
}

TrailViewPhoto _photoInMonth(int index, int month) {
  return TrailViewPhoto(
    id: 'ph-$index',
    trailId: 'trail-1',
    lat: 45.5,
    lon: 24.6,
    capturedMonth: month,
  );
}

void main() {
  group('TrailSeasonalityCalculator', () {
    test(
      'aggregates 15 summit_logs and 10 trail_view_photos concentrated in Jul-Sep',
      () {
        final logs = <SummitLog>[
          for (var i = 0; i < 5; i++) _logInMonth(i, 7),
          for (var i = 5; i < 10; i++) _logInMonth(i, 8),
          for (var i = 10; i < 15; i++) _logInMonth(i, 9),
        ];
        final photos = <TrailViewPhoto>[
          for (var i = 0; i < 3; i++) _photoInMonth(i, 7),
          for (var i = 3; i < 7; i++) _photoInMonth(i, 8),
          for (var i = 7; i < 10; i++) _photoInMonth(i, 9),
        ];

        final profile = TrailSeasonalityCalculator.compute(
          summitLogs: logs,
          trailViewPhotos: photos,
          maxElevationM: 2100.0,
        );

        expect(profile.months, hasLength(12));
        expect(profile.months[6].popularity, SeasonPopularity.high); // Jul
        expect(profile.months[7].popularity, SeasonPopularity.high); // Aug
        expect(profile.months[8].popularity, SeasonPopularity.high); // Sep
        expect(profile.bestMonths, containsAll([7, 8, 9]));
        expect(profile.months[0].popularity, SeasonPopularity.low); // Jan
        expect(profile.months[1].popularity, SeasonPopularity.low); // Feb
        expect(profile.alpineWinterAdvisory, isTrue);
      },
    );

    test(
      'synthesizes Carpathian alpine prior (<5 ascents) at 2250 m with alpineWinterAdvisory=true',
      () {
        final profile = TrailSeasonalityCalculator.compute(
          summitLogs: const [],
          trailViewPhotos: const [],
          maxElevationM: 2250.0,
        );

        expect(profile.months, hasLength(12));
        expect(profile.alpineWinterAdvisory, isTrue);

        // Jul-Aug high
        expect(profile.months[6].popularity, SeasonPopularity.high);
        expect(profile.months[7].popularity, SeasonPopularity.high);

        // Jun, Sep medium
        expect(profile.months[5].popularity, SeasonPopularity.medium);
        expect(profile.months[8].popularity, SeasonPopularity.medium);

        // Nov-Apr low
        for (final monthIndex in [10, 11, 0, 1, 2, 3]) {
          expect(
            profile.months[monthIndex].popularity,
            SeasonPopularity.low,
            reason: 'month ${monthIndex + 1} should be low at 2250m',
          );
        }
        expect(profile.bestMonths, [7, 8]);
      },
    );

    test(
      'synthesizes extended Apr-Nov seasonality at 850 m with alpineWinterAdvisory=false',
      () {
        final profile = TrailSeasonalityCalculator.compute(
          summitLogs: const [],
          trailViewPhotos: const [],
          maxElevationM: 850.0,
        );

        expect(profile.months, hasLength(12));
        expect(profile.alpineWinterAdvisory, isFalse);

        // Apr..Nov are all medium or high (never low)
        for (var m = 3; m <= 10; m++) {
          expect(
            profile.months[m].popularity,
            isNot(SeasonPopularity.low),
            reason: 'month ${m + 1} should be >= medium at 850m',
          );
        }
        // Dec-Mar low
        for (final m in [11, 0, 1, 2]) {
          expect(profile.months[m].popularity, SeasonPopularity.low);
        }
      },
    );

    test('sets alpineWinterAdvisory strictly at maxElevationM >= 1800.0', () {
      final atThreshold = TrailSeasonalityCalculator.compute(
        maxElevationM: 1800.0,
      );
      final belowThreshold = TrailSeasonalityCalculator.compute(
        maxElevationM: 1799.9,
      );
      expect(atThreshold.alpineWinterAdvisory, isTrue);
      expect(belowThreshold.alpineWinterAdvisory, isFalse);
    });
  });

  group('TrailSeasonalityCard', () {
    testWidgets(
      'renders 12 month bars, best months label, and winter advisory banner only when >= 1800 m',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        final alpineProfile = TrailSeasonalityCalculator.compute(
          maxElevationM: 2250.0,
        );

        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(body: TrailSeasonalityCard(profile: alpineProfile)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(l10n.seasonalityTitle), findsOneWidget);
        expect(find.text(l10n.seasonalityWinterAdvisory), findsOneWidget);
        for (var m = 1; m <= 12; m++) {
          expect(
            find.byKey(ValueKey('seasonality-bar-$m')),
            findsOneWidget,
          );
        }

        // Low-elevation trail hides winter advisory
        final valleyProfile = TrailSeasonalityCalculator.compute(
          maxElevationM: 850.0,
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(body: TrailSeasonalityCard(profile: valleyProfile)),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(l10n.seasonalityWinterAdvisory), findsNothing);
      },
    );
  });
}
