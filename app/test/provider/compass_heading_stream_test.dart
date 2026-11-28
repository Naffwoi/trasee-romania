import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/compass_heading_stream_provider.dart';

const _flatNorth = <double>[1, 0, 0, 0, 1, 0, 0, 0, 1];
const _uprightEast = <double>[0, 0, -1, -1, 0, 0, 0, 1, 0];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final t0 = DateTime.utc(2026, 11, 21, 9, 39);

  ({
    ProviderContainer container,
    StreamController<AttitudeSample> source,
    List<CompassHeadingReading?> received,
    ProviderSubscription<Stream<CompassHeadingReading?>> sub,
    int Function() starts,
    int Function() stops,
  })
  harness() {
    var startCount = 0;
    var stopCount = 0;
    final source = StreamController<AttitudeSample>.broadcast(
      onListen: () => startCount++,
      onCancel: () => stopCount++,
    );
    final container = ProviderContainer(
      overrides: [
        attitudeSampleStreamFactoryProvider.overrideWithValue(
          () => source.stream,
        ),
      ],
    );
    final received = <CompassHeadingReading?>[];
    StreamSubscription<CompassHeadingReading?>? streamSub;
    final sub = container.listen(liveCompassProvider, (_, stream) {
      streamSub?.cancel();
      streamSub = stream.listen(received.add);
    }, fireImmediately: true);
    addTearDown(() async {
      await streamSub?.cancel();
      container.dispose();
      await source.close();
    });
    return (
      container: container,
      source: source,
      received: received,
      sub: sub,
      starts: () => startCount,
      stops: () => stopCount,
    );
  }

  test(
    'acquires the sensor only while watched and pauses in background',
    () async {
      final h = harness();
      expect(h.starts(), 1);
      h.source.add(AttitudeSample(matrix: _flatNorth, at: t0, accuracyDeg: 8));
      await Future<void>.delayed(Duration.zero);
      expect(h.received.last?.heading, closeTo(0, 0.1));

      h.container
          .read(compassHeadingStreamProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.paused);
      await Future<void>.delayed(Duration.zero);
      expect(h.stops(), 1);

      h.container
          .read(compassHeadingStreamProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);
      expect(h.starts(), 2);

      h.sub.close();
      await Future<void>.delayed(Duration.zero);
      expect(h.stops(), 2);
    },
  );

  test('a rot sample becomes a reading with its real accuracy', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0, accuracyDeg: 12));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.heading, closeTo(0, 0.01));
    expect(h.received.last!.accuracy, 12);
  });

  test('upright phone reports the camera direction', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _uprightEast, at: t0, accuracyDeg: 10));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.heading, closeTo(90, 0.01));
  });

  test('landscape UI rotates the top-edge heading', () async {
    final h = harness();
    h.source.add(
      AttitudeSample(
        matrix: _flatNorth,
        at: t0,
        accuracyDeg: 10,
        displayRotationDeg: 90,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.heading, closeTo(90, 0.01));
  });

  test('accuracy change alone emits a new reading', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0, accuracyDeg: 10));
    await Future<void>.delayed(Duration.zero);
    h.source.add(
      AttitudeSample(
        matrix: _flatNorth,
        at: t0.add(const Duration(milliseconds: 50)),
        accuracyDeg: 50,
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(h.received, hasLength(2));
    expect(h.received.last!.accuracy, 50);
  });

  test('bad accuracy for 3 s raises the calibration hint once', () async {
    final h = harness();
    for (var i = 0; i <= 4; i++) {
      h.source.add(
        AttitudeSample(
          matrix: _flatNorth,
          at: t0.add(Duration(seconds: i)),
          accuracyDeg: 60,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
    expect(h.container.read(compassCalibrationHintProvider), isTrue);
    h.container.read(compassCalibrationHintProvider.notifier).consume();
    for (var i = 5; i <= 12; i++) {
      h.source.add(
        AttitudeSample(
          matrix: _flatNorth,
          at: t0.add(Duration(seconds: i)),
          accuracyDeg: 60,
        ),
      );
      await Future<void>.delayed(Duration.zero);
    }
    expect(
      h.container.read(compassCalibrationHintProvider),
      isFalse,
      reason: 'once per app session',
    );
  });

  test('unknown accuracy stays null', () async {
    final h = harness();
    h.source.add(AttitudeSample(matrix: _flatNorth, at: t0));
    await Future<void>.delayed(Duration.zero);
    expect(h.received.last!.accuracy, isNull);
  });
}
