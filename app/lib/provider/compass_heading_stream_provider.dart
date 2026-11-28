import 'dart:async';

import 'package:flutter/widgets.dart'
    show AppLifecycleState, WidgetsBinding, WidgetsBindingObserver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/services/power/mountain_motion_channel.dart';
import 'package:hiiko/util/map/heading_math.dart';

/// Smoothed device compass reading (degrees clockwise from true north) and
/// its accuracy in degrees (`null` = the sensor cannot say).
class CompassHeadingReading {
  final double heading;
  final double? accuracy;

  const CompassHeadingReading({
    required this.heading,
    this.accuracy,
  });
}

/// One attitude sample from the motion plugin (contract C-3 `rot`).
class AttitudeSample {
  const AttitudeSample({
    required this.matrix,
    required this.at,
    this.accuracyDeg,
    this.displayRotationDeg = 0,
  });

  /// Row-major device→world (X east, Y true north, Z up).
  final List<double> matrix;
  final DateTime at;

  /// Degrees; null = unknown.
  final double? accuracyDeg;

  /// 0, 90, 180 or 270 (see [remapForDisplayRotation]).
  final int displayRotationDeg;
}

/// Native attitude rate: 20 Hz, same as the old flutter_rotation_sensor setup.
const Duration kCompassSamplePeriod = Duration(milliseconds: 50);

/// Accuracy above which the calibration hint is raised.
const double kCompassBadAccuracyDeg = 35.0;

/// How long the accuracy must stay bad before the hint is raised.
const Duration kCompassBadAccuracyHold = Duration(seconds: 3);

/// Adapts the motion channel's `rot` events. The stream starts native
/// attitude updates on listen and stops them on cancel.
Stream<AttitudeSample> attitudeSamplesFromChannel(
  MountainMotionChannel channel, {
  Duration period = kCompassSamplePeriod,
}) {
  if (!channel.isSupported) return const Stream<AttitudeSample>.empty();
  StreamSubscription<MountainMotionEvent>? sub;
  late final StreamController<AttitudeSample> controller;
  controller = StreamController<AttitudeSample>(
    onListen: () {
      sub = channel.events
          .where((e) => e.kind == MountainMotionEventKind.rot)
          .listen((e) {
            final m = e.rotationMatrix;
            if (m == null || m.length != 9) return;
            final acc = e.headingAccuracyDeg;
            controller.add(
              AttitudeSample(
                matrix: m,
                at: e.at ?? DateTime.now(),
                accuracyDeg: acc == null || !acc.isFinite || acc < 0
                    ? null
                    : acc,
                displayRotationDeg: e.displayRotationDeg ?? 0,
              ),
            );
          });
      unawaited(channel.startAttitude(period: period));
    },
    onCancel: () async {
      await sub?.cancel();
      sub = null;
      await channel.stopAttitude();
      await channel.detach();
    },
  );
  return controller.stream;
}

/// Injectable attitude source (tests override it).
final attitudeSampleStreamFactoryProvider =
    Provider<Stream<AttitudeSample> Function()>((ref) {
      return () => attitudeSamplesFromChannel(MountainMotionChannel());
    });

/// True once per app session when the compass accuracy stayed worse than
/// [kCompassBadAccuracyDeg] (or unknown) for [kCompassBadAccuracyHold].
/// The UI shows `compass_calibrate_hint` and calls [CompassCalibrationHint.consume].
final compassCalibrationHintProvider =
    NotifierProvider<CompassCalibrationHint, bool>(CompassCalibrationHint.new);

class CompassCalibrationHint extends Notifier<bool> {
  bool _raisedThisSession = false;
  DateTime? _badSince;

  @override
  bool build() => false;

  void onReading(double? accuracyDeg, DateTime at) {
    final bad = accuracyDeg == null || accuracyDeg > kCompassBadAccuracyDeg;
    if (!bad) {
      _badSince = null;
      return;
    }
    final since = _badSince ??= at;
    if (!_raisedThisSession &&
        at.difference(since) >= kCompassBadAccuracyHold) {
      _raisedThisSession = true;
      state = true;
    }
  }

  void consume() => state = false;
}

final compassHeadingStreamProvider =
    NotifierProvider<CompassHeadingStream, Stream<CompassHeadingReading?>>(
      CompassHeadingStream.new,
    );

/// Scopes live compass sensor usage to widget lifetime; stops hardware subscription
/// when the last map unmounts or when the app enters the background.
final liveCompassProvider =
    Provider.autoDispose<Stream<CompassHeadingReading?>>((ref) {
      final notifier = ref.read(compassHeadingStreamProvider.notifier);
      notifier.acquire();
      ref.onDispose(notifier.release);
      return notifier.replaying;
    });

class CompassHeadingStream extends Notifier<Stream<CompassHeadingReading?>>
    with WidgetsBindingObserver {
  final _filter = CircularHeadingFilter(alpha: 0.22, deadbandDeg: 0.5);
  StreamSubscription<AttitudeSample>? _sensorSub;
  late StreamController<CompassHeadingReading?> _controller;
  late Stream<CompassHeadingReading?> replaying;

  CompassHeadingReading? _latest;
  bool _wasUpright = false;
  int _consumers = 0;
  bool _uiSuspended = false;

  void acquire() {
    _consumers++;
    if (_consumers == 1 && !_uiSuspended) {
      _startSensor();
    }
  }

  void release() {
    if (_consumers > 0) _consumers--;
    if (_consumers == 0) {
      _stopSensor();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final suspend = switch (state) {
      AppLifecycleState.paused ||
      AppLifecycleState.hidden ||
      AppLifecycleState.detached => true,
      AppLifecycleState.resumed || AppLifecycleState.inactive => false,
    };
    if (suspend == _uiSuspended) return;
    _uiSuspended = suspend;
    if (suspend) {
      _stopSensor();
    } else if (_consumers > 0) {
      _startSensor();
    }
  }

  void _startSensor() {
    if (_sensorSub != null || _consumers == 0 || _uiSuspended) return;
    final factory = ref.read(attitudeSampleStreamFactoryProvider);
    try {
      _sensorSub = factory().listen(
        _onAttitude,
        onError: (_) {
          // Degrade gracefully when the sensor is unavailable.
        },
      );
    } catch (_) {
      // Degrade gracefully when the platform plugin is unavailable.
      _sensorSub = null;
    }
  }

  void _onAttitude(AttitudeSample sample) {
    if (_controller.isClosed) return;
    final m = sample.displayRotationDeg == 0
        ? sample.matrix
        : remapForDisplayRotation(sample.matrix, sample.displayRotationDeg);
    final mh = headingFromRotationMatrix(m, wasUpright: _wasUpright);
    if (mh == null) return; // malformed sample: keep the last reading
    _wasUpright = mh.upright;
    final acc = sample.accuracyDeg;
    ref
        .read(compassCalibrationHintProvider.notifier)
        .onReading(acc, sample.at);
    final smoothed = _filter.update(mh.deg);
    final heading = smoothed ?? _filter.current;
    if (heading == null) return;
    final previous = _latest;
    final accuracyBucketChanged =
        previous == null ||
        coneHalfAngleFromAccuracy(previous.accuracy) !=
            coneHalfAngleFromAccuracy(acc) ||
        (previous.accuracy == null) != (acc == null);
    if (smoothed == null && !accuracyBucketChanged) return;
    _latest = CompassHeadingReading(heading: heading, accuracy: acc);
    _controller.add(_latest);
  }

  void _stopSensor() {
    _sensorSub?.cancel();
    _sensorSub = null;
    _filter.reset();
    _latest = null;
    _wasUpright = false;
  }

  @override
  Stream<CompassHeadingReading?> build() {
    _controller = StreamController<CompassHeadingReading?>.broadcast();
    WidgetsBinding.instance.addObserver(this);

    final ghost = _controller.stream.listen(null, onError: (_) {});
    ref.onDispose(() {
      WidgetsBinding.instance.removeObserver(this);
      ghost.cancel();
      _stopSensor();
      _controller.close();
    });

    replaying = Stream<CompassHeadingReading?>.multi((listener) {
      final latest = _latest;
      if (latest != null) listener.add(latest);
      final sub = _controller.stream.listen(
        listener.add,
        onError: listener.addError,
        onDone: listener.close,
      );
      listener.onCancel = sub.cancel;
    }, isBroadcast: true);

    return _controller.stream;
  }
}
