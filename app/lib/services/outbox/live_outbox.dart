import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/summit_log_provider.dart';
import 'package:hiiko/provider/trail/tag_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';
import 'package:hiiko/store/current_account.dart';
import 'package:hiiko/store/local_photo_store.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/object_diff.dart';

/// Wall clock for [LiveOutboxNotifier] and [LiveOutboxStore] (test seam).
final liveOutboxClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Persistent atomic JSON store for the generic live/offline outbox.
final liveOutboxStoreProvider = Provider<LiveOutboxStore>((ref) {
  final clock = ref.watch(liveOutboxClockProvider);
  return LiveOutboxStore(now: clock);
});

/// Periodic flush cadence while queued items exist (D11: 5 minutes).
final liveOutboxPeriodicIntervalProvider = Provider<Duration>(
  (ref) => const Duration(minutes: 5),
);

/// Callback used to invalidate a trail after an offline edit lands or after
/// choosing the server version on a 409 conflict (test seam).
final liveOutboxTrailInvalidatorProvider = Provider<void Function(String)>(
  (ref) =>
      (String trailId) => ref.invalidate(trailProvider(trailId)),
);

/// Callback used to invalidate comments for a trail after a review or summit
/// log flushes (test seam).
final liveOutboxCommentInvalidatorProvider = Provider<void Function(String)>(
  (ref) =>
      (String trailId) => ref.invalidate(commentProvider(trailId)),
);

/// Callback used to invalidate summit logs for a trail after a summit log
/// flushes (test seam).
final liveOutboxSummitLogInvalidatorProvider = Provider<void Function(String)>(
  (ref) =>
      (String trailId) => ref.invalidate(summitLogListProvider(trailId)),
);

/// Retires a local capture row once its summit log has been accepted by the
/// server (test seam).
final liveOutboxRetireLocalTrailProvider =
    Provider<Future<void> Function(String)>((ref) {
      return (String localId) async {
        try {
          final store = ref.read(objectBoxProvider);
          final accountId = currentAccountId(store);
          if (accountId == null) return;
          final outcome = deleteLocalTrailRow(
            store,
            localId,
            accountId: accountId,
          );
          if (outcome != LocalRowDeleteOutcome.noMatch) {
            try {
              await deleteUnsyncedPhotoDir(
                accountId,
                localId,
                alsoDeleteBucket: kGuestPhotoBucket,
              );
            } catch (_) {}
            if (ref.mounted) {
              ref.invalidate(localTrailProvider(localId));
              ref.invalidate(trailLibraryProvider);
            }
          }
        } catch (_) {
          // Best-effort when Store is not initialized in headless tests.
        }
      };
    });

/// Resolves the signed-in user's id at call time (`null` for a guest or when
/// the local store is unavailable). A function, not a cached value, for the
/// same reason `currentAccountId` is: a stale id would let one account's
/// queued edits go out under the next account (test seam).
final liveOutboxCurrentUserIdProvider = Provider<String? Function()>(
  (ref) => () {
    try {
      return currentAccountId(ref.read(objectBoxProvider));
    } catch (_) {
      return null;
    }
  },
);

/// Keep-alive Riverpod notifier owning the generic live outbox queue
/// (`report`, `vote`, `trail_edit`).
final liveOutboxProvider =
    NotifierProvider<LiveOutboxNotifier, LiveOutboxState>(
      LiveOutboxNotifier.new,
    );

/// Snapshot state of [LiveOutboxNotifier].
class LiveOutboxState {
  const LiveOutboxState({
    this.items = const <LiveOutboxItem>[],
    this.flushing = false,
    this.loaded = false,
  });

  final List<LiveOutboxItem> items;
  final bool flushing;
  final bool loaded;

  List<LiveOutboxItem> get pendingItems => items
      .where((i) => i.state == LiveOutboxItemState.pending)
      .toList(growable: false);

  List<LiveOutboxItem> get conflictItems => items
      .where((i) => i.state == LiveOutboxItemState.conflict)
      .toList(growable: false);

  LiveOutboxItem? get firstConflict {
    for (final item in items) {
      if (item.state == LiveOutboxItemState.conflict) return item;
    }
    return null;
  }

  bool get hasPending =>
      items.any((i) => i.state == LiveOutboxItemState.pending);

  bool get hasConflicts =>
      items.any((i) => i.state == LiveOutboxItemState.conflict);

  LiveOutboxState copyWith({
    List<LiveOutboxItem>? items,
    bool? flushing,
    bool? loaded,
  }) {
    return LiveOutboxState(
      items: items ?? this.items,
      flushing: flushing ?? this.flushing,
      loaded: loaded ?? this.loaded,
    );
  }
}

/// Returns `true` when [error] indicates a network/connection failure that
/// should be queued for offline replay rather than treated as a permanent error.
bool isOfflineEditConnectionError(Object error) {
  if (error is SocketException || error is TimeoutException) return true;
  if (error is DioException) {
    if (isConnectionFailure(error)) return true;
    if (error.type == DioExceptionType.sendTimeout ||
        error.type == DioExceptionType.receiveTimeout) {
      return true;
    }
  }
  return false;
}

/// Whether saving [newTrail] over [oldTrail] changes anything that cannot be
/// replayed from the outbox: waypoint adds/edits/deletes or the GPX track.
/// Per D5 those need the network; only metadata and trail photos are queued.
bool trailEditRequiresNetwork(Trail oldTrail, Trail newTrail) {
  final diff = compareObjectArrays<Waypoint>(
    oldTrail.expand?.waypointsViaTrail ?? const <Waypoint>[],
    newTrail.expand?.waypointsViaTrail ?? const <Waypoint>[],
    idOf: (w) => w.listKey,
  );
  if (diff.added.isNotEmpty ||
      diff.updated.isNotEmpty ||
      diff.deleted.isNotEmpty) {
    return true;
  }
  return oldTrail.expand?.gpxData != newTrail.expand?.gpxData;
}

bool _photoOnServer(String localPath, Iterable<String> serverPhotos) {
  final stem = p.basenameWithoutExtension(localPath);
  final ext = p.extension(localPath).toLowerCase();
  if (stem.isEmpty) return false;
  for (final server in serverPhotos) {
    if (p.extension(server).toLowerCase() == ext &&
        p.basenameWithoutExtension(server).startsWith(stem)) {
      return true;
    }
  }
  return false;
}

DateTime? _parseServerDate(String raw) {
  final text = raw.trim();
  if (text.isEmpty) return null;
  final hasZone = RegExp(r'(Z|[+-]\d{2}:?\d{2})$').hasMatch(text);
  return DateTime.tryParse(hasZone ? text : '${text}Z');
}

/// Whether the record the server holds already reflects a queued edit, e.g.
/// the online save succeeded but its response was lost and the edit was queued
/// anyway. Conservative: any field it cannot confirm counts as a mismatch.
bool serverRecordMatchesTrailEdit(
  Map<String, dynamic> server, {
  required Map<String, dynamic> fields,
  List<String> removedPhotos = const <String>[],
  List<String> newPhotoPaths = const <String>[],
}) {
  const numeric = {
    'distance',
    'elevation_gain',
    'elevation_loss',
    'duration',
    'moving_duration',
    'lat',
    'lon',
  };
  final rawNew = fields['newTagNames'];
  if (rawNew is List && rawNew.isNotEmpty) return false;

  for (final entry in fields.entries) {
    final key = entry.key;
    if (key == 'author' || key == 'id' || key == 'newTagNames') continue;
    final ours = entry.value;
    final theirs = server[key];
    if (key == 'tags') {
      if (theirs is! List) return false;
      final a = (ours is List ? ours : const [])
          .map((e) => e.toString())
          .toSet();
      final b = theirs.map((e) => e.toString()).toSet();
      if (a.length != b.length || !a.containsAll(b)) return false;
      continue;
    }
    final a = ours?.toString() ?? '';
    final b = theirs?.toString() ?? '';
    if (numeric.contains(key)) {
      final x = double.tryParse(a);
      final y = double.tryParse(b);
      if (x == null || y == null) {
        if (a.isEmpty && b.isEmpty) continue;
        return false;
      }
      if ((x - y).abs() > 1e-6) return false;
    } else if (key == 'date') {
      final x = _parseServerDate(a);
      final y = _parseServerDate(b);
      if (x == null || y == null || !x.isAtSameMomentAs(y)) return false;
    } else if (a != b) {
      return false;
    }
  }

  final serverPhotos = <String>[
    if (server['photos'] is List)
      for (final photo in server['photos'] as List) photo.toString(),
  ];
  final serverBase = serverPhotos.map(_photoBasename).toSet();
  for (final removed in removedPhotos) {
    if (serverBase.contains(_photoBasename(removed))) return false;
  }
  for (final path in newPhotoPaths) {
    if (!_photoOnServer(path, serverPhotos)) return false;
  }
  return true;
}

/// Serializes [trail]'s editable metadata fields into the JSON-safe map stored
/// inside a `trail_edit` outbox item.
Map<String, dynamic> trailEditFieldsFromTrail(
  Trail trail, {
  required String authorId,
}) {
  final existingTagIds = <String>[];
  final newTagNames = <String>[];
  final expandedTags = trail.expand?.tags;
  if (expandedTags != null) {
    for (final tag in expandedTags) {
      final id = tag.id;
      if (id != null && id.isNotEmpty) {
        existingTagIds.add(id);
      } else if (tag.name.trim().isNotEmpty) {
        newTagNames.add(tag.name.trim());
      }
    }
  } else {
    existingTagIds.addAll(trail.tags);
  }

  return <String, dynamic>{
    'name': trail.name,
    if (trail.location != null) 'location': trail.location,
    if (trail.date != null) 'date': trail.date!.toIso8601String(),
    'description': trail.description,
    'public': trail.public.toString(),
    'completed': trail.completed.toString(),
    'difficulty': trail.difficulty?.name ?? '',
    'distance': trail.distance.toString(),
    'elevation_gain': trail.elevationGain.toString(),
    'elevation_loss': trail.elevationLoss.toString(),
    'duration': trail.duration.toString(),
    if (trail.movingDuration != null)
      'moving_duration': trail.movingDuration!.toString(),
    if (trail.lat != null) 'lat': trail.lat.toString(),
    if (trail.lon != null) 'lon': trail.lon.toString(),
    if (trail.category != null) 'category': trail.category,
    if (trail.subcategory != null) 'subcategory': trail.subcategory,
    'author': authorId,
    'tags': existingTagIds,
    if (newTagNames.isNotEmpty) 'newTagNames': newTagNames,
  };
}

TrailReportVoteType _voteTypeFromApi(String? raw) => switch (raw?.trim()) {
  'confirm' => TrailReportVoteType.confirm,
  'dismiss' => TrailReportVoteType.dismiss,
  'seasonal_ok' => TrailReportVoteType.seasonalOk,
  'seasonal_dry' => TrailReportVoteType.seasonalDry,
  'spam' => TrailReportVoteType.spam,
  _ => TrailReportVoteType.confirm,
};

/// Sequential outbox processor for community reports, report votes, and
/// offline trail edits.
class LiveOutboxNotifier extends Notifier<LiveOutboxState> {
  static const Duration minBackoff = Duration(seconds: 30);
  static const Duration maxBackoff = Duration(minutes: 15);

  /// Exponential backoff starting at 30s and capped at 15 minutes.
  static Duration backoffForAttempt(int failureNumber) {
    final shift = (failureNumber - 1).clamp(0, 10);
    final secs = minBackoff.inSeconds * (1 << shift);
    return Duration(seconds: math.min(secs, maxBackoff.inSeconds));
  }

  Timer? _periodicTimer;
  Future<void>? _readyFuture;
  Future<void>? _flushFuture;
  bool _flushAgain = false;
  bool _flushAgainIgnoreBackoff = false;

  LiveOutboxStore get _store => ref.read(liveOutboxStoreProvider);
  DateTime _now() => ref.read(liveOutboxClockProvider)().toUtc();
  String? _currentUserId() => ref.read(liveOutboxCurrentUserIdProvider)();

  /// Completes once initial disk state has been loaded into [state].
  Future<void> get ready => _readyFuture ?? Future<void>.value();

  @override
  LiveOutboxState build() {
    ref.onDispose(() {
      _periodicTimer?.cancel();
      _periodicTimer = null;
    });

    ref.listen<bool>(onlineStatusProvider, (bool? prev, bool next) {
      if (prev == false && next == true) {
        unawaited(flush(ignoreBackoff: true));
      }
    });

    _readyFuture = _initialize();
    return const LiveOutboxState();
  }

  Future<void> _initialize() async {
    final items = await _store.loadItems();
    if (!ref.mounted) return;
    state = state.copyWith(items: items, loaded: true);
    _syncPeriodicTimer();
    if (items.any((i) => i.state == LiveOutboxItemState.pending) &&
        ref.read(onlineStatusProvider)) {
      unawaited(flush());
    }
  }

  /// App resumed to foreground: attempt to flush any due queued items.
  Future<void> onAppResumed() => flush();

  Future<LiveOutboxItem> enqueueReport({
    String? trailId,
    required TrailReportCategory category,
    String? note,
    required double lat,
    required double lon,
    double? ele,
    double? alongTrackM,
    Uint8List? photoJpegBytes,
    bool photoVerified = false,
  }) async {
    await ready;
    final files = <String>[];
    String? fallbackBase64;
    if (photoJpegBytes != null && photoJpegBytes.isNotEmpty) {
      final copied = await _store.writeBytesToOutbox(
        photoJpegBytes,
        extension: '.jpg',
      );
      if (copied != null) {
        files.add(copied);
      } else {
        fallbackBase64 = base64Encode(photoJpegBytes);
      }
    }

    final now = _now();
    final trimmedNote = note?.trim();
    final item = LiveOutboxItem(
      id: generateLiveOutboxItemId(),
      kind: LiveOutboxKind.report,
      payload: <String, dynamic>{
        if (trailId != null && trailId.isNotEmpty) 'trailId': trailId,
        'category': category.apiValue,
        if (trimmedNote != null && trimmedNote.isNotEmpty) 'note': trimmedNote,
        'lat': lat,
        'lon': lon,
        if (ele != null && ele.isFinite) 'ele': ele,
        if (alongTrackM != null && alongTrackM.isFinite)
          'alongTrackM': alongTrackM,
        'photoVerified': photoVerified,
        if (fallbackBase64 != null) 'photoBase64': fallbackBase64,
      },
      files: List<String>.unmodifiable(files),
      createdAt: now,
      attempts: 0,
      nextAttemptAt: now,
      ownerUserId: _currentUserId(),
    );

    await _store.add(item);
    await _refreshStateFromStore();
    return item;
  }

  Future<LiveOutboxItem> enqueueVote({
    required String reportId,
    required TrailReportVoteType vote,
  }) async {
    await ready;
    final now = _now();
    final item = LiveOutboxItem(
      id: generateLiveOutboxItemId(),
      kind: LiveOutboxKind.vote,
      payload: <String, dynamic>{'reportId': reportId, 'vote': vote.apiValue},
      files: const <String>[],
      createdAt: now,
      attempts: 0,
      nextAttemptAt: now,
      ownerUserId: _currentUserId(),
    );
    await _store.add(item);
    await _refreshStateFromStore();
    return item;
  }

  /// Queues an offline trail edit. At most one item exists per trail: a later
  /// edit is merged into the queued one (latest fields, union of new and
  /// removed photos) and keeps the FIRST edit's [baseUpdated], so replaying
  /// never races against the user's own earlier edit.
  Future<LiveOutboxItem> enqueueTrailEdit({
    required String trailId,
    required String baseUpdated,
    required Map<String, dynamic> fields,
    List<File> newPhotos = const <File>[],
    List<String> removedPhotos = const <String>[],
  }) async {
    await ready;
    // Never merge into an item a running flush is sending right now.
    final running = _flushFuture;
    if (running != null) await running;

    final copiedFiles = <String>[];
    for (final photo in newPhotos) {
      final copied = await _store.copyFileToOutbox(photo);
      if (copied != null) {
        copiedFiles.add(copied);
      }
    }

    final owner = _currentUserId();
    final existing = (await _store.loadItems())
        .where(
          (e) =>
              e.kind == LiveOutboxKind.trailEdit &&
              e.payload['trailId']?.toString() == trailId &&
              e.ownerUserId == owner,
        )
        .firstOrNull;

    if (existing != null) {
      final oldFields = existing.payload['fields'];
      final mergedFields = <String, dynamic>{
        if (oldFields is Map) ...Map<String, dynamic>.from(oldFields),
        ...fields,
      };
      if (!fields.containsKey('newTagNames'))
        mergedFields.remove('newTagNames');
      final oldRemoved = existing.payload['removedPhotos'];
      final mergedRemoved = <String>{
        if (oldRemoved is List) ...oldRemoved.map((e) => e.toString()),
        ...removedPhotos,
      }.toList();
      final updated = await _store.update(
        existing.id,
        (cur) => cur.copyWith(
          payload: <String, dynamic>{
            ...cur.payload,
            'fields': mergedFields,
            'removedPhotos': mergedRemoved,
          },
          files: List<String>.unmodifiable(<String>[
            ...cur.files,
            ...copiedFiles,
          ]),
        ),
      );
      if (updated != null) {
        await _refreshStateFromStore();
        return updated;
      }
      // Item vanished meanwhile: fall through and queue a fresh one.
    }

    final now = _now();
    final item = LiveOutboxItem(
      id: generateLiveOutboxItemId(),
      kind: LiveOutboxKind.trailEdit,
      payload: <String, dynamic>{
        'trailId': trailId,
        'baseUpdated': baseUpdated,
        'fields': Map<String, dynamic>.from(fields),
        'removedPhotos': List<String>.from(removedPhotos),
      },
      files: List<String>.unmodifiable(copiedFiles),
      createdAt: now,
      attempts: 0,
      nextAttemptAt: now,
      ownerUserId: owner,
    );
    await _store.add(item);
    await _refreshStateFromStore();
    return item;
  }

  static String? _nonEmpty(String? v) =>
      (v == null || v.trim().isEmpty) ? null : v;

  String? _currentActorId() {
    try {
      return ref.read(authProvider).value?.actorId;
    } catch (_) {
      return null;
    }
  }

  /// Queues a trail review (`PUT /comment`) with client-minted PocketBase [id].
  Future<LiveOutboxItem> enqueueReview({
    String? id,
    required String trailId,
    String? authorId,
    int? rating,
    List<String> conditions = const <String>[],
    String text = '',
  }) async {
    await ready;
    final recordId = (id != null && id.isNotEmpty) ? id : mintPocketBaseId();
    final resolvedAuthor = _nonEmpty(authorId) ?? _currentActorId();
    final now = _now();
    final item = LiveOutboxItem(
      id: generateLiveOutboxItemId(),
      kind: LiveOutboxKind.review,
      payload: <String, dynamic>{
        'id': recordId,
        'trail': trailId,
        if (resolvedAuthor != null && resolvedAuthor.isNotEmpty)
          'author': resolvedAuthor,
        if (rating != null) 'rating': rating,
        'conditions': List<String>.from(conditions),
        'text': text,
      },
      files: const <String>[],
      createdAt: now,
      attempts: 0,
      nextAttemptAt: now,
      ownerUserId: _currentUserId(),
    );
    await _store.add(item);
    await _refreshStateFromStore();
    return item;
  }

  /// Queues a summit log (`PUT /summit-log/form` + per-photo
  /// `POST /summit-log/form/$id`), copying GPX and photos into the outbox files
  /// directory and tracking `nextPhotoIndex` for crash/failure resume.
  Future<LiveOutboxItem> enqueueSummitLog({
    String? id,
    required String trailId,
    String? authorId,
    required DateTime date,
    double? distanceM,
    double? elevationGainM,
    double? elevationLossM,
    int? durationS,
    String text = '',
    String? gpxData,
    String? gpxPath,
    String? polyline,
    bool showStart = true,
    String activityType = 'hike',
    List<String> photoPaths = const <String>[],
    List<Uint8List> photoBytesList = const <Uint8List>[],
    String? retireLocalId,
  }) async {
    await ready;
    final recordId = (id != null && id.isNotEmpty) ? id : mintPocketBaseId();
    final resolvedAuthor = _nonEmpty(authorId) ?? _currentActorId();
    final trimmedActivityType = activityType.trim();
    final normalizedActivityType =
        trimmedActivityType.isEmpty ? 'hike' : trimmedActivityType;

    String? gpxOutboxPath;
    if (gpxPath != null && gpxPath.isNotEmpty) {
      gpxOutboxPath = await _store.copyFileToOutbox(
        File(gpxPath),
        hintName: 'track.gpx',
      );
    }
    if (gpxOutboxPath == null && gpxData != null && gpxData.isNotEmpty) {
      gpxOutboxPath = await _store.writeBytesToOutbox(
        Uint8List.fromList(utf8.encode(gpxData)),
        extension: '.gpx',
      );
    }

    final photoOutboxPaths = <String>[];
    for (final path in photoPaths) {
      if (path.isEmpty) continue;
      final copied = await _store.copyFileToOutbox(File(path));
      if (copied != null) {
        photoOutboxPaths.add(copied);
      }
    }
    for (final bytes in photoBytesList) {
      if (bytes.isEmpty) continue;
      final copied = await _store.writeBytesToOutbox(bytes, extension: '.jpg');
      if (copied != null) {
        photoOutboxPaths.add(copied);
      }
    }

    final allFiles = <String>[
      if (gpxOutboxPath != null) gpxOutboxPath,
      ...photoOutboxPaths,
    ];

    final now = _now();
    final item = LiveOutboxItem(
      id: generateLiveOutboxItemId(),
      kind: LiveOutboxKind.summitLog,
      payload: <String, dynamic>{
        'id': recordId,
        'trail': trailId,
        if (resolvedAuthor != null && resolvedAuthor.isNotEmpty)
          'author': resolvedAuthor,
        'date': date.toUtc().toIso8601String(),
        if (distanceM != null && distanceM.isFinite) 'distance': distanceM,
        if (elevationGainM != null && elevationGainM.isFinite)
          'elevation_gain': elevationGainM,
        if (elevationLossM != null && elevationLossM.isFinite)
          'elevation_loss': elevationLossM,
        if (durationS != null) 'duration': durationS,
        'text': text,
        if (polyline != null && polyline.isNotEmpty) 'polyline': polyline,
        'show_start': showStart,
        'activity_type': normalizedActivityType,
        if (gpxOutboxPath != null) 'gpxOutboxPath': gpxOutboxPath,
        'photoOutboxPaths': List<String>.from(photoOutboxPaths),
        'created': false,
        'nextPhotoIndex': 0,
        if (retireLocalId != null && retireLocalId.isNotEmpty)
          'retireLocalId': retireLocalId,
      },
      files: List<String>.unmodifiable(allFiles),
      createdAt: now,
      attempts: 0,
      nextAttemptAt: now,
      ownerUserId: _currentUserId(),
    );
    await _store.add(item);
    await _refreshStateFromStore();
    return item;
  }

  /// Queues a sanitized (EXIF-stripped) trailhead start photo for offline
  /// replay to `POST /trails/$trailId/start-photos`.
  Future<LiveOutboxItem> enqueueStartPhoto({
    required String trailId,
    required Uint8List sanitizedBytes,
  }) async {
    await ready;
    final trimmedTrailId = trailId.trim();
    if (trimmedTrailId.isEmpty) {
      throw ArgumentError.value(trailId, 'trailId', 'must not be empty');
    }
    if (sanitizedBytes.isEmpty) {
      throw ArgumentError.value(
        sanitizedBytes,
        'sanitizedBytes',
        'must not be empty',
      );
    }

    final files = <String>[];
    String? fallbackBase64;
    final stagedPath = await _store.writeBytesToOutbox(
      sanitizedBytes,
      extension: '.jpg',
    );
    if (stagedPath != null) {
      files.add(stagedPath);
    } else {
      fallbackBase64 = base64Encode(sanitizedBytes);
    }

    final now = _now();
    final item = LiveOutboxItem(
      id: generateLiveOutboxItemId(),
      kind: LiveOutboxKind.startPhoto,
      payload: <String, dynamic>{
        'trail_id': trimmedTrailId,
        'photoBase64': ?fallbackBase64,
      },
      files: List<String>.unmodifiable(files),
      createdAt: now,
      attempts: 0,
      nextAttemptAt: now,
      ownerUserId: _currentUserId(),
    );
    await _store.add(item);
    await _refreshStateFromStore();
    return item;
  }

  /// Flushes due pending items sequentially. Concurrent calls coalesce cleanly.
  Future<void> flush({bool ignoreBackoff = false}) {
    final existing = _flushFuture;
    if (existing != null) {
      _flushAgain = true;
      if (ignoreBackoff) _flushAgainIgnoreBackoff = true;
      return existing;
    }

    final future = _runFlushLoop(initialIgnoreBackoff: ignoreBackoff);
    _flushFuture = future;
    return future.whenComplete(() {
      if (identical(_flushFuture, future)) {
        _flushFuture = null;
      }
    });
  }

  Future<void> _runFlushLoop({required bool initialIgnoreBackoff}) async {
    await ready;
    if (!ref.mounted) return;
    state = state.copyWith(flushing: true);
    var ignoreBackoff = initialIgnoreBackoff;
    try {
      do {
        _flushAgain = false;
        _flushAgainIgnoreBackoff = false;
        await _flushOnce(ignoreBackoff: ignoreBackoff);
        ignoreBackoff = _flushAgainIgnoreBackoff;
      } while (_flushAgain && ref.mounted);
    } finally {
      if (ref.mounted) {
        await _refreshStateFromStore(flushing: false);
      }
    }
  }

  Future<void> _flushOnce({required bool ignoreBackoff}) async {
    final snapshot = await _store.loadItems();
    if (!ref.mounted) return;

    for (final item in snapshot) {
      if (!ref.mounted) return;
      final currentUser = _currentUserId();
      final owner = item.ownerUserId;
      if (owner != null && currentUser == null) {
        // Signed out or 401 session expiry: keep the item and its files
        // queued without dispatching until the account signs back in.
        continue;
      }
      if (currentUser != null && owner != null && owner != currentUser) {
        debugPrint(
          'LiveOutboxNotifier: dropping ${item.kind.wireValue} item '
          '${item.id} queued by another account',
        );
        await _store.remove(item.id, deleteFiles: true);
        continue;
      }
      if (item.state != LiveOutboxItemState.pending) continue;
      final now = _now();
      if (!ignoreBackoff && !item.isDueAt(now)) continue;

      try {
        final sent = await _dispatchItem(item);
        if (!sent) {
          // e.g. TrailLiveService not configured yet — keep queued without error.
          continue;
        }
        if (item.kind == LiveOutboxKind.summitLog) {
          final retireLocalId =
              item.payload['retireLocalId']?.toString().trim() ?? '';
          if (retireLocalId.isNotEmpty && ref.mounted) {
            await ref.read(liveOutboxRetireLocalTrailProvider)(retireLocalId);
          }
        }
        await _store.remove(item.id, deleteFiles: true);
        if (item.kind == LiveOutboxKind.trailEdit) {
          final trailId = item.payload['trailId']?.toString() ?? '';
          if (trailId.isNotEmpty && ref.mounted) {
            ref.read(liveOutboxTrailInvalidatorProvider)(trailId);
          }
        } else if (item.kind == LiveOutboxKind.summitLog) {
          final trailId = item.payload['trail']?.toString() ?? '';
          if (trailId.isNotEmpty && ref.mounted) {
            ref.read(liveOutboxCommentInvalidatorProvider)(trailId);
            ref.read(liveOutboxSummitLogInvalidatorProvider)(trailId);
            ref.read(liveOutboxTrailInvalidatorProvider)(trailId);
          }
        } else if (item.kind == LiveOutboxKind.review) {
          final trailId = item.payload['trail']?.toString() ?? '';
          if (trailId.isNotEmpty && ref.mounted) {
            ref.read(liveOutboxCommentInvalidatorProvider)(trailId);
            ref.read(liveOutboxTrailInvalidatorProvider)(trailId);
          }
        }
      } catch (e) {
        await _handleDispatchError(item, e);
      }
      if (ref.mounted) {
        await _refreshStateFromStore();
      }
    }
  }

  /// Resolves a conflicted `trail_edit` by resending without
  /// `X-Expected-Updated` ("Păstrează varianta mea").
  Future<bool> resolveConflictKeepMine(String id) async {
    await ready;
    if (_flushFuture != null) {
      await _flushFuture;
    }
    final items = await _store.loadItems();
    final item = items.where((e) => e.id == id).firstOrNull;
    if (item == null || item.kind != LiveOutboxKind.trailEdit) return false;

    try {
      await _sendTrailEdit(item, sendPrecondition: false);
      await _store.remove(item.id, deleteFiles: true);
      final trailId = item.payload['trailId']?.toString() ?? '';
      if (trailId.isNotEmpty && ref.mounted) {
        ref.read(liveOutboxTrailInvalidatorProvider)(trailId);
      }
      await _refreshStateFromStore();
      return true;
    } catch (e) {
      if (_isPermanentClientError(e, item)) {
        debugPrint(
          'LiveOutboxNotifier: dropping trail_edit ${item.id} on keep-mine 4xx: $e',
        );
        await _store.remove(item.id, deleteFiles: true);
      } else {
        // Offline or 5xx/429 while resolving: move back to pending with
        // skipPrecondition=true so the next flush overwrites as requested.
        final now = _now();
        final nextAttempts = item.attempts + 1;
        final delay = _retryDelayFor(e, nextAttempts);
        await _store.update(item.id, (cur) {
          final nextPayload = Map<String, dynamic>.from(cur.payload)
            ..['skipPrecondition'] = true;
          final knownServerPhotos = _serverPhotosOf(cur);
          if (knownServerPhotos.isNotEmpty) {
            nextPayload['serverPhotos'] = knownServerPhotos;
          }
          return cur.copyWith(
            payload: nextPayload,
            state: LiveOutboxItemState.pending,
            clearServerRecord: true,
            attempts: nextAttempts,
            nextAttemptAt: now.add(delay),
          );
        });
      }
      await _refreshStateFromStore();
      return false;
    }
  }

  /// Resolves a conflicted `trail_edit` by discarding the queued edit,
  /// deleting its copied photos, and invalidating `trailProvider(trailId)`
  /// ("Ia varianta de pe server").
  Future<void> resolveConflictTakeServer(String id) async {
    await ready;
    final removed = await _store.remove(id, deleteFiles: true);
    final trailId = removed?.payload['trailId']?.toString() ?? '';
    await _refreshStateFromStore();
    if (trailId.isNotEmpty && ref.mounted) {
      ref.read(liveOutboxTrailInvalidatorProvider)(trailId);
    }
  }

  Future<bool> _dispatchItem(LiveOutboxItem item) async {
    switch (item.kind) {
      case LiveOutboxKind.report:
        final service = ref.read(trailLiveServiceProvider);
        if (service == null || !service.isConfigured) return false;
        Uint8List? photoBytes;
        if (item.files.isNotEmpty) {
          final f = File(item.files.first);
          if (await f.exists()) {
            photoBytes = await f.readAsBytes();
          }
        } else {
          final b64 = item.payload['photoBase64']?.toString();
          if (b64 != null && b64.isNotEmpty) {
            photoBytes = base64Decode(b64);
          }
        }
        await service.createReport(
          trailId: item.payload['trailId']?.toString(),
          category: TrailReportCategory.fromApi(
            item.payload['category']?.toString(),
          ),
          note: item.payload['note']?.toString(),
          lat: (item.payload['lat'] as num).toDouble(),
          lon: (item.payload['lon'] as num).toDouble(),
          ele: (item.payload['ele'] as num?)?.toDouble(),
          alongTrackM: (item.payload['alongTrackM'] as num?)?.toDouble(),
          photoJpegBytes: photoBytes,
          photoVerified: item.payload['photoVerified'] == true,
        );
        return true;

      case LiveOutboxKind.vote:
        final service = ref.read(trailLiveServiceProvider);
        if (service == null || !service.isConfigured) return false;
        await service.voteReport(
          reportId: item.payload['reportId']?.toString() ?? '',
          vote: _voteTypeFromApi(item.payload['vote']?.toString()),
        );
        return true;

      case LiveOutboxKind.trailEdit:
        final skipPrecondition = item.payload['skipPrecondition'] == true;
        await _sendTrailEdit(item, sendPrecondition: !skipPrecondition);
        return true;

      case LiveOutboxKind.summitLog:
        await _sendSummitLog(item);
        return true;

      case LiveOutboxKind.review:
        await _sendReview(item);
        return true;

      case LiveOutboxKind.startPhoto:
        await _sendStartPhoto(item);
        return true;
    }
  }

  Future<void> _sendStartPhoto(LiveOutboxItem item) async {
    final trailId = item.payload['trail_id']?.toString().trim() ?? '';
    if (trailId.isEmpty) return;

    MultipartFile? photoPart;
    if (item.files.isNotEmpty) {
      final stagedFile = File(item.files.first);
      if (!await stagedFile.exists()) return;
      photoPart = await MultipartFile.fromFile(
        stagedFile.path,
        filename: 'start_photo.jpg',
      );
    } else {
      final b64 = item.payload['photoBase64']?.toString();
      if (b64 != null && b64.isNotEmpty) {
        photoPart = MultipartFile.fromBytes(
          base64Decode(b64),
          filename: 'start_photo.jpg',
        );
      }
    }
    if (photoPart == null) return;

    final formData = FormData.fromMap(<String, dynamic>{'photo': photoPart});
    try {
      await ref
          .read(apiProvider)
          .post<Object?>('/trails/$trailId/start-photos', data: formData);
    } catch (e) {
      // 409 (already uploaded by this hiker or trail already has max photos)
      // is terminal and treated as flushed so the staged file is cleaned up.
      if (e is DioException && e.response?.statusCode == 409) {
        return;
      }
      rethrow;
    }
  }

  bool _isAlreadyExists409(Object error) {
    if (error is! DioException) return false;
    if (error.response?.statusCode != 409) return false;
    final envelope = ApiErrorEnvelope.fromDio(error);
    return envelope?.code == 'already_exists' ||
        envelope?.message == 'already_exists';
  }

  Future<void> _sendReview(LiveOutboxItem item) async {
    final recordId = item.payload['id']?.toString() ?? '';
    final trailId = item.payload['trail']?.toString() ?? '';
    // The web schema requires `author`; items queued while the actor was
    // unknown get it resolved now. Still unknown -> transient (keep queued),
    // never a 4xx that would silently drop the review.
    var author = item.payload['author']?.toString() ?? '';
    if (author.isEmpty) author = _currentActorId() ?? '';
    if (author.isEmpty) {
      throw StateError('review author unknown yet; retry later');
    }
    final rawRating = item.payload['rating'];
    final rating = rawRating is int
        ? rawRating
        : (rawRating is num ? rawRating.toInt() : null);
    final rawConditions = item.payload['conditions'];
    final conditions = rawConditions is List
        ? rawConditions.map((e) => e.toString()).toList()
        : const <String>[];
    final text = item.payload['text']?.toString() ?? '';

    final body = <String, dynamic>{
      'id': recordId,
      'trail': trailId,
      if (author.isNotEmpty) 'author': author,
      if (rating != null) 'rating': rating,
      'conditions': conditions,
      'text': text,
    };

    try {
      await ref.read(apiProvider).put<Object?>('/comment', data: body);
    } catch (e) {
      if (_isAlreadyExists409(e)) return;
      rethrow;
    }
  }

  Future<void> _sendSummitLog(LiveOutboxItem item) async {
    final api = ref.read(apiProvider);
    final recordId = item.payload['id']?.toString() ?? '';
    final trailId = item.payload['trail']?.toString() ?? '';
    var author = item.payload['author']?.toString() ?? '';
    if (author.isEmpty) author = _currentActorId() ?? '';
    final date = item.payload['date']?.toString() ?? '';
    final text = item.payload['text']?.toString() ?? '';
    final distance = item.payload['distance'];
    final elevationGain = item.payload['elevation_gain'];
    final elevationLoss = item.payload['elevation_loss'];
    final duration = item.payload['duration'];
    final polyline = item.payload['polyline']?.toString() ?? '';
    final rawShowStart = item.payload['show_start'];
    final showStart = rawShowStart is bool ? rawShowStart : true;
    final rawActivityType =
        item.payload['activity_type']?.toString().trim() ?? '';
    final activityType = rawActivityType.isEmpty ? 'hike' : rawActivityType;

    final alreadyCreated = item.payload['created'] == true;
    if (!alreadyCreated) {
      final fields = <MapEntry<String, String>>[
        MapEntry('id', recordId),
        MapEntry('trail', trailId),
        if (author.isNotEmpty) MapEntry('author', author),
        if (date.isNotEmpty) MapEntry('date', date),
        MapEntry('text', text),
        if (distance != null) MapEntry('distance', distance.toString()),
        if (elevationGain != null)
          MapEntry('elevation_gain', elevationGain.toString()),
        if (elevationLoss != null)
          MapEntry('elevation_loss', elevationLoss.toString()),
        if (duration != null) MapEntry('duration', duration.toString()),
        if (polyline.isNotEmpty) MapEntry('polyline', polyline),
        MapEntry('show_start', showStart.toString()),
        MapEntry('activity_type', activityType),
      ];

      final files = <MapEntry<String, MultipartFile>>[];
      final gpxOutboxPath = item.payload['gpxOutboxPath']?.toString() ?? '';
      if (gpxOutboxPath.isNotEmpty) {
        final gpxFile = File(gpxOutboxPath);
        if (await gpxFile.exists()) {
          files.add(
            MapEntry(
              'gpx',
              await MultipartFile.fromFile(
                gpxFile.path,
                filename: 'track.gpx',
              ),
            ),
          );
        }
      }

      final createForm = FormData()
        ..fields.addAll(fields)
        ..files.addAll(files);

      try {
        await api.put<Object?>('/summit-log/form', data: createForm);
      } catch (e) {
        if (!_isAlreadyExists409(e)) rethrow;
      }

      await _store.update(
        item.id,
        (cur) => cur.copyWith(
          payload: <String, dynamic>{...cur.payload, 'created': true},
        ),
      );
    }

    final rawPhotos = item.payload['photoOutboxPaths'];
    final photoPaths = rawPhotos is List
        ? rawPhotos.map((e) => e.toString()).toList()
        : const <String>[];
    final rawNext = item.payload['nextPhotoIndex'];
    final startIndex = rawNext is int
        ? rawNext
        : (rawNext is num ? rawNext.toInt() : 0);

    for (var i = startIndex.clamp(0, photoPaths.length);
        i < photoPaths.length;
        i++) {
      final photoPath = photoPaths[i];
      if (photoPath.isNotEmpty) {
        final file = File(photoPath);
        if (await file.exists()) {
          final photoForm = FormData()
            ..files.add(
              MapEntry(
                'photos+',
                await MultipartFile.fromFile(
                  file.path,
                  filename: p.basename(file.path),
                ),
              ),
            );
          try {
            await api.post<Object?>(
              '/summit-log/form/$recordId',
              data: photoForm,
            );
          } catch (e) {
            // The summit log already exists server-side: a permanent 4xx on
            // one photo must not drop the item (that would skip retiring the
            // local draft and lose the remaining photos). Skip this photo.
            if (!_isPermanentClientError(e, item)) rethrow;
            debugPrint(
              'LiveOutboxNotifier: skipping summit-log photo $i for '
              '${item.id} after permanent 4xx — $e',
            );
          }
        }
      }

      await _store.update(
        item.id,
        (cur) => cur.copyWith(
          payload: <String, dynamic>{
            ...cur.payload,
            'created': true,
            'nextPhotoIndex': i + 1,
          },
        ),
      );
    }
  }

  Future<void> _sendTrailEdit(
    LiveOutboxItem item, {
    required bool sendPrecondition,
  }) async {
    final trailId = item.payload['trailId']?.toString() ?? '';
    final baseUpdated = item.payload['baseUpdated']?.toString() ?? '';
    final rawFields = item.payload['fields'];
    final fieldsMap = rawFields is Map
        ? Map<String, dynamic>.from(rawFields)
        : <String, dynamic>{};
    final rawRemoved = item.payload['removedPhotos'];
    final removedPhotos = rawRemoved is List
        ? rawRemoved
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList()
        : const <String>[];

    final tagIds = <String>[];
    final rawTags = fieldsMap['tags'];
    if (rawTags is List) {
      for (final t in rawTags) {
        final s = t.toString();
        if (s.isNotEmpty) tagIds.add(s);
      }
    }
    final rawNewTagNames = fieldsMap['newTagNames'];
    if (rawNewTagNames is List && rawNewTagNames.isNotEmpty) {
      final tagNotifier = ref.read(tagProvider.notifier);
      for (final rawName in rawNewTagNames) {
        final name = rawName.toString().trim();
        if (name.isEmpty) continue;
        final created = await tagNotifier.create(name);
        if (created.id != null && created.id!.isNotEmpty) {
          tagIds.add(created.id!);
        }
      }
    }

    final formFields = <MapEntry<String, String>>[
      MapEntry('id', trailId),
      for (final entry in fieldsMap.entries)
        if (entry.key != 'id' &&
            entry.key != 'tags' &&
            entry.key != 'newTagNames' &&
            entry.value != null)
          MapEntry(entry.key, entry.value.toString()),
      for (final tagId in tagIds) MapEntry('tags', tagId),
      for (final filename in removedPhotos)
        MapEntry('photos-', _photoBasename(filename)),
    ];

    final serverPhotos = _serverPhotosOf(item);
    final formFiles = <MapEntry<String, MultipartFile>>[];
    for (final filePath in item.files) {
      // Already on the server (e.g. an earlier attempt whose response was
      // lost): re-sending would store the photo twice.
      if (_photoOnServer(filePath, serverPhotos)) continue;
      final file = File(filePath);
      if (!await file.exists()) continue;
      formFiles.add(
        MapEntry(
          'photos+',
          await MultipartFile.fromFile(
            file.path,
            filename: p.basename(file.path),
          ),
        ),
      );
    }

    final formData = FormData()
      ..fields.addAll(formFields)
      ..files.addAll(formFiles);

    final api = ref.read(apiProvider);
    final headers = <String, Object>{
      if (sendPrecondition && baseUpdated.isNotEmpty)
        'X-Expected-Updated': baseUpdated,
    };

    await api.post<Object?>(
      '/trail/form/$trailId',
      data: formData,
      queryParameters: const {'expand': 'category,tags,author'},
      options: headers.isEmpty ? null : Options(headers: headers),
    );
  }

  List<String> _serverPhotosOf(LiveOutboxItem item) {
    final out = <String>{};
    final rawServer = item.serverRecord?['photos'];
    if (rawServer is List) out.addAll(rawServer.map((e) => e.toString()));
    final rawKept = item.payload['serverPhotos'];
    if (rawKept is List) out.addAll(rawKept.map((e) => e.toString()));
    return out.toList();
  }

  Future<void> _handleDispatchError(LiveOutboxItem item, Object error) async {
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == 409 && item.kind == LiveOutboxKind.trailEdit) {
        final envelope = ApiErrorEnvelope.fromDio(error);
        if (envelope?.code == 'conflict') {
          final rawServer = envelope?.details?['server'];
          final serverRecord = rawServer is Map
              ? Map<String, dynamic>.from(rawServer)
              : null;
          final rawFields = item.payload['fields'];
          final rawRemoved = item.payload['removedPhotos'];
          if (serverRecord != null &&
              rawFields is Map &&
              serverRecordMatchesTrailEdit(
                serverRecord,
                fields: Map<String, dynamic>.from(rawFields),
                removedPhotos: rawRemoved is List
                    ? rawRemoved.map((e) => e.toString()).toList()
                    : const <String>[],
                newPhotoPaths: item.files,
              )) {
            // The server already holds exactly this edit: not a conflict.
            await _store.remove(item.id, deleteFiles: true);
            final trailId = item.payload['trailId']?.toString() ?? '';
            if (trailId.isNotEmpty && ref.mounted) {
              ref.read(liveOutboxTrailInvalidatorProvider)(trailId);
            }
            return;
          }
          await _store.update(
            item.id,
            (cur) => cur.copyWith(
              state: LiveOutboxItemState.conflict,
              serverRecord: serverRecord,
            ),
          );
          return;
        }
      }
    }

    if (_isPermanentClientError(error, item)) {
      debugPrint(
        'LiveOutboxNotifier: dropping ${item.kind.wireValue} item ${item.id} '
        'after permanent 4xx error — $error',
      );
      await _store.remove(item.id, deleteFiles: true);
      return;
    }

    // Retryable failure (connection error / timeout / 5xx / 429): backoff 30s -> 15m.
    final now = _now();
    final nextAttempts = item.attempts + 1;
    final delay = _retryDelayFor(error, nextAttempts);
    await _store.update(
      item.id,
      (cur) =>
          cur.copyWith(attempts: nextAttempts, nextAttemptAt: now.add(delay)),
    );
  }

  bool _isPermanentClientError(Object error, LiveOutboxItem item) {
    if (error is! DioException) return false;
    final status = error.response?.statusCode;
    if (status == null) return false;
    // Session expiry, timeouts, rate limits and missing legal consent say
    // nothing about the item itself: keep it and back off (same split as
    // `shouldConsumeSyncAttempt`).
    if (status == 401 || status == 408 || status == 429) return false;
    if (status == 403 &&
        ApiErrorEnvelope.fromDio(error)?.code == 'consent_required') {
      return false;
    }
    if (status == 409 && item.kind == LiveOutboxKind.trailEdit) {
      final envelope = ApiErrorEnvelope.fromDio(error);
      if (envelope?.code == 'conflict') return false;
    }
    return status >= 400 && status < 500;
  }

  Duration _retryDelayFor(Object error, int nextAttempts) {
    final base = backoffForAttempt(nextAttempts);
    if (error is DioException && error.response?.statusCode == 429) {
      final retrySec = ApiErrorEnvelope.fromDio(error)?.retryAfterSec;
      if (retrySec != null && retrySec > 0) {
        final clamped = retrySec.clamp(
          minBackoff.inSeconds,
          maxBackoff.inSeconds,
        );
        return Duration(seconds: math.max(base.inSeconds, clamped));
      }
    }
    return base;
  }

  Future<void> _refreshStateFromStore({bool? flushing}) async {
    final items = await _store.loadItems();
    if (!ref.mounted) return;
    state = state.copyWith(
      items: items,
      loaded: true,
      flushing: flushing ?? state.flushing,
    );
    _syncPeriodicTimer();
  }

  void _syncPeriodicTimer() {
    final needsTimer = state.hasPending;
    if (!needsTimer) {
      _periodicTimer?.cancel();
      _periodicTimer = null;
      return;
    }
    if (_periodicTimer != null) return;
    final interval = ref.read(liveOutboxPeriodicIntervalProvider);
    _periodicTimer = Timer.periodic(interval, (_) {
      if (!ref.mounted) return;
      if (!state.hasPending) {
        _periodicTimer?.cancel();
        _periodicTimer = null;
        return;
      }
      if (!ref.read(onlineStatusProvider)) return;
      unawaited(flush());
    });
  }
}

String _photoBasename(String path) => path.split(RegExp(r'[\\/]')).last;
