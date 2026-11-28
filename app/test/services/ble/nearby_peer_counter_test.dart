import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/ble/nearby_peer_counter.dart';

void main() {
  group('NearbyPeerCounter', () {
    test('starts at 0 without running a periodic cleanup timer', () {
      fakeAsync((async) {
        final now = DateTime.utc(2026, 11, 20, 10, 0, 0);
        final counter = NearbyPeerCounter(clock: () => now);
        addTearDown(counter.dispose);

        expect(counter.count.value, 0);
        expect(counter.isTickerActive, isFalse);
        expect(async.periodicTimerCount, 0);
      });
    });

    test('dedupes same peerId and notifies only when count changes', () {
      fakeAsync((async) {
        var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
        final counter = NearbyPeerCounter(clock: () => now);
        addTearDown(counter.dispose);

        final notifications = <int>[];
        counter.count.addListener(() {
          notifications.add(counter.count.value);
        });

        // Empty / whitespace peerIds are ignored.
        counter.record('');
        counter.record('   ');
        expect(counter.count.value, 0);
        expect(notifications, isEmpty);
        expect(async.periodicTimerCount, 0);

        // First distinct peer -> 1.
        counter.record('AA:BB:CC:DD:EE:01');
        expect(counter.count.value, 1);
        expect(notifications, <int>[1]);
        expect(counter.isTickerActive, isTrue);
        expect(async.periodicTimerCount, 1);

        // Duplicate sightings of the same peer within 2 min do not re-notify.
        now = now.add(const Duration(seconds: 20));
        counter.record('AA:BB:CC:DD:EE:01');
        now = now.add(const Duration(seconds: 20));
        counter.record('  AA:BB:CC:DD:EE:01  ');
        expect(counter.count.value, 1);
        expect(notifications, <int>[1]);

        // Second distinct peer -> 2.
        counter.record('AA:BB:CC:DD:EE:02');
        expect(counter.count.value, 2);
        expect(notifications, <int>[1, 2]);
      });
    });

    test(
      'expires peers after 2-minute sliding window and stops ticker at 0',
      () {
        fakeAsync((async) {
          final start = DateTime.utc(2026, 11, 20, 10, 0, 0);
          var now = start;
          final counter = NearbyPeerCounter(clock: () => now);
          addTearDown(counter.dispose);

          final notifications = <int>[];
          counter.count.addListener(() {
            notifications.add(counter.count.value);
          });

          void advance(Duration step) {
            var remaining = step;
            const quantum = Duration(seconds: 15);
            while (remaining > Duration.zero) {
              final dt = remaining >= quantum ? quantum : remaining;
              now = now.add(dt);
              async.elapse(dt);
              remaining -= dt;
            }
          }

          counter.record('peer-a');
          counter.record('peer-b');
          expect(counter.count.value, 2);
          expect(async.periodicTimerCount, 1);

          // At t = 60s, refresh peer-a only.
          advance(const Duration(seconds: 60));
          expect(counter.count.value, 2);
          counter.record('peer-a');
          expect(counter.count.value, 2);

          // At t = 105s (1m45s), neither peer has expired yet.
          advance(const Duration(seconds: 45));
          expect(counter.count.value, 2);
          expect(counter.isTickerActive, isTrue);

          // At t = 120s (2m00s), peer-b expires while peer-a (refreshed at 60s) stays.
          advance(const Duration(seconds: 15));
          expect(counter.count.value, 1);
          expect(counter.isTickerActive, isTrue);
          expect(async.periodicTimerCount, 1);

          // At t = 180s (2m00s after peer-a's refresh), peer-a expires -> count 0, ticker stops!
          advance(const Duration(seconds: 60));
          expect(counter.count.value, 0);
          expect(counter.isTickerActive, isFalse);
          expect(async.periodicTimerCount, 0);
          expect(notifications, <int>[1, 2, 1, 0]);
        });
      },
    );

    test('clear stops ticker immediately and notifies once when non-zero', () {
      fakeAsync((async) {
        final now = DateTime.utc(2026, 11, 20, 10, 0, 0);
        final counter = NearbyPeerCounter(clock: () => now);
        addTearDown(counter.dispose);

        final notifications = <int>[];
        counter.count.addListener(() {
          notifications.add(counter.count.value);
        });

        counter.record('peer-1');
        expect(counter.count.value, 1);
        expect(async.periodicTimerCount, 1);

        counter.clear();
        expect(counter.count.value, 0);
        expect(counter.isTickerActive, isFalse);
        expect(async.periodicTimerCount, 0);
        expect(notifications, <int>[1, 0]);

        // Clearing again at 0 does not emit redundant notifications.
        counter.clear();
        expect(notifications, <int>[1, 0]);
      });
    });
  });
}
