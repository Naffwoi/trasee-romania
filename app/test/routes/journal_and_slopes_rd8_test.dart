import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:hiiko/util/format.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hiiko/components/journal/tug_of_war_stat_bar.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/compare_activities_screen.dart';
import 'package:hiiko/routes/journal_screen.dart';
import 'package:hiiko/routes/planned_trips_screen.dart';
import 'package:hiiko/services/planned_trips_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

HikeSummary _hike({
  required String key,
  required String name,
  required DateTime date,
  double distanceM = 12400,
  double gainM = 950,
  double? durationS = 14400,
}) {
  return HikeSummary(
    key: key,
    name: name,
    date: date,
    distanceM: distanceM,
    elevationGainM: gainM,
    durationS: durationS,
    track: const [
      (45.41, 25.53, 900.0),
      (45.4457, 25.4564, 2505.0),
    ],
    source: HikeSource.device,
    updated: date,
  );
}

JournalStats _stats() => JournalStats(
  year: 2026,
  hikesThisYear: 3,
  kmThisYear: 48.0,
  gainThisYear: 3100,
  kmByYear: SplayTreeMap<int, double>.from({2025: 90.0, 2026: 48.0}),
  months: const [],
  monthStreak: 1,
  peaks: [
    ClimbedPeak(
      name: 'Vârful Omu',
      lat: 45.4457,
      lon: 25.4564,
      ele: 2505,
      firstDate: DateTime(2026, 11, 26),
    ),
  ],
  massifIdsDone: const {'bucegi'},
  totalMassifs: 32,
  partial: false,
);

class _FakeTripsAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'trips': [
          {
            'id': 'trip-rd8-1',
            'title': 'Creasta Făgărașului de Iarnă',
            'massifId': 'fagaras',
            'startDate': '2026-12-12T08:00:00Z',
            'endDate': '2026-12-13T17:00:00Z',
            'inviteCode': 'RD8FAGAR',
            'liveGroupCode': 'LIVE4242',
            'sportMode': 'skiTouring',
            'notes': 'Colțari și piolet',
            'isOwner': true,
            'companionsCount': 3,
            'members': const <Object?>[],
          },
        ],
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ro');
    await initializeDateFormatting('en');
  });

  group('computeTodayHikeStats', () {
    test('aggregates only hikes matching local calendar date of now', () {
      final now = DateTime(2026, 11, 26, 15, 30);
      final hikes = [
        _hike(
          key: 'yesterday',
          name: 'Yesterday',
          date: DateTime(2026, 11, 25, 23, 50),
          distanceM: 9000,
          gainM: 600,
          durationS: 7200,
        ),
        _hike(
          key: 'today-1',
          name: 'Morning Climb',
          date: DateTime(2026, 11, 26, 7, 15),
          distanceM: 6200,
          gainM: 520,
          durationS: 5400,
        ),
        _hike(
          key: 'today-2',
          name: 'Afternoon Loop',
          date: DateTime(2026, 11, 26, 13, 0),
          distanceM: 4300,
          gainM: 310,
          durationS: 3600,
        ),
        _hike(
          key: 'tomorrow',
          name: 'Tomorrow',
          date: DateTime(2026, 11, 27, 8, 0),
          distanceM: 5000,
          gainM: 200,
          durationS: 3000,
        ),
      ];

      final today = computeTodayHikeStats(hikes, now);
      expect(today.isEmpty, isFalse);
      expect(today.hikeCount, 2);
      expect(today.distanceM, closeTo(10500, 0.01));
      expect(today.gainM, closeTo(830, 0.01));
      expect(today.durationS, closeTo(9000, 0.01));
    });

    test('returns empty TodayHikeStats when no hikes match today', () {
      final now = DateTime(2026, 11, 26, 15, 30);
      final today = computeTodayHikeStats([
        _hike(
          key: 'old',
          name: 'Old',
          date: DateTime(2026, 10, 1, 9, 0),
        ),
      ], now);

      expect(today.isEmpty, isTrue);
      expect(today.hikeCount, 0);
      expect(today.distanceM, 0);
      expect(today.gainM, 0);
      expect(today.durationS, 0);
    });
  });

  group('JournalScreen + JournalTodayStatsCard RD8-4', () {
    testWidgets(
      'shows "Statistici azi" empty message when no hike recorded today, and tabular stats when hikes exist today',
      (tester) async {
        final now = DateTime(2026, 11, 26, 15, 0);

        Widget buildApp(List<HikeSummary> hikes, ThemeMode mode, String tag) {
          return ProviderScope(
            key: ValueKey('journal-scope-$tag'),
            overrides: [
              unitProvider.overrideWithValue('metric'),
              journalNowProvider.overrideWithValue(() => now),
              myHikesProvider.overrideWith((_) async => hikes),
              journalStatsProvider.overrideWith((_) async => _stats()),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              theme: ThemeData.light(
                useMaterial3: true,
              ).copyWith(extensions: const [OutdoorTokens.light()]),
              darkTheme: ThemeData.dark(
                useMaterial3: true,
              ).copyWith(extensions: const [OutdoorTokens.dark()]),
              themeMode: mode,
              home: JournalScreen(
                mapBuilder: (_, _) => const SizedBox(
                  key: ValueKey('journal-rd8-map'),
                ),
              ),
            ),
          );
        }

        // 1. Only past hikes -> today stats card shows empty copy.
        await tester.pumpWidget(
          buildApp(
            [
              _hike(
                key: 'past-1',
                name: 'Past Bucegi',
                date: DateTime(2026, 11, 20, 9, 0),
              ),
            ],
            ThemeMode.light,
            'empty',
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('journal-today-stats-card')),
          findsOneWidget,
        );
        expect(find.text('Statistici azi'), findsOneWidget);
        expect(find.text('Nicio tură înregistrată azi.'), findsOneWidget);

        // Tooltipped back IconButton present.
        final iconButtons = tester.widgetList<IconButton>(
          find.byType(IconButton),
        );
        expect(iconButtons, isNotEmpty);
        for (final btn in iconButtons) {
          expect(btn.tooltip, isNotNull);
          expect(btn.tooltip!.trim(), isNotEmpty);
        }

        // 2. Today's hike -> renders tabular distance/gain/duration.
        await tester.pumpWidget(
          buildApp(
            [
              _hike(
                key: 'today-1',
                name: 'Vf. Omu azi',
                date: DateTime(
                  DateTime.now().year,
                  DateTime.now().month,
                  DateTime.now().day,
                  9,
                  0,
                ),
                distanceM: 12400,
                gainM: 1120,
                durationS: 10800,
              ),
            ],
            ThemeMode.dark,
            'today',
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Statistici azi'), findsOneWidget);
        expect(find.text('Nicio tură înregistrată azi.'), findsNothing);
        final todayCard = find.byKey(const ValueKey('journal-today-stats-card'));
        expect(
          find.descendant(of: todayCard, matching: find.text('12,4 km')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: todayCard, matching: find.text('1 120 m')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: todayCard,
            matching: find.text(formatDuration(const Duration(seconds: 10800))),
          ),
          findsOneWidget,
        );
      },
    );

    for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
      testWidgets(
        'JournalScreen renders zero overflow at 320x568 @ 1.3x (${mode.name})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final now = DateTime(2026, 11, 26, 15, 0);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                unitProvider.overrideWithValue('metric'),
                journalNowProvider.overrideWithValue(() => now),
                myHikesProvider.overrideWith(
                  (_) async => [
                    _hike(
                      key: 'today-narrow',
                      name: 'Vf. Omu',
                      date: DateTime(
                  DateTime.now().year,
                  DateTime.now().month,
                  DateTime.now().day,
                  9,
                  0,
                ),
                      distanceM: 14800,
                      gainM: 1350,
                      durationS: 16200,
                    ),
                  ],
                ),
                journalStatsProvider.overrideWith((_) async => _stats()),
              ],
              child: MaterialApp(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
                theme: ThemeData.light(
                  useMaterial3: true,
                ).copyWith(extensions: const [OutdoorTokens.light()]),
                darkTheme: ThemeData.dark(
                  useMaterial3: true,
                ).copyWith(extensions: const [OutdoorTokens.dark()]),
                themeMode: mode,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: JournalScreen(
                  mapBuilder: (_, _) => const SizedBox(
                    key: ValueKey('journal-narrow-map'),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  });

  group('Owner D6 restyle: PlannedTripsScreen (S2) & CompareActivitiesScreen (S9)', () {
    testWidgets(
      'CompareActivitiesScreen has tooltips on all IconButtons and zero overflow at 320x568 @ 1.3x in light & dark',
      (tester) async {
        final hikeA = _hike(
          key: 'a',
          name: 'Bucegi Cabana Babele – Vârful Omu',
          date: DateTime(2026, 8, 10),
          distanceM: 12400,
          gainM: 850,
          durationS: 14400,
        );
        final hikeB = _hike(
          key: 'b',
          name: 'Piatra Craiului Curmătura Loop',
          date: DateTime(2026, 9, 14),
          distanceM: 10100,
          gainM: 920,
          durationS: 12600,
        );

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                unitProvider.overrideWithValue('metric'),
                myHikesProvider.overrideWith((_) async => [hikeA, hikeB]),
              ],
              child: MaterialApp(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
                theme: ThemeData.light(
                  useMaterial3: true,
                ).copyWith(extensions: const [OutdoorTokens.light()]),
                darkTheme: ThemeData.dark(
                  useMaterial3: true,
                ).copyWith(extensions: const [OutdoorTokens.dark()]),
                themeMode: mode,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: CompareActivitiesScreen(
                  seed: CompareActivitiesSeed(
                    initialActivityA: hikeA,
                    initialActivityB: hikeB,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(TugOfWarStatBar), findsNWidgets(5));
          expect(find.byType(LineChart), findsOneWidget);

          final iconButtons = tester.widgetList<IconButton>(
            find.byType(IconButton),
          );
          expect(iconButtons.length, greaterThanOrEqualTo(2));
          for (final btn in iconButtons) {
            expect(btn.tooltip, isNotNull);
            expect(btn.tooltip!.trim(), isNotEmpty);
          }
        }
      },
    );

    testWidgets(
      'PlannedTripsScreen has tooltips on all IconButtons and zero overflow at 320x568 @ 1.3x in light & dark',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync(
          'planned_trips_rd8_test_',
        );
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
          ..httpClientAdapter = _FakeTripsAdapter();

        for (final mode in const [ThemeMode.light, ThemeMode.dark]) {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('planned-trips-scope-${mode.name}'),
              overrides: [
                apiProvider.overrideWithValue(dio),
                plannedTripsDirectoryProvider.overrideWithValue(
                  () async => tempDir,
                ),
                plannedTripsDeviceTokenProvider.overrideWithValue(
                  () async => 't' * 64,
                ),
              ],
              child: MaterialApp(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
                theme: ThemeData.light(
                  useMaterial3: true,
                ).copyWith(extensions: const [OutdoorTokens.light()]),
                darkTheme: ThemeData.dark(
                  useMaterial3: true,
                ).copyWith(extensions: const [OutdoorTokens.dark()]),
                themeMode: mode,
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.3)),
                  child: child!,
                ),
                home: PlannedTripsScreen(
                  nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
                ),
              ),
            ),
          );
          await tester.pump(const Duration(milliseconds: 50));
          final deadline = DateTime.now().add(const Duration(seconds: 5));
          while (DateTime.now().isBefore(deadline)) {
            if (!tester.any(find.byType(CircularProgressIndicator))) break;
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 15)),
            );
            await tester.pump(const Duration(milliseconds: 50));
          }
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.text('Creasta Făgărașului de Iarnă'), findsOneWidget);

          final iconButtons = tester.widgetList<IconButton>(
            find.byType(IconButton),
          );
          expect(iconButtons.length, greaterThanOrEqualTo(3));
          for (final btn in iconButtons) {
            expect(btn.tooltip, isNotNull);
            expect(btn.tooltip!.trim(), isNotEmpty);
          }
        }
      },
    );
  });
}
