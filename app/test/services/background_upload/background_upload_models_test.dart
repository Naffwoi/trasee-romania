import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/background_upload/background_upload_models.dart';

void main() {
  group('TrailPhotoUploadMetadata', () {
    test('round-trips through JSON cleanly', () {
      const meta = TrailPhotoUploadMetadata(
        localId: 'local-1700000000000-1',
        serverTrailId: 'abc123def456789',
        accountId: 'acct-1',
        photoPath: '/tmp/unsynced/acct-1/local-1700000000000-1/summit.jpg',
      );
      final encoded = meta.toJsonString();
      final decoded = TrailPhotoUploadMetadata.tryParse(encoded);
      expect(decoded, isNotNull);
      expect(decoded!.localId, meta.localId);
      expect(decoded.serverTrailId, meta.serverTrailId);
      expect(decoded.accountId, meta.accountId);
      expect(decoded.photoPath, meta.photoPath);
    });

    test('tryParse returns null on empty, malformed, or incomplete JSON', () {
      expect(TrailPhotoUploadMetadata.tryParse(''), isNull);
      expect(TrailPhotoUploadMetadata.tryParse('not json'), isNull);
      expect(TrailPhotoUploadMetadata.tryParse('[]'), isNull);
      expect(
        TrailPhotoUploadMetadata.tryParse(jsonEncode({'localId': 'only-one'})),
        isNull,
      );
    });
  });

  group('trailPhotoUploadTaskId', () {
    test('is deterministic and distinct per (localId, photoPath)', () {
      final a1 = trailPhotoUploadTaskId('local-1-1', '/a/photo1.jpg');
      final a2 = trailPhotoUploadTaskId('local-1-1', '/a/photo1.jpg');
      final b = trailPhotoUploadTaskId('local-1-1', '/a/photo2.jpg');
      final c = trailPhotoUploadTaskId('local-1-2', '/a/photo1.jpg');

      expect(a1, equals(a2));
      expect(a1, isNot(equals(b)));
      expect(a1, isNot(equals(c)));
      expect(a1, startsWith('trail_photo_'));
    });
  });

  group('buildTrailPhotoUploadTask', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('bg_upload_task_test_');
    });

    tearDown(() {
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'builds POST multipart UploadTask with photos+ field, session cookie (no device token), X-App-Version, and metadata',
      () async {
        final photoPath = p.join(tempDir.path, 'ridge_view.jpg');
        File(photoPath).writeAsBytesSync([0xFF, 0xD8, 0xFF, 0xD9]);

        final task = await buildTrailPhotoUploadTask(
          apiBaseUrl: 'https://trasee.skillfy.ro/api/v1',
          localId: 'local-1000-1',
          serverTrailId: 'srvtrail0000001',
          accountId: 'acct-1',
          photoPath: photoPath,
          authHeaders: {'Cookie': 'pb_auth=jwt.session.value'},
          appVersion: '0.2.1',
          pathSplitter: (path) async => (
            BaseDirectory.applicationDocuments,
            'unsynced/acct-1/local-1000-1',
            'ridge_view.jpg',
          ),
        );

        expect(task.url, 'https://trasee.skillfy.ro/api/v1/trail/srvtrail0000001/file');
        expect(task.httpRequestMethod, 'POST');
        expect(task.post, isNull, reason: 'null post => multipart/form-data');
        expect(task.fileField, 'photos+');
        expect(task.group, kTrailPhotoUploadGroup);
        expect(task.retries, 0);
        expect(task.updates, Updates.status);
        expect(task.baseDirectory, BaseDirectory.applicationDocuments);
        expect(task.directory, 'unsynced/acct-1/local-1000-1');
        expect(task.filename, 'ridge_view.jpg');
        expect(task.headers['Cookie'], 'pb_auth=jwt.session.value');
        expect(task.headers.containsKey('Authorization'), isFalse);
        expect(task.headers['X-App-Version'], '0.2.1');
        expect(task.taskId, trailPhotoUploadTaskId('local-1000-1', photoPath));

        final decodedMeta = TrailPhotoUploadMetadata.tryParse(task.metaData);
        expect(decodedMeta, isNotNull);
        expect(decodedMeta!.localId, 'local-1000-1');
        expect(decodedMeta.serverTrailId, 'srvtrail0000001');
        expect(decodedMeta.accountId, 'acct-1');
        expect(decodedMeta.photoPath, photoPath);
      },
    );

    test('omits X-App-Version when appVersion is null or empty', () async {
      final photoPath = p.join(tempDir.path, 'peak.jpg');
      File(photoPath).writeAsBytesSync([1, 2, 3]);

      final task = await buildTrailPhotoUploadTask(
        apiBaseUrl: 'https://trasee.skillfy.ro/api/v1/',
        localId: 'local-1000-2',
        serverTrailId: 'srvtrail0000002',
        accountId: 'acct-1',
        photoPath: photoPath,
        authHeaders: {'Cookie': 'pb_auth=jwt.session.value'},
        appVersion: null,
        pathSplitter: (path) async => (BaseDirectory.root, tempDir.path, 'peak.jpg'),
      );

      expect(task.url, 'https://trasee.skillfy.ro/api/v1/trail/srvtrail0000002/file');
      expect(task.headers.containsKey('X-App-Version'), isFalse);
      expect(task.headers['Cookie'], 'pb_auth=jwt.session.value');
    });
    test('refuses to persist a device token (wds_) in task headers', () async {
      final photoPath = p.join(tempDir.path, 'secret.jpg');
      File(photoPath).writeAsBytesSync([1]);
      await expectLater(
        buildTrailPhotoUploadTask(
          apiBaseUrl: 'https://trasee.skillfy.ro/api/v1',
          localId: 'local-1000-3',
          serverTrailId: 'srvtrail0000003',
          accountId: 'acct-1',
          photoPath: photoPath,
          authHeaders: {'Authorization': 'Bearer wds_secret_token_123'},
          pathSplitter: (path) async => (BaseDirectory.root, tempDir.path, 'secret.jpg'),
        ),
        throwsArgumentError,
      );
    });
  });

  group('backgroundUploadAuthHeaders', () {
    test('wraps the short-lived pb_auth value as a Cookie header', () {
      expect(backgroundUploadAuthHeaders('abc.def'), {'Cookie': 'pb_auth=abc.def'});
    });

    test('returns null for missing/empty values and never for device tokens', () {
      expect(backgroundUploadAuthHeaders(null), isNull);
      expect(backgroundUploadAuthHeaders('  '), isNull);
      expect(backgroundUploadAuthHeaders('wds_${'a' * 43}'), isNull);
    });
  });

  group('parseServerPhotosFromResponseBody', () {
    test('extracts non-empty string photo names from JSON response', () {
      final parsed = parseServerPhotosFromResponseBody(
        jsonEncode({
          'id': 'srvtrail0000001',
          'photos': ['ridge_abc123.jpg', '', 42, 'peak_def456.jpg'],
        }),
      );
      expect(parsed, ['ridge_abc123.jpg', 'peak_def456.jpg']);
    });

    test('returns null for null, empty, or malformed response bodies', () {
      expect(parseServerPhotosFromResponseBody(null), isNull);
      expect(parseServerPhotosFromResponseBody(''), isNull);
      expect(parseServerPhotosFromResponseBody('<html>502</html>'), isNull);
      expect(parseServerPhotosFromResponseBody(jsonEncode({'id': 'x'})), isNull);
    });
  });

  group('BackgroundUploadFailureException retry policy classification', () {
    UploadTask sampleTask() => UploadTask(
      taskId: 'trail_photo_test',
      url: 'https://trasee.skillfy.ro/api/v1/trail/srv123456789012/file',
      filename: 'photo.jpg',
      fileField: 'photos+',
      group: kTrailPhotoUploadGroup,
    );

    test('connection exception and canceled do NOT consume sync attempt', () {
      final connErr = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(
          sampleTask(),
          TaskStatus.failed,
          TaskConnectionException('Socket closed'),
        ),
      );
      expect(shouldConsumeSyncAttempt(connErr), isFalse);
      expect(isUnauthorizedDrainError(connErr), isFalse);
      expect(isConsentRequiredDrainError(connErr), isFalse);

      final cancelErr = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(sampleTask(), TaskStatus.canceled),
      );
      expect(shouldConsumeSyncAttempt(cancelErr), isFalse);
    });

    test('HTTP 401 is unauthorized and does NOT consume sync attempt', () {
      final err = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(
          sampleTask(),
          TaskStatus.failed,
          TaskHttpException('Unauthorized', 401),
          jsonEncode({'code': 'session_revoked', 'message': 'Revoked'}),
        ),
      );
      expect(isUnauthorizedDrainError(err), isTrue);
      expect(shouldConsumeSyncAttempt(err), isFalse);
      expect(err.errorCode, 'session_revoked');
    });

    test('HTTP 403 consent_required is consent error and does NOT consume attempt', () {
      final err = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(
          sampleTask(),
          TaskStatus.failed,
          TaskHttpException('Forbidden', 403),
          jsonEncode({
            'code': 'consent_required',
            'message': 'Required legal consents missing',
            'details': {
              'missing': ['terms'],
            },
          }),
        ),
      );
      expect(isConsentRequiredDrainError(err), isTrue);
      expect(shouldConsumeSyncAttempt(err), isFalse);
      expect(err.missingConsents, ['terms']);

      final plain403 = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(
          sampleTask(),
          TaskStatus.failed,
          TaskHttpException('Forbidden', 403),
          jsonEncode({'code': 'forbidden', 'message': 'Nope'}),
        ),
      );
      expect(isConsentRequiredDrainError(plain403), isFalse);
      expect(shouldConsumeSyncAttempt(plain403), isTrue);
    });

    test('HTTP 408, 429, 502, 503, 504 do NOT consume sync attempt', () {
      for (final status in [408, 429, 502, 503, 504]) {
        final err = BackgroundUploadFailureException.fromStatusUpdate(
          TaskStatusUpdate(
            sampleTask(),
            TaskStatus.failed,
            TaskHttpException('Transient $status', status),
          ),
        );
        expect(
          shouldConsumeSyncAttempt(err),
          isFalse,
          reason: 'HTTP $status must not consume an attempt',
        );
      }
    });

    test('HTTP 400, 404 (notFound), 413, 422, 500 and filesystem errors DO consume attempt', () {
      for (final status in [400, 413, 422, 500]) {
        final err = BackgroundUploadFailureException.fromStatusUpdate(
          TaskStatusUpdate(
            sampleTask(),
            TaskStatus.failed,
            TaskHttpException('Error $status', status),
          ),
        );
        expect(
          shouldConsumeSyncAttempt(err),
          isTrue,
          reason: 'HTTP $status must consume an attempt',
        );
      }

      final notFound = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(sampleTask(), TaskStatus.notFound),
      );
      expect(notFound.httpStatusCode, 404);
      expect(shouldConsumeSyncAttempt(notFound), isTrue);

      final fsErr = BackgroundUploadFailureException.fromStatusUpdate(
        TaskStatusUpdate(
          sampleTask(),
          TaskStatus.failed,
          TaskFileSystemException('File missing'),
        ),
      );
      expect(shouldConsumeSyncAttempt(fsErr), isTrue);
    });
  });
}
