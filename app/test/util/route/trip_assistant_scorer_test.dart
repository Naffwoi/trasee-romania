import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/trip_assistant_screen.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/route/trip_assistant_scorer.dart';

Trail _makeTrail({
  required String id,
  required String name,
  String? location,
  double distanceM = 8000,
  double elevationGainM = 400,
  double durationS = 9000,
  TrailDifficulty difficulty = TrailDifficulty.moderate,
  bool trainAccessible = false,
  bool isWaterGorge = false,
  double lat = 45.43,
  double lon = 25.47,
  double ratingAvg = 4.5,
}) {
  return Trail(
    id: id,
    name: name,
    location: location,
    distance: distanceM,
    elevationGain: elevationGainM,
    duration: durationS,
    difficulty: difficulty,
    trainAccessible: trainAccessible,
    isWaterGorge: isWaterGorge,
    lat: lat,
    lon: lon,
    ratingAvg: ratingAvg,
    created: DateTime.utc(2026, 1, 1),
    updated: DateTime.utc(2026, 1, 1),
  );
}

Comment _makeComment({
  required String trailId,
  required List<String> conditions,
  required DateTime created,
}) {
  return Comment(
    id: 'c-${created.millisecondsSinceEpoch}',
    text: 'Report',
    author: 'a-1',
    trail: trailId,
    conditions: conditions,
    created: created,
    updated: created,
  );
}

void main() {
  group('TripAssistantScorer (I4-1)', () {
    test(
      '14:00 departure scores 2h30 daylight-safe trail higher than 4h post-sunset trail',
      () {
        // Late November in Bucegi (45.43N, 25.47E): astro sunset is ~16:45 local / ~14:45 UTC.
        // Use explicit UTC/local time on Nov 24 so 14:00 + 2h30 = 16:30 (before sunset)
        // vs 14:00 + 4h = 18:00 (after sunset / civil dusk).
        final departure = DateTime(2026, 11, 24, 14, 0);

        final shortSafe = TripAssistantCandidate(
          trail: _makeTrail(
            id: 't-safe',
            name: 'Cascada Urlătoarea',
            location: 'Bucegi',
            distanceM: 7500,
            elevationGainM: 320,
            durationS: 2.5 * 3600, // 2h30 -> finishes 16:30
          ),
        );
        final longLate = TripAssistantCandidate(
          trail: _makeTrail(
            id: 't-late',
            name: 'Creasta Lungă',
            location: 'Bucegi',
            distanceM: 8000,
            elevationGainM: 380,
            durationS: 4.5 * 3600, // 4h30 -> finishes 18:30 (nightDanger)
          ),
        );

        final res = TripAssistantScorer.evaluate(
          query: TripAssistantQuery(
            departureTime: departure,
            maxDurationMinutes: 300,
            requireSunsetSafe: true,
          ),
          candidates: [longLate, shortSafe],
          now: departure,
        );

        expect(res.exactMatches, hasLength(1));
        expect(res.exactMatches.single.trail.id, 't-safe');
        expect(
          res.exactMatches.single.solarStatus,
          isNot(LightSafetyStatus.nightDanger),
        );
        expect(res.exactMatches.single.score, greaterThan(60));

        // Even when requireSunsetSafe is false, shortSafe outscores longLate
        // and longLate carries nightDanger solarStatus.
        final relaxed = TripAssistantScorer.evaluate(
          query: TripAssistantQuery(
            departureTime: departure,
            maxDurationMinutes: 300,
            requireSunsetSafe: false,
          ),
          candidates: [longLate, shortSafe],
          now: departure,
        );
        expect(relaxed.exactMatches, hasLength(2));
        expect(relaxed.exactMatches.first.trail.id, 't-safe');
        expect(
          relaxed.exactMatches.last.solarStatus,
          LightSafetyStatus.nightDanger,
        );
        expect(
          relaxed.exactMatches.first.score,
          greaterThan(relaxed.exactMatches.last.score),
        );
      },
    );

    test(
      'massif filter and recent ice hazard (<=7d) penalizes easy/family-friendly candidates',
      () {
        final now = DateTime(2026, 11, 24, 9, 0);
        final icyTrail = TripAssistantCandidate(
          trail: _makeTrail(
            id: 't-icy',
            name: 'Poteca Înghețată',
            location: 'Bucegi',
            difficulty: TrailDifficulty.easy,
            isWaterGorge: true,
            durationS: 7200,
          ),
          massifName: 'Bucegi',
          recentComments: [
            _makeComment(
              trailId: 't-icy',
              conditions: const ['gheata'],
              created: now.subtract(const Duration(days: 5)),
            ),
          ],
        );
        final cleanTrail = TripAssistantCandidate(
          trail: _makeTrail(
            id: 't-clean',
            name: 'Poteca Cu Izvor',
            location: 'Bucegi',
            difficulty: TrailDifficulty.easy,
            isWaterGorge: true,
            durationS: 7200,
          ),
          massifName: 'Bucegi',
          recentComments: [
            _makeComment(
              trailId: 't-clean',
              conditions: const ['marcaj_bun', 'izvorul_curge'],
              created: now.subtract(const Duration(days: 2)),
            ),
          ],
        );
        final wrongMassif = TripAssistantCandidate(
          trail: _makeTrail(
            id: 't-retezat',
            name: 'Lacul Bucura',
            location: 'Retezat',
            difficulty: TrailDifficulty.easy,
            isWaterGorge: true,
            durationS: 7200,
          ),
          massifName: 'Retezat',
        );

        final res = TripAssistantScorer.evaluate(
          query: TripAssistantQuery(
            massifName: 'Bucegi',
            preferredDifficulty: 'easy',
            requireFamilyFriendlyOrWater: true,
            departureTime: now,
          ),
          candidates: [icyTrail, wrongMassif, cleanTrail],
          now: now,
        );

        expect(res.exactMatches.map((e) => e.trail.id).toList(), [
          't-clean',
          't-icy',
        ]);
        expect(
          res.exactMatches.first.score,
          greaterThan(res.exactMatches.last.score + 15),
        );
      },
    );

    test(
      'returns empty exactMatches and top 3 clearly labeled near-miss alternatives when strict filters match 0 trails',
      () {
        final now = DateTime(2026, 11, 24, 9, 0);
        final candidates = [
          TripAssistantCandidate(
            trail: _makeTrail(
              id: 'f1',
              name: 'Valea Sâmbetei',
              location: 'Făgăraș',
              distanceM: 6200, // +1.2 km over 5 km limit
              durationS: 7200,
            ),
            massifName: 'Făgăraș',
          ),
          TripAssistantCandidate(
            trail: _makeTrail(
              id: 'f2',
              name: 'Bâlea - Capra',
              location: 'Făgăraș',
              distanceM: 8400,
              durationS: 10800,
            ),
            massifName: 'Făgăraș',
          ),
          TripAssistantCandidate(
            trail: _makeTrail(
              id: 'f3',
              name: 'Negoiu Sud',
              location: 'Făgăraș',
              distanceM: 12000,
              durationS: 18000,
            ),
            massifName: 'Făgăraș',
          ),
          TripAssistantCandidate(
            trail: _makeTrail(
              id: 'f4',
              name: 'Moldoveanu Marathon',
              location: 'Făgăraș',
              distanceM: 28000,
              durationS: 36000,
            ),
            massifName: 'Făgăraș',
          ),
        ];

        final res = TripAssistantScorer.evaluate(
          query: TripAssistantQuery(
            massifName: 'Făgăraș',
            maxDistanceKm: 5.0,
            departureTime: now,
          ),
          candidates: candidates,
          now: now,
        );

        expect(res.exactMatches, isEmpty);
        expect(res.nearMissAlternatives, hasLength(3));
        expect(res.nearMissAlternatives.first.trail.id, 'f1');
        expect(res.nearMissAlternatives.first.isNearMiss, isTrue);
        expect(res.nearMissAlternatives.first.nearMissLabel, contains('1,2 km'));
      },
    );

    testWidgets(
      'TripAssistantScreen 3-section wizard runs scorer and renders reason pills & safety badge',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        final candidate = TripAssistantCandidate(
          trail: _makeTrail(
            id: 't-wiz',
            name: 'Piatra Mare - Canionul Șapte Scări',
            location: 'Piatra Mare',
            distanceM: 8200,
            elevationGainM: 450,
            durationS: 7200,
            trainAccessible: true,
            isWaterGorge: true,
          ),
          massifName: 'Piatra Mare',
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              tripAssistantCandidatesProvider.overrideWithValue([candidate]),
            ],
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: TripAssistantScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Tap 09:00 departure so morning daylight is guaranteed regardless of wall clock.
        await tester.ensureVisible(find.text('09:00'));
        await tester.tap(find.text('09:00'));
        await tester.pumpAndSettle();

        await tester.ensureVisible(
          find.byKey(const ValueKey('trip-assistant-run-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('trip-assistant-run-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Piatra Mare - Canionul Șapte Scări'), findsOneWidget);
        expect(find.text(l10n.tripAssistantSafetyBadge('Bună')), findsOneWidget);
        expect(find.text('Acces cu trenul'), findsOneWidget);
      },
    );
  });
}
