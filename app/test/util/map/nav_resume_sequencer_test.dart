import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/map/nav_resume_sequencer.dart';

void main() {
  late List<String> events;
  late List<Completer<void>> frames;
  late List<Completer<void>> delays;
  late NavResumeSequencer seq;

  setUp(() {
    events = <String>[];
    frames = <Completer<void>>[];
    delays = <Completer<void>>[];
    seq = NavResumeSequencer(
      waitForFrame: () {
        events.add('frame');
        return (frames..add(Completer<void>())).last.future;
      },
      delay: (d) {
        events.add('delay ${d.inMilliseconds}');
        return (delays..add(Completer<void>())).last.future;
      },
    );
  });

  Future<void> run() => seq.run(
    catchUpCamera: () => events.add('camera hold=${seq.holdCamera}'),
    pushSources: () => events.add('sources'),
  );

  test('frame → 250 ms hold → camera → next frame → sources', () async {
    final done = run();
    expect(seq.holdCamera, isTrue);
    expect(events, ['frame']);
    frames[0].complete();
    await pumpEventQueue();
    expect(events, ['frame', 'delay 250']);
    expect(seq.holdCamera, isTrue);
    delays[0].complete();
    await pumpEventQueue();
    expect(events, ['frame', 'delay 250', 'camera hold=false', 'frame']);
    frames[1].complete();
    await done;
    expect(events.last, 'sources');
    expect(events.where((e) => e.startsWith('camera')), hasLength(1));
  });

  test(
    'cancel (back to background) stops everything and releases the hold',
    () async {
      final done = run();
      seq.cancel();
      expect(seq.holdCamera, isFalse);
      frames[0].complete();
      await done;
      expect(events, ['frame']);
    },
  );

  test('a second resume supersedes the first', () async {
    final first = run();
    final second = run();
    frames[0].complete();
    frames[1].complete();
    await first;
    await pumpEventQueue();
    delays.last.complete();
    await pumpEventQueue();
    frames.last.complete();
    await second;
    expect(events.where((e) => e == 'sources'), hasLength(1));
    expect(events.where((e) => e.startsWith('camera')), hasLength(1));
  });

  test('approxDistanceMeters', () {
    expect(approxDistanceMeters(45.48, 25.59, 45.48, 25.59), 0);
    expect(
      approxDistanceMeters(45.48, 25.59, 45.481, 25.59),
      closeTo(111.2, 1),
    );
    expect(approxDistanceMeters(45.48, 25.59, 45.48, 25.6), closeTo(779, 5));
    expect(approxDistanceMeters(double.nan, 25.59, 45.48, 25.6).isNaN, isTrue);
  });
}
