import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Source-level guard for the write-draft-before-clear ordering in
/// `_saveRecordedTrack`.
///
/// `navigation_screen.dart` needs a live ObjectBox store, tracelet, a router
/// and a map controller, so it cannot be mounted in `flutter test`. The
/// ordering itself is behaviour-tested in
/// `test/store/local_trail_store_test.dart` via `persistDraftThenClearSession`
/// with fakes; this gate only pins that the screen actually goes through it.
void main() {
  String codeOnly(String path) {
    expect(
      Directory('lib').existsSync(),
      isTrue,
      reason:
          'This test must be run with `flutter test`\'s working directory '
          'set to "app/" (e.g. "cd app && flutter test").',
    );
    return File(path)
        .readAsStringSync()
        .split('\n')
        .where((line) => !RegExp(r'^\s*//').hasMatch(line))
        .join('\n');
  }

  String saveBody() {
    final source = codeOnly(
      'lib/services/navigation/nav_session_lifecycle_coordinator.dart',
    );
    final start = source.indexOf('Future<void> saveRecordedTrack(');
    expect(
      start,
      greaterThanOrEqualTo(0),
      reason: 'saveRecordedTrack was renamed; re-point this gate.',
    );
    final end = source.indexOf('\n  }\n', start);
    expect(end, greaterThan(start), reason: 'no closing brace found');
    return source.substring(start, end);
  }

  group('_saveRecordedTrack durability ordering', () {
    test('goes through persistDraftThenClearSession, writeDraft first', () {
      final body = saveBody();

      expect(body.contains('persistDraftThenClearSession('), isTrue);
      expect(
        body.indexOf('writeDraft:') < body.indexOf('clearSession:'),
        isTrue,
        reason: 'The draft must be written before the session is released.',
      );
    });

    test('session clear runs once, only inside clearSession, stopping the '
        'persist timer first via _sessionPersistence.clearAndStop()', () {
      final body = saveBody();
      final clearSessionIdx = body.indexOf('clearSession:');

      expect(
        '_sessionPersistence.clearAndStop()'.allMatches(body).length,
        1,
        reason:
            'A second clear outside the closure re-opens the data-loss '
            'window the draft write is meant to close.',
      );
      expect(
        'active_nav.clear('.allMatches(body).length,
        0,
        reason: 'Clearing must go through _sessionPersistence.clearAndStop().',
      );
      expect(
        body.indexOf('_sessionPersistence.clearAndStop()') > clearSessionIdx,
        isTrue,
        reason:
            'Stopping the persist timer and clearing the session before the '
            'draft write succeeds would lose the session on a failed write.',
      );
    });

    test('the draft is written fresh-owner, as a draft, before the clear', () {
      final body = saveBody();
      final write = body.indexOf('writeDraft:');
      final clear = body.indexOf('clearSession:');
      final between = body.substring(write, clear);

      expect(
        between.contains('currentAccountId(_store)'),
        isTrue,
        reason: 'The owner id must be read fresh at the point of the write.',
      );
      expect(between.contains('asDraft: true'), isTrue);
    });

    test('the form opens on the draft row, not on the in-memory trail', () {
      final body = saveBody();

      expect(body.contains('syncState: TrailSyncState.draft'), isTrue);
      expect(body.contains('localId: localId'), isTrue);
      expect(body.contains('pendingImportedTrail = draftTrail'), isTrue);
      expect(
        body.contains('extra: TourDoneArgs('),
        isTrue,
        reason: 'Final screen receives the persisted draft localId and stats.',
      );
      expect(body.contains('completed: true'), isTrue);
      expect(body.contains('extra: trail)'), isFalse);
      expect(
        body.indexOf('persistDraftThenClearSession(') <
            body.indexOf("push('/tour/done'"),
        isTrue,
      );
      expect(body.contains("'/tour/done'"), isTrue);
    });

    test('the create form still seeds its localId from the passed trail', () {
      final form = codeOnly('lib/routes/trail_create_screen.dart');

      expect(
        form.contains('_localId = widget.trail.localId;'),
        isTrue,
        reason:
            'This link makes the form save take updateLocal on the draft '
            'row instead of creating a second row.',
      );
    });
  });

  group('live report and vote outbox queueing', () {
    String methodBody(String signature) {
      final source = codeOnly(
        'lib/services/navigation/nav_map_interaction_coordinator.dart',
      );
      final start = source.indexOf(signature);
      expect(
        start,
        greaterThanOrEqualTo(0),
        reason: '$signature not found in nav_map_interaction_coordinator.dart',
      );
      final end = source.indexOf('\n  }\n', start);
      expect(end, greaterThan(start), reason: 'no closing brace found');
      return source.substring(start, end);
    }

    test('openWazeReportSheet enqueues on liveOutboxProvider and shows live_report_queued', () {
      final body = methodBody('Future<void> openWazeReportSheet(');
      expect(body.contains('liveOutboxProvider'), isTrue);
      expect(body.contains('enqueueReport('), isTrue);
      expect(body.contains('live_report_queued'), isTrue);
      expect(
        body.contains('createReport failed'),
        isFalse,
        reason:
            'Report failures must enqueue in the live outbox rather than '
            'silently logging debugPrint.',
      );
    });

    test('handleVoteReport enqueues on liveOutboxProvider and shows live_report_queued', () {
      final body = methodBody('Future<void> handleVoteReport(');
      expect(body.contains('liveOutboxProvider'), isTrue);
      expect(body.contains('enqueueVote('), isTrue);
      expect(body.contains('live_report_queued'), isTrue);
      expect(
        body.contains('voteReport failed'),
        isFalse,
        reason:
            'Vote failures must enqueue in the live outbox rather than '
            'silently logging debugPrint.',
      );
    });
  });
}
