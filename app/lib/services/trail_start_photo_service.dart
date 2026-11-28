import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/util/geo/geo_math.dart';
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/io/atomic_write.dart';
import 'package:hiiko/util/tour/photo_window.dart' show stripTourPhotoBytes;

/// Default trailhead proximity gate radius in metres (`MPL-6`).
const double kTrailStartPhotoGateMeters = 80.0;

/// Filename storing asked-before trail IDs in the app documents directory.
const String kTrailStartPhotoAskedFileName = 'trail_start_photo_asked.json';

/// Outcome of attempting to sanitize and submit (or queue offline) a trail
/// start photo.
enum StartPhotoSubmitResult {
  uploaded,
  queuedOffline,
  skippedOrFull,
  failed,
}

/// Injectable EXIF/GPS stripper function signature.
typedef StripStartPhotoBytesFn = Future<Uint8List> Function(Uint8List rawBytes);

/// Provider for the persistent asked-before store (test seam).
final trailStartPhotoAskedStoreProvider = Provider<TrailStartPhotoAskedStore>(
  (ref) => TrailStartPhotoAskedStore(),
);

/// Provider for the EXIF/GPS photo byte stripper (test seam).
final trailStartPhotoStripperProvider = Provider<StripStartPhotoBytesFn>(
  (ref) => stripTourPhotoBytes,
);

/// Returns `true` when `(userLat, userLon)` is within [maxMeters] (default
/// `80.0 m`) of `(startLat, startLon)` using spherical [haversineMeters].
bool isWithinTrailStartGate({
  required double userLat,
  required double userLon,
  required double startLat,
  required double startLon,
  double maxMeters = kTrailStartPhotoGateMeters,
}) {
  if (!userLat.isFinite ||
      !userLon.isFinite ||
      !startLat.isFinite ||
      !startLon.isFinite ||
      !maxMeters.isFinite ||
      maxMeters < 0) {
    return false;
  }
  final distanceM = haversineMeters(userLat, userLon, startLat, startLon);
  return distanceM <= maxMeters;
}

/// Resolves a trail's start coordinates from `trail.lat`/`trail.lon` or, when
/// absent, from the first GPX track/route/waypoint coordinate.
({double lat, double lon})? resolveTrailStartCoordinates(Trail trail) {
  final lat = trail.lat;
  final lon = trail.lon;
  if (lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      !(lat == 0.0 && lon == 0.0)) {
    return (lat: lat, lon: lon);
  }
  final points = trail.expand?.gpx?.allPoints;
  if (points != null && points.isNotEmpty) {
    final first = points.first;
    final pLat = first.lat;
    final pLon = first.lon;
    if (pLat.isFinite && pLon.isFinite) {
      return (lat: pLat, lon: pLon);
    }
  }
  if (lat != null && lon != null && lat.isFinite && lon.isFinite) {
    return (lat: lat, lon: lon);
  }
  return null;
}

/// Persists the set of trail IDs for which the hiker has already been prompted
/// for a trailhead start photo in `<ApplicationDocumentsDirectory>/trail_start_photo_asked.json`.
class TrailStartPhotoAskedStore {
  TrailStartPhotoAskedStore({
    Directory? directory,
    Future<Directory> Function()? directoryProvider,
  }) : _customDir = directory,
       _directoryProvider =
           directoryProvider ?? getApplicationDocumentsDirectory,
       _inMemoryOnly = false;

  /// Pure in-memory store (no disk I/O) for widget/FakeAsync tests.
  TrailStartPhotoAskedStore.inMemory({Iterable<String> initialIds = const []})
    : _customDir = null,
      _directoryProvider = getApplicationDocumentsDirectory,
      _inMemoryOnly = true,
      _cache = Set<String>.from(initialIds);

  static const String fileName = kTrailStartPhotoAskedFileName;

  final Directory? _customDir;
  final Future<Directory> Function() _directoryProvider;
  final bool _inMemoryOnly;

  Set<String>? _cache;
  File? _resolvedFile;
  Future<void> _opQueue = Future<void>.value();

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _opQueue = _opQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  Future<File?> _resolveFile() async {
    if (_inMemoryOnly) return null;
    if (_resolvedFile != null) return _resolvedFile;
    if (_customDir != null) {
      return _resolvedFile = File(p.join(_customDir.path, fileName));
    }
    if (kIsWeb) return null;
    try {
      final dir = await _directoryProvider();
      return _resolvedFile = File(p.join(dir.path, fileName));
    } catch (_) {
      return null;
    }
  }

  Future<Set<String>> _ensureLoadedLocked() async {
    final existing = _cache;
    if (existing != null) return existing;

    final loaded = <String>{};
    try {
      final file = await _resolveFile();
      if (file != null && await file.exists()) {
        final raw = (await file.readAsString()).trim();
        if (raw.isNotEmpty) {
          final decoded = jsonDecode(raw);
          if (decoded is Map) {
            final ids = decoded['asked'];
            if (ids is List) {
              for (final entry in ids) {
                final text = entry?.toString().trim() ?? '';
                if (text.isNotEmpty) loaded.add(text);
              }
            }
          } else if (decoded is List) {
            for (final entry in decoded) {
              final text = entry?.toString().trim() ?? '';
              if (text.isNotEmpty) loaded.add(text);
            }
          }
        }
      }
    } catch (e) {
      debugPrint('TrailStartPhotoAskedStore: failed to read asked ids — $e');
    }

    _cache = loaded;
    return loaded;
  }

  Future<void> _persistLocked(Set<String> ids) async {
    final file = await _resolveFile();
    if (file == null) return;
    try {
      final sorted = ids.toList()..sort();
      final payload = jsonEncode(<String, dynamic>{
        'version': 1,
        'asked': sorted,
      });
      await atomicWriteString(file, payload);
    } catch (e) {
      debugPrint('TrailStartPhotoAskedStore: failed to persist asked ids — $e');
    }
  }

  /// Loads and returns an immutable snapshot of all asked trail IDs.
  Future<Set<String>> loadAskedIds() => _serialized(() async {
    final set = await _ensureLoadedLocked();
    return Set<String>.unmodifiable(set);
  });

  /// Returns `true` if the hiker was already prompted for [trailId].
  Future<bool> hasBeenAsked(String trailId) => _serialized(() async {
    final trimmed = trailId.trim();
    if (trimmed.isEmpty) return false;
    final set = await _ensureLoadedLocked();
    return set.contains(trimmed);
  });

  /// Records [trailId] as prompted and atomically persists to disk.
  Future<void> markAsked(String trailId) => _serialized(() async {
    final trimmed = trailId.trim();
    if (trimmed.isEmpty) return;
    final set = await _ensureLoadedLocked();
    if (!set.add(trimmed)) return;
    await _persistLocked(set);
  });

  /// Clears all persisted asked trail IDs (primarily for testing).
  Future<void> clear() => _serialized(() async {
    _cache = <String>{};
    await _persistLocked(_cache!);
  });
}

/// Checks whether the hiker should be offered the one-time trailhead start
/// photo prompt when starting navigation on [trail].
///
/// Returns `true` only when:
/// 1. [trail] has a synced, non-empty server ID (`!isUnsyncedState(trail.syncState)`).
/// 2. The user is signed in ([isAuthenticated]).
/// 3. The current GPS fix `(userLat, userLon)` is within [maxMeters] (`80 m`)
///    of the trail start (`trail.lat`/`trail.lon` or first GPX point).
/// 4. [askedStore] has not already prompted for `trail.id`.
/// 5. Either the server reports `needs_photo == true` at
///    `GET /trails/${trail.id}/start-photos`, OR the device is offline / hits
///    a connection error (allowing the photo to queue offline).
Future<bool> checkStartPhotoPromptEligibility({
  required Trail trail,
  required bool isAuthenticated,
  required double? userLat,
  required double? userLon,
  required TrailStartPhotoAskedStore askedStore,
  required Dio api,
  bool isOnline = true,
  double maxMeters = kTrailStartPhotoGateMeters,
}) async {
  final trailId = trail.id.trim();
  if (trailId.isEmpty || isUnsyncedState(trail.syncState)) {
    return false;
  }
  if (!isAuthenticated) {
    return false;
  }
  if (userLat == null ||
      userLon == null ||
      !userLat.isFinite ||
      !userLon.isFinite) {
    return false;
  }

  final start = resolveTrailStartCoordinates(trail);
  if (start == null) {
    return false;
  }

  if (!isWithinTrailStartGate(
    userLat: userLat,
    userLon: userLon,
    startLat: start.lat,
    startLon: start.lon,
    maxMeters: maxMeters,
  )) {
    return false;
  }

  if (await askedStore.hasBeenAsked(trailId)) {
    return false;
  }

  if (!isOnline) {
    return true;
  }

  try {
    final res = await api.get<Object?>(
      '/trails/$trailId/start-photos',
      options: Options(
        sendTimeout: const Duration(seconds: 3),
        receiveTimeout: const Duration(seconds: 3),
      ),
    );
    final data = res.data;
    if (data is Map) {
      return data['needs_photo'] == true;
    }
    return false;
  } catch (e) {
    if (isOfflineEditConnectionError(e)) {
      return true;
    }
    return false;
  }
}

/// Strips EXIF/GPS metadata from [rawBytes] via [stripBytes] (defaulting to
/// [stripTourPhotoBytes]), then uploads to `POST /trails/$trailId/start-photos`
/// or queues via [outbox] / [enqueueOffline] when offline or hitting a
/// connection error.
///
/// Privacy invariant: if EXIF stripping throws or returns empty bytes, returns
/// [StartPhotoSubmitResult.failed] immediately and NEVER uploads or queues
/// raw bytes.
Future<StartPhotoSubmitResult> submitOrQueueTrailStartPhoto({
  required String trailId,
  required Uint8List rawBytes,
  required Dio api,
  LiveOutboxNotifier? outbox,
  Future<void> Function({
    required String trailId,
    required Uint8List sanitizedBytes,
  })?
  enqueueOffline,
  bool isOnline = true,
  StripStartPhotoBytesFn stripBytes = stripTourPhotoBytes,
}) async {
  final trimmedTrailId = trailId.trim();
  if (trimmedTrailId.isEmpty || rawBytes.isEmpty) {
    return StartPhotoSubmitResult.failed;
  }

  final Uint8List sanitizedBytes;
  try {
    sanitizedBytes = await stripBytes(rawBytes);
  } catch (_) {
    // Privacy invariant: never upload or queue raw unstripped bytes.
    return StartPhotoSubmitResult.failed;
  }
  if (sanitizedBytes.isEmpty) {
    return StartPhotoSubmitResult.failed;
  }

  Future<StartPhotoSubmitResult> queueForLater() async {
    try {
      if (enqueueOffline != null) {
        await enqueueOffline(
          trailId: trimmedTrailId,
          sanitizedBytes: sanitizedBytes,
        );
        return StartPhotoSubmitResult.queuedOffline;
      }
      if (outbox != null) {
        await outbox.enqueueStartPhoto(
          trailId: trimmedTrailId,
          sanitizedBytes: sanitizedBytes,
        );
        return StartPhotoSubmitResult.queuedOffline;
      }
      return StartPhotoSubmitResult.failed;
    } catch (_) {
      return StartPhotoSubmitResult.failed;
    }
  }

  if (!isOnline) {
    return queueForLater();
  }

  try {
    final formData = FormData.fromMap(<String, dynamic>{
      'photo': MultipartFile.fromBytes(
        sanitizedBytes,
        filename: 'start_photo.jpg',
      ),
    });
    final res = await api.post<Object?>(
      '/trails/$trimmedTrailId/start-photos',
      data: formData,
    );
    final status = res.statusCode ?? 200;
    if (status == 200 || status == 201) {
      return StartPhotoSubmitResult.uploaded;
    }
    if (status == 409) {
      return StartPhotoSubmitResult.skippedOrFull;
    }
    return StartPhotoSubmitResult.failed;
  } catch (e) {
    if (e is DioException) {
      final status = e.response?.statusCode;
      if (status == 409) {
        return StartPhotoSubmitResult.skippedOrFull;
      }
      if (isOfflineEditConnectionError(e)) {
        return queueForLater();
      }
      return StartPhotoSubmitResult.failed;
    }
    if (isOfflineEditConnectionError(e)) {
      return queueForLater();
    }
    return StartPhotoSubmitResult.failed;
  }
}
