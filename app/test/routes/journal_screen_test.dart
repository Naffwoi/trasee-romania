import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/journal_screen.dart';

HikeSummary _sampleHike() => HikeSummary(
  key: 'hike-1',
  name: 'Vf. Omu din Bușteni',
  date: DateTime(2026, 8, 12),
  distanceM: 18400,
  elevationGainM: 1450,
  track: const [
    (45.41, 25.53, 900.0),
    (45.4457, 25.4564, 2505.0),
  ],
  source: HikeSource.device,
  updated: DateTime(2026, 8, 12),
);

JournalStats _sampleStats({bool partial = false}) => JournalStats(
  year: 2026,
  hikesThisYear: 4,
  kmThisYear: 72.5,
  gainThisYear: 4200,
  kmByYear: SplayTreeMap<int, double>.from({2024: 40.0, 2025: 120.0, 2026: 72.5}),
  months: const [],
  monthStreak: 2,
  peaks: [
    ClimbedPeak(
      name: 'Vârful Omu',
      lat: 45.4457,
      lon: 25.4564,
      ele: 2505,
      firstDate: DateTime(2026, 8, 12),
    ),
    ClimbedPeak(
      name: 'Vârful Moldoveanu',
      lat: 45.5997,
      lon: 24.7361,
      ele: 2544,
      firstDate: DateTime(2025, 7, 4),
    ),
  ],
  massifIdsDone: const {'bucegi', 'fagaras'},
  totalMassifs: 32,
  partial: partial,
);

Widget _wrapJournal({
  required List<HikeSummary> hikes,
  required JournalStats stats,
  ThemeMode themeMode = ThemeMode.light,
  String? unit,
}) {
  return ProviderScope(
    overrides: [
      if (unit != null) unitProvider.overrideWithValue(unit),
      myHikesProvider.overrideWith((_) async => hikes),
      journalStatsProvider.overrideWith((_) async => stats),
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
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      themeMode: themeMode,
      home: JournalScreen(
        mapBuilder: (_, h) => Container(
          key: const ValueKey('journal-test-map'),
          color: Colors.green.shade100,
          child: Center(child: Text('tracks:${h.length}')),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets('renders hike summary and today stats card', (tester) async {
    await tester.pumpWidget(
      _wrapJournal(
        hikes: [_sampleHike()],
        stats: _sampleStats(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('journal-today-stats-card')), findsOneWidget);
    expect(find.textContaining('km'), findsWidgets);
  });

  testWidgets('renders overflow-free in light and dark themes', (tester) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      tester.view.physicalSize = const Size(360, 760);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrapJournal(
          hikes: [_sampleHike()],
          stats: _sampleStats(partial: true),
          themeMode: mode,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
