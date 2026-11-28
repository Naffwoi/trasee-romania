import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/routes/trip_assistant_screen.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/trip_assistant_scorer.dart';

class _FixedFitnessPaceNotifier extends FitnessPaceNotifier {
  _FixedFitnessPaceNotifier(this._level);
  final FitnessPaceLevel _level;

  @override
  FitnessPaceLevel build() => _level;
}

Trail _sampleTrail() => Trail(
  id: 't1',
  name: 'Piatra Craiului Loop',
  created: DateTime(2025, 1, 1),
  updated: DateTime(2025, 1, 1),
  distance: 9000,
  elevationGain: 600,
  elevationLoss: 600,
  duration: 10800, // 3h moderate
  difficulty: TrailDifficulty.moderate,
  lat: 45.53,
  lon: 25.22,
);

Future<void> _pumpScreen(
  WidgetTester tester, {
  required FitnessPaceLevel paceLevel,
}) async {
  await tester.pumpWidget(
    ProviderScope(
      key: ValueKey(paceLevel),
      overrides: [
        unitProvider.overrideWithValue('metric'),
        fitnessPaceProvider.overrideWith(
          () => _FixedFitnessPaceNotifier(paceLevel),
        ),
        tripAssistantCandidatesProvider.overrideWithValue([
          TripAssistantCandidate(trail: _sampleTrail()),
        ]),
      ],
      child: const MaterialApp(
        locale: Locale('en'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: TripAssistantScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'TripAssistantScreen passes fitnessPaceProvider to TripAssistantScorer.evaluate',
    (tester) async {
      // With 4h (240 min) default max duration and 3h base trail:
      // - At fast pace (0.85x => ~153 min), it fits within 4h as an exact match.
      await _pumpScreen(tester, paceLevel: FitnessPaceLevel.fast);
      final runBtn = find.byKey(const ValueKey('trip-assistant-run-btn'));
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      expect(find.text('Piatra Craiului Loop'), findsOneWidget);

      final fastTexts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((s) => s.contains('h') || s.contains('m'))
          .toList();

      await _pumpScreen(tester, paceLevel: FitnessPaceLevel.relaxed);
      await tester.ensureVisible(runBtn);
      await tester.tap(runBtn);
      await tester.pumpAndSettle();

      final relaxedTexts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((s) => s.contains('h') || s.contains('m'))
          .toList();

      expect(relaxedTexts, isNot(equals(fastTexts)));
    },
  );
}
