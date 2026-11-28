import 'dart:io';

import 'package:background_downloader/background_downloader.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/services/background_upload/background_upload_models.dart';

/// Injectable boundary over `background_downloader`'s [FileDownloader], scoped
/// to [kTrailPhotoUploadGroup], so unit/integration tests can supply a fake OS
/// transfer engine without platform channels or real HTTP sockets.
abstract interface class BackgroundUploadGateway {
  /// Registers the status callback for [kTrailPhotoUploadGroup]. Must be called
  /// BEFORE [start] so updates persisted while the app was suspended/killed are
  /// not missed.
  void registerStatusCallback(TaskStatusCallback callback);

  /// Unregisters the status callback for [kTrailPhotoUploadGroup].
  void unregisterStatusCallback();

  /// Activates persistent task tracking, resumes updates that finished while
  /// the app was suspended/terminated, and cleans up stale plugin DB records.
  Future<void> start();

  /// Enqueues [task] with the OS background transfer engine (`URLSession` on
  /// iOS, `WorkManager` on Android).
  Future<bool> enqueue(UploadTask task);

  /// Returns tasks currently active (not in a final state) in
  /// [kTrailPhotoUploadGroup].
  Future<List<Task>> activeTasks();

  /// Returns all tracked records persisted in the plugin database for
  /// [kTrailPhotoUploadGroup].
  Future<List<TaskRecord>> allRecords();

  /// Removes a reconciled task record from the plugin database.
  Future<void> deleteRecordWithId(String taskId);

  /// Cancels the specified active tasks in [kTrailPhotoUploadGroup].
  Future<bool> cancelTasksWithIds(List<String> taskIds);
}

/// Real [BackgroundUploadGateway] backed by `background_downloader`'s
/// [FileDownloader] singleton, isolated to [kTrailPhotoUploadGroup].
class FileDownloaderUploadGateway implements BackgroundUploadGateway {
  FileDownloaderUploadGateway({FileDownloader? downloader})
    : _downloader = downloader ?? FileDownloader();

  final FileDownloader _downloader;

  @override
  void registerStatusCallback(TaskStatusCallback callback) {
    _downloader.registerCallbacks(
      group: kTrailPhotoUploadGroup,
      taskStatusCallback: callback,
    );
  }

  @override
  void unregisterStatusCallback() {
    _downloader.unregisterCallbacks(group: kTrailPhotoUploadGroup);
  }

  @override
  Future<void> start() {
    return _downloader.start(
      doTrackTasks: true,
      doRescheduleKilledTasks: true,
      autoCleanDatabase: true,
    );
  }

  @override
  Future<bool> enqueue(UploadTask task) => _downloader.enqueue(task);

  @override
  Future<List<Task>> activeTasks() =>
      _downloader.allTasks(group: kTrailPhotoUploadGroup);

  @override
  Future<List<TaskRecord>> allRecords() =>
      _downloader.database.allRecords(group: kTrailPhotoUploadGroup);

  @override
  Future<void> deleteRecordWithId(String taskId) =>
      _downloader.database.deleteRecordWithId(taskId);

  @override
  Future<bool> cancelTasksWithIds(List<String> taskIds) {
    if (taskIds.isEmpty) return Future<bool>.value(true);
    return _downloader.cancelTasksWithIds(taskIds);
  }
}

/// Provides the OS background upload gateway on iOS and Android runtimes.
///
/// Returns `null` on desktop/test hosts (unless explicitly overridden in tests),
/// in which case `TrailSync` falls back to its existing C2-A1 Dio one-by-one
/// photo upload path.
final backgroundUploadGatewayProvider = Provider<BackgroundUploadGateway?>((
  ref,
) {
  if (Platform.environment.containsKey('FLUTTER_TEST')) return null;
  if (Platform.isIOS || Platform.isAndroid) {
    return FileDownloaderUploadGateway();
  }
  return null;
});
