import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level gates (the screen cannot be mounted in `flutter test`, see
/// `trail_create_screen_local_save_gate_test.dart`) for the edit-save safety
/// rules of `_saveViaNetwork`.
void main() {
  final source = File('lib/routes/trail_create_screen.dart').readAsStringSync();
  final start = source.indexOf('Future<void> _saveViaNetwork(');
  final end = source.indexOf('Future<void> _resolveOnlineEditConflict(');
  final slice = source.substring(start, end);

  test('offline queueing refuses edits that move waypoints or the track', () {
    final queueStart = slice.indexOf('Future<void> queueOfflineEdit()');
    final guard = slice.indexOf(
      'trailEditRequiresNetwork(_originalTrail, updatedTrail)',
      queueStart,
    );
    final enqueue = slice.indexOf('.enqueueTrailEdit(', queueStart);
    expect(guard, greaterThan(queueStart));
    expect(
      guard,
      lessThan(enqueue),
      reason: 'The needs-network guard must run before enqueueTrailEdit.',
    );
    final guardBody = slice.substring(guard, enqueue);
    expect(guardBody, contains('offline_edit_needs_network'));
    expect(guardBody, contains('return;'));
    expect(guardBody, isNot(contains('setState')));
  });

  test('an online 409 conflict opens the conflict sheet, not a generic error', () {
    final catchIdx = slice.indexOf('trailEditConflictFromError(e)');
    expect(catchIdx, isNot(-1));
    final offlineIdx = slice.indexOf('isOfflineEditConnectionError(e)');
    expect(catchIdx, lessThan(offlineIdx));
    expect(slice, contains('_resolveOnlineEditConflict('));
    final resolver = source.substring(end);
    expect(resolver, contains('showEditConflictSheet('));
    expect(resolver, contains('_originalTrail.copyWith(updated: serverUpdated)'));
    expect(resolver, contains('fetchServerTrail('));
  });
}
