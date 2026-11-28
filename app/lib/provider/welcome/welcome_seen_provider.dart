import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// Lightweight disk-backed flag recording whether the first-launch welcome
/// screen has already been shown and dismissed (or left for sign-in / sign-up).
///
/// Stored as a tiny marker file in the app support directory so it survives
/// restarts without requiring an ObjectBox schema change or `build_runner`,
/// and loaded synchronously before `runApp` so the router never flickers
/// through `/welcome` on a second launch.
class WelcomeSeenStore {
  final File? _markerFile;
  bool _seen;

  WelcomeSeenStore._(this._markerFile, this._seen);

  /// Opens the persistent store in [directory].
  factory WelcomeSeenStore.forDirectory(Directory directory) {
    final file = File(p.join(directory.path, '.welcome_seen'));
    var exists = false;
    try {
      exists = file.existsSync();
    } catch (_) {
      exists = false;
    }
    return WelcomeSeenStore._(file, exists);
  }

  /// In-memory store for tests.
  factory WelcomeSeenStore.inMemory({bool seen = false}) =>
      WelcomeSeenStore._(null, seen);

  bool get seen => _seen;

  void markSeen() {
    if (_seen) return;
    _seen = true;
    final file = _markerFile;
    if (file == null) return;
    try {
      file.parent.createSync(recursive: true);
      file.writeAsStringSync('1');
    } catch (_) {
      // Best-effort: the in-memory flag is already updated for this session.
    }
  }
}

/// Overridden in `main.dart` with a disk-backed [WelcomeSeenStore].
/// Defaults to an in-memory store (`seen: false`) so unit/widget tests work
/// without touching the filesystem.
final welcomeSeenStoreProvider = Provider<WelcomeSeenStore>(
  (ref) => WelcomeSeenStore.inMemory(),
);

class WelcomeSeenNotifier extends Notifier<bool> {
  @override
  bool build() => ref.watch(welcomeSeenStoreProvider).seen;

  void markSeen() {
    ref.read(welcomeSeenStoreProvider).markSeen();
    if (!state) {
      state = true;
    }
  }
}

final welcomeSeenProvider = NotifierProvider<WelcomeSeenNotifier, bool>(
  WelcomeSeenNotifier.new,
);
