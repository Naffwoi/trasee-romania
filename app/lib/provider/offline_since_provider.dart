import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/provider/online_status_provider.dart';

/// Injectable clock for [offlineSinceProvider] so tests can advance time
/// deterministically.
final offlineSinceClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Keep-alive notifier recording the timestamp when the app first went offline,
/// clearing back to `null` once connectivity returns (DD-3.16).
class OfflineSinceNotifier extends Notifier<DateTime?> {
  OfflineSinceNotifier({DateTime Function()? clock}) : _clock = clock;

  final DateTime Function()? _clock;

  @override
  DateTime? build() {
    final DateTime Function() nowFn =
        _clock ?? ref.read(offlineSinceClockProvider);
    ref.listen<bool>(onlineStatusProvider, (previous, isOnline) {
      if (isOnline) {
        if (state != null) state = null;
      } else {
        state ??= nowFn();
      }
    });
    final initiallyOnline = ref.read(onlineStatusProvider);
    return initiallyOnline ? null : nowFn();
  }
}

final offlineSinceProvider = NotifierProvider<OfflineSinceNotifier, DateTime?>(
  OfflineSinceNotifier.new,
);
