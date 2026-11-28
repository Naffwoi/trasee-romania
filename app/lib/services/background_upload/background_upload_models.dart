import 'dart:convert';
import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/util/local/id.dart';

/// Dedicated `background_downloader` task group for trail photo uploads so
/// callbacks and DB queries never collide with any other background transfer.
const String kTrailPhotoUploadGroup = 'hiiko_trail_photos';

/// Async splitter turning an absolute file path into `(BaseDirectory, directory, filename)`.
typedef BackgroundUploadPathSplitter =
    Future<(BaseDirectory, String, String)> Function(String filePath);

/// Metadata persisted on each background [UploadTask.metaData] so completion
/// and failure handlers can still update ObjectBox after an OS kill + relaunch.
@immutable
class TrailPhotoUploadMetadata {
  const TrailPhotoUploadMetadata({
    required this.localId,
    required this.serverTrailId,
    required this.accountId,
    required this.photoPath,
  });

  final String localId;
  final String serverTrailId;
  final String accountId;
  final String photoPath;

  String toJsonString() => jsonEncode({
    'v': 1,
    'localId': localId,
    'serverTrailId': serverTrailId,
    'accountId': accountId,
    'photoPath': photoPath,
  });

  static TrailPhotoUploadMetadata? tryParse(String raw) {
    if (raw.isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final localId = decoded['localId'];
      final serverTrailId = decoded['serverTrailId'];
      final accountId = decoded['accountId'];
      final photoPath = decoded['photoPath'];
      if (localId is! String ||
          localId.isEmpty ||
          serverTrailId is! String ||
          serverTrailId.isEmpty ||
          accountId is! String ||
          accountId.isEmpty ||
          photoPath is! String ||
          photoPath.isEmpty) {
        return null;
      }
      return TrailPhotoUploadMetadata(
        localId: localId,
        serverTrailId: serverTrailId,
        accountId: accountId,
        photoPath: photoPath,
      );
    } catch (_) {
      return null;
    }
  }
}

/// Deterministic, filesystem-safe task id for a single trail photo upload so
/// repeated drain passes or app relaunches never enqueue duplicate OS tasks.
String trailPhotoUploadTaskId(String localId, String photoPath) {
  final digest = sha256.convert(utf8.encode('$localId\n$photoPath'));
  return 'trail_photo_${digest.toString().substring(0, 24)}';
}

/// Default file path splitter using [Task.split] (to keep iOS/Android sandbox
/// paths resilient across container UUID changes on relaunch), falling back to
/// [BaseDirectory.root] when platform channels are unavailable.
Future<(BaseDirectory, String, String)> defaultSplitUploadFilePath(
  String filePath,
) async {
  try {
    return await Task.split(filePath: filePath);
  } on MissingPluginException {
    return _rootSplit(filePath);
  } on FlutterError {
    return _rootSplit(filePath);
  } on UnsupportedError {
    return _rootSplit(filePath);
  }
}

(BaseDirectory, String, String) _rootSplit(String filePath) {
  final absolute = File(filePath).absolute.path;
  return (BaseDirectory.root, p.dirname(absolute), p.basename(absolute));
}

/// Builds the auth headers for a background transfer from the current
/// short-lived PocketBase session (`pb_auth` cookie value as stored by the app's
/// cookie jar).
///
/// The long-lived device token (`wds_...`) must NEVER be handed to the OS
/// transfer engine: the plugin persists request headers in its own database,
/// WorkManager and `URLSession` request data. Returns `null` (caller falls back
/// to the foreground Dio upload) when there is no session cookie or when the
/// value looks like a device token.
Map<String, String>? backgroundUploadAuthHeaders(String? pbAuthCookieValue) {
  final value = pbAuthCookieValue?.trim();
  if (value == null || value.isEmpty) return null;
  if (value.contains(kDeviceTokenPrefix)) return null;
  return <String, String>{'Cookie': 'pb_auth=$value'};
}

/// Prefix of long-lived device session tokens (D7).
const String kDeviceTokenPrefix = 'wds_';

/// Builds a multipart/form-data [UploadTask] targeting
/// `POST /api/v1/trail/{serverTrailId}/file` with field `photos+`, the given
/// short-lived [authHeaders] (see [backgroundUploadAuthHeaders]), and optional
/// `X-App-Version`.
Future<UploadTask> buildTrailPhotoUploadTask({
  required String apiBaseUrl,
  required String localId,
  required String serverTrailId,
  required String accountId,
  required String photoPath,
  required Map<String, String> authHeaders,
  String? appVersion,
  BackgroundUploadPathSplitter pathSplitter = defaultSplitUploadFilePath,
}) async {
  final safeTrailId = recordIdDirSegment(serverTrailId);
  final trimmedBase = apiBaseUrl.endsWith('/')
      ? apiBaseUrl.substring(0, apiBaseUrl.length - 1)
      : apiBaseUrl;
  final url = '$trimmedBase/trail/$safeTrailId/file';

  final (baseDirectory, directory, filename) = await pathSplitter(photoPath);

  for (final entry in authHeaders.entries) {
    if (entry.value.contains(kDeviceTokenPrefix)) {
      throw ArgumentError.value(
        entry.key,
        'authHeaders',
        'device tokens must not be persisted in background transfer requests',
      );
    }
  }
  final headers = <String, String>{...authHeaders};
  final cleanVersion = appVersion?.trim();
  if (cleanVersion != null && cleanVersion.isNotEmpty) {
    headers['X-App-Version'] = cleanVersion;
  }

  final metadata = TrailPhotoUploadMetadata(
    localId: localId,
    serverTrailId: safeTrailId,
    accountId: accountId,
    photoPath: photoPath,
  );

  return UploadTask(
    taskId: trailPhotoUploadTaskId(localId, photoPath),
    url: url,
    baseDirectory: baseDirectory,
    directory: directory,
    filename: filename,
    httpRequestMethod: 'POST',
    fileField: 'photos+',
    headers: headers,
    group: kTrailPhotoUploadGroup,
    updates: Updates.status,
    retries: 0,
    metaData: metadata.toJsonString(),
  );
}

/// Extracts non-empty server photo filenames from a PocketBase JSON response
/// body returned by `POST /api/v1/trail/{id}/file`.
List<String>? parseServerPhotosFromResponseBody(String? responseBody) {
  if (responseBody == null || responseBody.isEmpty) return null;
  try {
    final decoded = jsonDecode(responseBody);
    if (decoded is! Map) return null;
    final rawPhotos = decoded['photos'];
    if (rawPhotos is! List) return null;
    return rawPhotos
        .whereType<String>()
        .where((name) => name.isNotEmpty)
        .toList();
  } catch (_) {
    return null;
  }
}

/// Typed failure wrapper converting a failed/canceled/notFound
/// [TaskStatusUpdate] into an exception classified by the exact same retry
/// policy helpers (`shouldConsumeSyncAttempt`, `isUnauthorizedDrainError`,
/// `isConsentRequiredDrainError`) as `DioException`.
class BackgroundUploadFailureException implements Exception {
  const BackgroundUploadFailureException({
    required this.taskId,
    required this.status,
    this.httpStatusCode,
    this.errorCode,
    this.missingConsents = const [],
    this.isConnectionError = false,
    this.isCanceled = false,
    this.message,
    this.cause,
  });

  final String taskId;
  final TaskStatus status;
  final int? httpStatusCode;
  final String? errorCode;
  final List<String> missingConsents;
  final bool isConnectionError;
  final bool isCanceled;
  final String? message;
  final TaskException? cause;

  factory BackgroundUploadFailureException.fromStatusUpdate(
    TaskStatusUpdate update,
  ) {
    final exception = update.exception;
    int? httpStatusCode = update.responseStatusCode;
    var isConnectionError = false;
    final isCanceled = update.status == TaskStatus.canceled;

    if (update.status == TaskStatus.notFound) {
      httpStatusCode ??= 404;
    } else if (exception is TaskHttpException && exception.httpResponseCode > 0) {
      httpStatusCode = exception.httpResponseCode;
    } else if (exception is TaskConnectionException) {
      isConnectionError = true;
    }

    ApiErrorEnvelope? envelope;
    final body = update.responseBody;
    if (body != null && body.isNotEmpty) {
      try {
        envelope = ApiErrorEnvelope.fromJson(
          jsonDecode(body),
          status: httpStatusCode,
        );
      } catch (_) {
        envelope = null;
      }
    }

    return BackgroundUploadFailureException(
      taskId: update.task.taskId,
      status: update.status,
      httpStatusCode: httpStatusCode,
      errorCode: envelope?.code,
      missingConsents: envelope?.missingConsents ?? const [],
      isConnectionError: isConnectionError,
      isCanceled: isCanceled,
      message: envelope?.message ?? exception?.description,
      cause: exception,
    );
  }

  @override
  String toString() =>
      'BackgroundUploadFailureException('
      'taskId: $taskId, status: $status, httpStatusCode: $httpStatusCode, '
      'errorCode: $errorCode, isConnectionError: $isConnectionError, '
      'isCanceled: $isCanceled, message: $message)';
}
