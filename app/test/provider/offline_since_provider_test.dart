import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';

class _TestOnlineStatus extends OnlineStatus {
  _TestOnlineStatus(this._initial);
  final bool _initial;

  @override
  bool build() => _initial;
}

void main() {
  group('offlineSinceProvider (DD-3.16)', () {
    test(
      'starts null when online, records first offline instant, keeps it across repeated offline updates, and clears on online',
      () {
        var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(() => _TestOnlineStatus(true)),
            offlineSinceClockProvider.overrideWithValue(() => now),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(offlineSinceProvider), isNull);

        final firstOffline = DateTime.utc(2026, 11, 20, 10, 5, 0);
        now = firstOffline;
        container.read(onlineStatusProvider.notifier).markOffline();
        expect(container.read(offlineSinceProvider), firstOffline);

        // Staying offline later must keep the original outage start time.
        now = DateTime.utc(2026, 11, 20, 10, 12, 0);
        container.read(onlineStatusProvider.notifier).markOffline();
        expect(container.read(offlineSinceProvider), firstOffline);

        // Returning online clears the timestamp.
        now = DateTime.utc(2026, 11, 20, 10, 18, 0);
        container.read(onlineStatusProvider.notifier).markOnline();
        expect(container.read(offlineSinceProvider), isNull);

        // A new outage records a fresh timestamp.
        final secondOffline = DateTime.utc(2026, 11, 20, 10, 25, 0);
        now = secondOffline;
        container.read(onlineStatusProvider.notifier).markOffline();
        expect(container.read(offlineSinceProvider), secondOffline);
      },
    );

    test('records initial clock time when already offline on first read', () {
      final bootOffline = DateTime.utc(2026, 11, 20, 9, 30, 0);
      final container = ProviderContainer(
        overrides: [
          onlineStatusProvider.overrideWith(() => _TestOnlineStatus(false)),
          offlineSinceClockProvider.overrideWithValue(() => bootOffline),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(offlineSinceProvider), bootOffline);
    });
  });
}
