import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:hiiko/components/trail/page/crowd_conditions_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

Comment _comment({
  required String id,
  required DateTime created,
  List<String> conditions = const [],
  String text = '',
}) {
  return Comment(
    id: id,
    text: text,
    author: 'user-$id',
    trail: 'trail-1',
    created: created,
    updated: created,
    conditions: conditions,
  );
}

Widget _wrapCard({
  required List<Comment> comments,
  required DateTime now,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: ThemeData.light(
      useMaterial3: true,
    ).copyWith(extensions: const [OutdoorTokens.light()]),
    darkTheme: ThemeData.dark(
      useMaterial3: true,
    ).copyWith(extensions: const [OutdoorTokens.dark()]),
    themeMode: themeMode,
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
        child: CrowdConditionsCard(comments: comments, now: now),
      ),
    ),
  );
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ro');
    await initializeDateFormatting('en');
  });

  final now = DateTime.utc(2026, 11, 26, 14, 0);

  group('aggregateSevenDayConditions', () {
    test('excludes reports older than 7 days and computes 7 daily buckets', () {
      final comments = <Comment>[
        _comment(
          id: 'old',
          created: now.subtract(const Duration(days: 7, minutes: 1)),
          conditions: const ['noroi'],
        ),
        _comment(
          id: 'edge-in',
          created: now.subtract(const Duration(days: 6)),
          conditions: const ['zapada'],
        ),
        _comment(
          id: 'recent-1',
          created: now.subtract(const Duration(days: 1)),
          conditions: const ['noroi', 'gheata'],
        ),
        _comment(
          id: 'recent-2',
          created: now.subtract(const Duration(hours: 2)),
          conditions: const ['marcaj_bun'],
          text: 'Vânt tare pe creastă și ceață la vârf.',
        ),
      ];

      final summary = aggregateSevenDayConditions(comments, now);
      expect(summary.totalReports, 3);
      expect(summary.shouldDisplay, isTrue);
      expect(summary.counts[CrowdConditionBucket.dry], 1);
      expect(summary.counts[CrowdConditionBucket.mud], 1);
      expect(summary.counts[CrowdConditionBucket.snow], 1);
      expect(summary.counts[CrowdConditionBucket.ice], 1);
      expect(summary.counts[CrowdConditionBucket.wind], 1);
      expect(summary.counts[CrowdConditionBucket.fog], 1);
      expect(summary.dailyBreakdown.length, 7);
      expect(
        summary.dailyBreakdown.fold<int>(0, (acc, d) => acc + d.reportCount),
        3,
      );
    });

    test(
      'does not count comments with no condition signals and returns shouldDisplay=false when < 3',
      () {
        final comments = <Comment>[
          _comment(
            id: 'c1',
            created: now.subtract(const Duration(hours: 5)),
            conditions: const ['noroi'],
          ),
          _comment(
            id: 'c2',
            created: now.subtract(const Duration(hours: 3)),
            conditions: const ['zapada'],
          ),
          _comment(
            id: 'c3-no-signal',
            created: now.subtract(const Duration(hours: 1)),
            text: 'Superbă priveliște pe tot traseul!',
          ),
        ];

        final summary = aggregateSevenDayConditions(comments, now);
        expect(summary.totalReports, 2);
        expect(summary.shouldDisplay, isFalse);
      },
    );

    test(
      'maps TrailCondition.springFlows to dry when no wet/winter hazard is tagged',
      () {
        final comments = <Comment>[
          _comment(
            id: 'c1',
            created: now.subtract(const Duration(hours: 4)),
            conditions: const ['izvorul_curge'],
          ),
          _comment(
            id: 'c2',
            created: now.subtract(const Duration(hours: 3)),
            conditions: const ['izvorul_curge', 'noroi'],
          ),
          _comment(
            id: 'c3',
            created: now.subtract(const Duration(hours: 2)),
            conditions: const ['uscat'],
          ),
        ];

        final summary = aggregateSevenDayConditions(comments, now);
        expect(summary.totalReports, 3);
        expect(summary.counts[CrowdConditionBucket.dry], 2);
        expect(summary.counts[CrowdConditionBucket.mud], 1);
      },
    );
  });

  group('CrowdConditionsCard widget', () {
    testWidgets('strictly hides card (< 3 reports in 7 days)', (tester) async {
      final twoRecentPlusOld = <Comment>[
        _comment(
          id: 'r1',
          created: now.subtract(const Duration(days: 1)),
          conditions: const ['noroi'],
        ),
        _comment(
          id: 'r2',
          created: now.subtract(const Duration(days: 2)),
          conditions: const ['zapada'],
        ),
        _comment(
          id: 'old-1',
          created: now.subtract(const Duration(days: 10)),
          conditions: const ['gheata'],
        ),
      ];

      await tester.pumpWidget(
        _wrapCard(comments: twoRecentPlusOld, now: now),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('crowd-conditions-card')),
        findsNothing,
      );
      expect(find.text('Ce zic drumeții'), findsNothing);
    });

    testWidgets(
      'renders card, title, 7-day subtitle, all 6 labels, and 7-day row when >= 3 reports',
      (tester) async {
        final comments = <Comment>[
          _comment(
            id: 'r1',
            created: now.subtract(const Duration(days: 5)),
            conditions: const ['uscat'],
          ),
          _comment(
            id: 'r2',
            created: now.subtract(const Duration(days: 3)),
            conditions: const ['noroi', 'vant'],
          ),
          _comment(
            id: 'r3',
            created: now.subtract(const Duration(days: 1)),
            conditions: const ['zapada', 'gheata'],
          ),
          _comment(
            id: 'r4',
            created: now.subtract(const Duration(hours: 2)),
            text: 'Ceață densă pe platou.',
          ),
        ];

        await tester.pumpWidget(_wrapCard(comments: comments, now: now));
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('crowd-conditions-card')),
          findsOneWidget,
        );
        expect(find.text('Ce zic drumeții'), findsOneWidget);
        expect(find.text('Ultimele 7 zile · 4 raportări'), findsOneWidget);

        // All 6 condition labels visible.
        expect(find.textContaining('Uscat'), findsOneWidget);
        expect(find.textContaining('Noroi'), findsOneWidget);
        expect(find.textContaining('Zăpadă'), findsOneWidget);
        expect(find.textContaining('Gheață'), findsOneWidget);
        expect(find.textContaining('Vânt'), findsOneWidget);
        expect(find.textContaining('Ceață'), findsOneWidget);

        // 7-day breakdown row visible.
        expect(
          find.byKey(const ValueKey('crowd-conditions-7day-row')),
          findsOneWidget,
        );
      },
    );

    for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
      for (final locale in const [Locale('ro'), Locale('en')]) {
        testWidgets(
          'zero overflow at 320x568 @ 1.3x (${themeMode.name}, ${locale.languageCode})',
          (tester) async {
            tester.view.physicalSize = const Size(320, 568);
            tester.view.devicePixelRatio = 1.0;
            addTearDown(tester.view.reset);

            final comments = <Comment>[
              _comment(
                id: 'a1',
                created: now.subtract(const Duration(days: 4)),
                conditions: const ['uscat', 'vant'],
              ),
              _comment(
                id: 'a2',
                created: now.subtract(const Duration(days: 2)),
                conditions: const ['noroi', 'ceata'],
              ),
              _comment(
                id: 'a3',
                created: now.subtract(const Duration(hours: 3)),
                conditions: const ['zapada', 'gheata'],
              ),
            ];

            await tester.pumpWidget(
              _wrapCard(
                comments: comments,
                now: now,
                themeMode: themeMode,
                locale: locale,
                textScale: 1.3,
              ),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  });
}
