import 'package:flutter_riverpod/flutter_riverpod.dart';

class Map3dController extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;

  void toggle() => state = !state;
}

final map3dProvider = NotifierProvider<Map3dController, bool>(
  Map3dController.new,
);

/// Tracks whether the one-time 3D tilt gesture hint has already been shown
/// in the current app session.
class Map3dHintDismissedController extends Notifier<bool> {
  @override
  bool build() => false;

  void markDismissed() => state = true;
}

final map3dHintDismissedProvider =
    NotifierProvider<Map3dHintDismissedController, bool>(
      Map3dHintDismissedController.new,
    );

/// Simulated solar timestamp for map hillshade sun scrubbing (`RD8-1`).
/// `null` means live / current wall-clock time.
class SunSimulationTimeController extends Notifier<DateTime?> {
  @override
  DateTime? build() => null;

  void set(DateTime time) => state = time;

  void resetToNow() => state = null;
}

final sunSimulationTimeProvider =
    NotifierProvider<SunSimulationTimeController, DateTime?>(
      SunSimulationTimeController.new,
    );
