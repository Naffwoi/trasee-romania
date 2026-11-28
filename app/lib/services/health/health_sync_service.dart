import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

@immutable
class HealthWorkoutWriteRequest {
  const HealthWorkoutWriteRequest({
    required this.start,
    required this.end,
    required this.distanceM,
    required this.elevationGainM,
    required this.caloriesKcal,
    required this.title,
  });

  final DateTime start;
  final DateTime end;
  final double distanceM;
  final double elevationGainM;
  final double caloriesKcal;
  final String title;
}

enum HealthSyncAvailability {
  /// Native Health Connect / HealthKit adapter disabled by DI-15 build gate
  /// (`pubspec.yaml` / Podfile kept untouched).
  unavailableByBuildGate,
  disconnected,
  connected,
}

/// Clean boundary (`DI-15`, `I4-4`) for syncing finished hikes as `HIKING`
/// workouts to Android Health Connect / Apple HealthKit without coupling
/// `CalorieEstimator` or `WatchGpxExporter` to native SDK availability.
abstract class HealthSyncService {
  HealthSyncAvailability get availability;

  bool get isConnected => availability == HealthSyncAvailability.connected;

  Future<bool> requestAuthorization();

  Future<bool> writeHikingWorkout(HealthWorkoutWriteRequest request);
}

/// Default safe adapter used while the native `health` plugin remains gated off
/// per `DI-15` (zero crashes, clear UI status).
class GatedHealthSyncService implements HealthSyncService {
  const GatedHealthSyncService();

  @override
  HealthSyncAvailability get availability =>
      HealthSyncAvailability.unavailableByBuildGate;

  @override
  bool get isConnected => false;

  @override
  Future<bool> requestAuthorization() async => false;

  @override
  Future<bool> writeHikingWorkout(HealthWorkoutWriteRequest request) async =>
      false;
}

final healthSyncServiceProvider = Provider<HealthSyncService>(
  (_) => const GatedHealthSyncService(),
);
