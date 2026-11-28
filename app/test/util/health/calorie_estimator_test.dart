import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/services/health/health_sync_service.dart';
import 'package:hiiko/util/health/calorie_estimator.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

class _NoopTourPublish extends TourPublish {
  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  @override
  Future<PublishOutcome> publishTour(TourPublishRequest r) async =>
      PublishOutcome.sent;
}

class _FakeConnectedHealthSyncService implements HealthSyncService {
  final List<HealthWorkoutWriteRequest> writtenWorkouts = [];

  @override
  HealthSyncAvailability get availability => HealthSyncAvailability.connected;

  @override
  bool get isConnected => true;

  @override
  Future<bool> requestAuthorization() async => true;

  @override
  Future<bool> writeHikingWorkout(HealthWorkoutWriteRequest request) async {
    writtenWorkouts.add(request);
    return true;
  }
}

/// Generates uniform synthetic samples over [duration] at [speedKmh] and
/// constant [gradePct] (`dEle / ds * 100`).
List<CalorieTrackSample> _syntheticWalk({
  required double speedKmh,
  required double gradePct,
  Duration duration = const Duration(hours: 1),
  int steps = 120,
}) {
  final speedMps = speedKmh / 3.6;
  final dtSec = duration.inSeconds / steps;
  final dsMeters = speedMps * dtSec;
  final dEleMeters = dsMeters * (gradePct / 100.0);
  const metersPerDegLat = 111320.0;

  final start = DateTime.utc(2026, 11, 24, 9, 0);
  return <CalorieTrackSample>[
    for (var i = 0; i <= steps; i++)
      CalorieTrackSample(
        lat: 45.0 + (dsMeters * i) / metersPerDegLat,
        lon: 25.0,
        elevationM: 1000.0 + dEleMeters * i,
        time: start.add(Duration(milliseconds: (dtSec * 1000 * i).round())),
      ),
  ];
}

void main() {
  group('CalorieEstimator — CI-12 Pandolf (1977) + Santee (2001)', () {
    test('1h flat trail walk (75 kg + 6 kg pack, 4.0 km/h, 0% grade, eta=1.2) lands in [290, 410] kcal', () {
      final samples = _syntheticWalk(speedKmh: 4.0, gradePct: 0.0);
      final estimate = CalorieEstimator.estimateFromSamples(
        samples,
        bodyWeightKg: 75.0,
        packWeightKg: 6.0,
        terrain: TerrainSurfaceFactor.trail,
      );

      expect(estimate.totalKcal, inInclusiveRange(290.0, 410.0));
      expect(estimate.activeDuration.inMinutes, 60);
    });

    test('1h steep +15% climb burns >= 2.0x calories compared to flat walk', () {
      final flat = CalorieEstimator.estimateFromSamples(
        _syntheticWalk(speedKmh: 4.0, gradePct: 0.0),
        bodyWeightKg: 75.0,
        packWeightKg: 6.0,
        terrain: TerrainSurfaceFactor.trail,
      );
      final climb15 = CalorieEstimator.estimateFromSamples(
        _syntheticWalk(speedKmh: 4.0, gradePct: 15.0),
        bodyWeightKg: 75.0,
        packWeightKg: 6.0,
        terrain: TerrainSurfaceFactor.trail,
      );

      expect(climb15.totalKcal, greaterThanOrEqualTo(flat.totalKcal * 2.0));
    });

    test('heavier 18 kg pack burns more than 0 kg pack, and -18% descent never drops below >= 1.2 * BMR (> 70 kcal/h)', () {
      final walkSamples = _syntheticWalk(speedKmh: 4.0, gradePct: 8.0);
      final lightPack = CalorieEstimator.estimateFromSamples(
        walkSamples,
        bodyWeightKg: 75.0,
        packWeightKg: 0.0,
      );
      final heavyPack = CalorieEstimator.estimateFromSamples(
        walkSamples,
        bodyWeightKg: 75.0,
        packWeightKg: 18.0,
      );

      expect(heavyPack.totalKcal, greaterThan(lightPack.totalKcal));

      final steepDescent = CalorieEstimator.estimateFromSamples(
        _syntheticWalk(speedKmh: 4.0, gradePct: -18.0),
        bodyWeightKg: 75.0,
        packWeightKg: 6.0,
      );
      expect(steepDescent.totalKcal, greaterThan(70.0));
      final bmrFloorKcal = (1.2 * CalorieEstimator.basalMetabolicWatts(75.0) * 3600.0) / 4184.0;
      expect(steepDescent.totalKcal, greaterThanOrEqualTo(bmrFloorKcal - 0.1));
    });

    test('stationary / rest segments use light rest rate (~1.3 * BMR) rather than zero', () {
      final start = DateTime.utc(2026, 11, 24, 10, 0);
      final restSamples = <CalorieTrackSample>[
        CalorieTrackSample(lat: 45.4, lon: 25.4, elevationM: 1800, time: start),
        CalorieTrackSample(
          lat: 45.4,
          lon: 25.4,
          elevationM: 1800,
          time: start.add(const Duration(minutes: 30)),
        ),
      ];

      final rest = CalorieEstimator.estimateFromSamples(
        restSamples,
        bodyWeightKg: 75.0,
        packWeightKg: 6.0,
      );
      expect(rest.totalKcal, greaterThan(35.0));
      expect(rest.totalKcal, lessThan(90.0));
    });

    test('estimateFromSummary computes plausible burn when GPX points are absent', () {
      final summary = CalorieEstimator.estimateFromSummary(
        distanceMeters: 8000,
        elevationGainMeters: 650,
        elevationLossMeters: 650,
        duration: const Duration(hours: 3),
        bodyWeightKg: 75.0,
        packWeightKg: 6.0,
      );
      expect(summary.totalKcal, inInclusiveRange(800.0, 1800.0));
    });
  });

  group('TourDoneScreen — I4-4 calorie card & HealthSyncService workout write', () {
    testWidgets('renders caloriesEstimatedLabel (~kcal) and writes workout when HealthSyncService is connected', (tester) async {
      final fakeHealth = _FakeConnectedHealthSyncService();
      final emptyPeakFinder = OfflinePeakFinder.fromPeaks(const []);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourPublishProvider.overrideWith(_NoopTourPublish.new),
            tourPeakFinderProvider.overrideWithValue(emptyPeakFinder),
            healthSyncServiceProvider.overrideWithValue(fakeHealth),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: TourDoneScreen(
              args: TourDoneArgs(
                localId: 'local-cal-1',
                originalTrailId: 'trail-cal-1',
                trailName: 'Cabana Mălăiești',
                stats: const NavigationStats(
                  distanceMeters: 8200,
                  elapsed: Duration(hours: 3),
                  elevationGainMeters: 680,
                  elevationLossMeters: 120,
                ),
                startedAt: DateTime.utc(2026, 8, 15, 8, 0),
                endedAt: DateTime.utc(2026, 8, 15, 11, 0),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tour-done-calories-card')), findsOneWidget);
      expect(find.text('Consum estimat'), findsOneWidget);
      expect(find.textContaining('kcal'), findsOneWidget);
      expect(find.byKey(const ValueKey('tour-done-health-sync-btn')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('tour-done-health-sync-btn')));
      await tester.tap(find.byKey(const ValueKey('tour-done-health-sync-btn')));
      await tester.pumpAndSettle();

      expect(fakeHealth.writtenWorkouts, hasLength(1));
      expect(fakeHealth.writtenWorkouts.single.title, 'Cabana Mălăiești');
      expect(fakeHealth.writtenWorkouts.single.distanceM, 8200);
      expect(fakeHealth.writtenWorkouts.single.caloriesKcal, greaterThan(700));
    });
  });
}
