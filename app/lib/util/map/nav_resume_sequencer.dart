/// Orders the map work after the app returns to the foreground during
/// navigation (Wave F E5, T12): first frame → camera hold → one camera
/// catch-up → next frame → source pushes.
library;

import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:hiiko/util/geo/geo_math.dart' show kEarthRadiusM;

/// Follow tween is 200 ms; holding 250 ms lets it finish unseen.
const Duration kResumeCameraHold = Duration(milliseconds: 250);

/// Main plan: jump (no animation) when the camera is more than 200 m off.
const double kResumeJumpThresholdM = 200.0;

/// Below this the camera is already where the user is.
const double kResumeNudgeThresholdM = 5.0;

class NavResumeSequencer {
  NavResumeSequencer({
    Future<void> Function()? waitForFrame,
    Future<void> Function(Duration)? delay,
  }) : _waitForFrame = waitForFrame ?? _endOfFrame,
       _delay = delay ?? Future<void>.delayed;

  final Future<void> Function() _waitForFrame;
  final Future<void> Function(Duration) _delay;
  int _generation = 0;
  bool _holdCamera = false;

  /// True while camera pushes from the follow controller must be dropped.
  bool get holdCamera => _holdCamera;

  Future<void> run({
    required void Function() catchUpCamera,
    required void Function() pushSources,
  }) async {
    final gen = ++_generation;
    _holdCamera = true;
    await _waitForFrame();
    if (gen != _generation) return;
    await _delay(kResumeCameraHold);
    if (gen != _generation) return;
    _holdCamera = false;
    catchUpCamera();
    await _waitForFrame();
    if (gen != _generation) return;
    pushSources();
  }

  /// Back to background: forget the pending steps and release the hold.
  void cancel() {
    _generation++;
    _holdCamera = false;
  }

  static Future<void> _endOfFrame() => SchedulerBinding.instance.endOfFrame;
}

/// Equirectangular distance in metres; NaN in → NaN out.
double approxDistanceMeters(
  double lat1,
  double lon1,
  double lat2,
  double lon2,
) {
  final phi = (lat1 + lat2) / 2 * math.pi / 180;
  final dx = (lon2 - lon1) * math.pi / 180 * math.cos(phi);
  final dy = (lat2 - lat1) * math.pi / 180;
  return kEarthRadiusM * math.sqrt(dx * dx + dy * dy);
}
