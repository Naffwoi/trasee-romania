import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/planned_trip.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart'
    show isOfflineEditConnectionError;
import 'package:hiiko/services/trail_live_service.dart'
    show LiveDeviceTokenStore;
import 'package:hiiko/util/io/atomic_write.dart';

/// Injectable directory provider for [PlannedTripsRepository] (defaults to
/// `getApplicationSupportDirectory`, guarded for web/headless tests).
final plannedTripsDirectoryProvider =
    Provider<Future<Directory?> Function()>(
      (ref) => () async {
        if (kIsWeb) return null;
        try {
          return await getApplicationSupportDirectory();
        } catch (_) {
          return null;
        }
      },
    );

/// Injectable anonymous device token loader (defaults to
/// [LiveDeviceTokenStore.getOrCreateToken]).
final plannedTripsDeviceTokenProvider = Provider<Future<String> Function()>(
  (ref) => LiveDeviceTokenStore.getOrCreateToken,
);

/// Riverpod 3 provider exposing [PlannedTripsRepository].
final plannedTripsRepositoryProvider = Provider<PlannedTripsRepository>((ref) {
  final dio = ref.watch(apiProvider);
  final directoryProvider = ref.watch(plannedTripsDirectoryProvider);
  final tokenLoader = ref.watch(plannedTripsDeviceTokenProvider);
  return PlannedTripsRepository(
    dio: dio,
    directoryProvider: directoryProvider,
    tokenLoader: tokenLoader,
  );
});

/// Riverpod 3 [AsyncNotifier] managing collaborative [PlannedTrip]s (`K4-1`).
class PlannedTripsNotifier extends AsyncNotifier<List<PlannedTrip>> {
  @override
  Future<List<PlannedTrip>> build() async {
    final repo = ref.watch(plannedTripsRepositoryProvider);
    return repo.fetchTrips();
  }

  /// Refreshes the planned trips list from the backend (or disk cache offline).
  Future<List<PlannedTrip>> refresh() async {
    final repo = ref.read(plannedTripsRepositoryProvider);
    final trips = await repo.fetchTrips();
    if (ref.mounted) {
      state = AsyncData<List<PlannedTrip>>(trips);
    }
    return trips;
  }

  /// Creates a new planned trip and prepends/updates it in notifier state.
  Future<PlannedTrip> createTrip({
    required String title,
    String? trailId,
    String? massifId,
    required DateTime startDate,
    required DateTime endDate,
    String sportMode = 'hiking',
    String notes = '',
    String? displayName,
  }) async {
    final repo = ref.read(plannedTripsRepositoryProvider);
    final created = await repo.createTrip(
      title: title,
      trailId: trailId,
      massifId: massifId,
      startDate: startDate,
      endDate: endDate,
      sportMode: sportMode,
      notes: notes,
      displayName: displayName,
    );
    if (ref.mounted) {
      final current = state.value ?? const <PlannedTrip>[];
      state = AsyncData<List<PlannedTrip>>(
        _upsertTripList(current, created),
      );
    }
    return created;
  }

  /// Joins an existing planned trip by [inviteCode] and updates notifier state.
  Future<PlannedTrip> joinTrip({
    String? tripId,
    required String inviteCode,
    String? displayName,
  }) async {
    final repo = ref.read(plannedTripsRepositoryProvider);
    final joined = await repo.joinTrip(
      tripId: tripId,
      inviteCode: inviteCode,
      displayName: displayName,
    );
    if (ref.mounted) {
      final current = state.value ?? const <PlannedTrip>[];
      state = AsyncData<List<PlannedTrip>>(
        _upsertTripList(current, joined),
      );
    }
    return joined;
  }

  /// Deletes an owned planned trip and removes it from notifier state.
  Future<void> deleteTrip(String tripId) async {
    final repo = ref.read(plannedTripsRepositoryProvider);
    await repo.deleteTrip(tripId);
    if (ref.mounted) {
      final current = state.value ?? const <PlannedTrip>[];
      state = AsyncData<List<PlannedTrip>>([
        for (final t in current)
          if (t.id != tripId) t,
      ]);
    }
  }

  /// Activates (or reuses) a live hiking group for [tripId].
  Future<PlannedTripGroupActivation> activateGroup(
    String tripId, {
    String? displayName,
  }) async {
    final repo = ref.read(plannedTripsRepositoryProvider);
    final result = await repo.activateGroup(tripId, displayName: displayName);
    if (ref.mounted) {
      final current = state.value ?? const <PlannedTrip>[];
      state = AsyncData<List<PlannedTrip>>(
        _upsertTripList(current, result.trip),
      );
    }
    return result;
  }
}

final plannedTripsProvider =
    AsyncNotifierProvider<PlannedTripsNotifier, List<PlannedTrip>>(
      PlannedTripsNotifier.new,
    );

/// Result of activating or reusing a live group for a [PlannedTrip].
@immutable
class PlannedTripGroupActivation {
  const PlannedTripGroupActivation({
    required this.liveGroupCode,
    required this.trip,
  });

  final String liveGroupCode;
  final PlannedTrip trip;
}

/// Offline-first repository for collaborative planned mountain trips (`K4-1`).
class PlannedTripsRepository {
  PlannedTripsRepository({
    required this._dio,
    Future<Directory?> Function()? directoryProvider,
    Future<String> Function()? tokenLoader,
    DateTime Function()? clock,
  }) : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider,
       _tokenLoader = tokenLoader ?? LiveDeviceTokenStore.getOrCreateToken,
       _clock = clock ?? DateTime.now;

  static const String cacheFileName = 'planned_trips_cache.json';

  final Dio _dio;
  final Future<Directory?> Function() _directoryProvider;
  final Future<String> Function() _tokenLoader;
  final DateTime Function() _clock;

  Future<void> _diskQueue = Future<void>.value();

  static Future<Directory?> _defaultDirectoryProvider() async {
    if (kIsWeb) return null;
    try {
      return await getApplicationSupportDirectory();
    } catch (_) {
      return null;
    }
  }

  Future<T> _serialized<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    _diskQueue = _diskQueue.then((_) async {
      try {
        completer.complete(await action());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  String _livePath(String suffix) {
    final basePath = Uri.tryParse(_dio.options.baseUrl)?.path ?? '';
    final normalizedBase = basePath.endsWith('/')
        ? basePath.substring(0, basePath.length - 1)
        : basePath;
    if (normalizedBase.endsWith('/api/v1')) {
      return '/live$suffix';
    }
    return '/api/v1/live$suffix';
  }

  Future<Options> _authHeaders() async {
    String token = '';
    try {
      token = await _tokenLoader();
    } catch (_) {}
    return Options(
      headers: <String, dynamic>{
        if (token.isNotEmpty) 'X-Device-Token': token,
      },
    );
  }

  Future<File?> _cacheFile() async {
    final base = await _directoryProvider();
    if (base == null) return null;
    return File(p.join(base.path, cacheFileName));
  }

  Future<List<PlannedTrip>> _readCacheUnlocked() async {
    final file = await _cacheFile();
    if (file == null || !await file.exists()) {
      return const <PlannedTrip>[];
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      final rawList = decoded is Map
          ? decoded['trips']
          : (decoded is List ? decoded : null);
      if (rawList is! List) return const <PlannedTrip>[];
      final out = <PlannedTrip>[];
      for (final entry in rawList) {
        if (entry is Map) {
          out.add(
            PlannedTrip.fromJson(
              Map<String, dynamic>.from(entry),
              fromCache: true,
            ),
          );
        }
      }
      return List<PlannedTrip>.unmodifiable(out);
    } catch (_) {
      return const <PlannedTrip>[];
    }
  }

  Future<void> _writeCacheUnlocked(List<PlannedTrip> trips) async {
    final file = await _cacheFile();
    if (file == null) return;
    try {
      await atomicWriteString(
        file,
        jsonEncode(<String, dynamic>{
          'version': 1,
          'updatedAt': _clock().toUtc().toIso8601String(),
          'trips': [for (final trip in trips) trip.toJson()],
        }),
      );
    } catch (e) {
      debugPrint('PlannedTripsRepository: cache write failed — $e');
    }
  }

  /// Loads cached [PlannedTrip]s from `<baseDir>/planned_trips_cache.json`.
  Future<List<PlannedTrip>> loadCachedTrips() =>
      _serialized(_readCacheUnlocked);

  static Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String && data.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(data);
        if (decoded is Map) return Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    return const <String, dynamic>{};
  }

  static bool _shouldFallbackToCache(Object error) {
    if (isOfflineEditConnectionError(error)) return true;
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == null) return true;
      return status >= 500;
    }
    return false;
  }

  /// Fetches planned trips for the current actor/device, caching atomically to
  /// `<baseDir>/planned_trips_cache.json` and falling back to cache offline.
  Future<List<PlannedTrip>> fetchTrips() async {
    try {
      final options = await _authHeaders();
      final res = await _dio.get<Object?>(
        _livePath('/trips'),
        options: options,
      );
      final raw = res.data;
      final rawList = raw is List
          ? raw
          : (_asMap(raw)['trips'] as List<dynamic>? ?? const <dynamic>[]);
      final trips = <PlannedTrip>[
        for (final entry in rawList)
          if (entry is Map)
            PlannedTrip.fromJson(Map<String, dynamic>.from(entry)),
      ];
      final immutable = List<PlannedTrip>.unmodifiable(trips);
      await _serialized(() => _writeCacheUnlocked(immutable));
      return immutable;
    } catch (e) {
      if (!_shouldFallbackToCache(e)) rethrow;
      return loadCachedTrips();
    }
  }

  /// Creates a new planned trip on the server and updates the local cache.
  Future<PlannedTrip> createTrip({
    required String title,
    String? trailId,
    String? massifId,
    required DateTime startDate,
    required DateTime endDate,
    String sportMode = 'hiking',
    String notes = '',
    String? displayName,
  }) async {
    final cleanTitle = title.trim();
    if (cleanTitle.isEmpty) {
      throw ArgumentError.value(title, 'title', 'must not be empty');
    }
    final payload = <String, dynamic>{
      'title': cleanTitle,
      if (trailId != null && trailId.trim().isNotEmpty)
        'trailId': trailId.trim(),
      if (massifId != null && massifId.trim().isNotEmpty)
        'massifId': massifId.trim(),
      'startDate': startDate.toUtc().toIso8601String(),
      'endDate': endDate.toUtc().toIso8601String(),
      'sportMode': sportMode.trim().isEmpty ? 'hiking' : sportMode.trim(),
      'notes': notes.trim(),
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
    };

    final options = await _authHeaders();
    final res = await _dio.post<Object?>(
      _livePath('/trips'),
      data: payload,
      options: options,
    );
    final body = _asMap(res.data);
    final tripJson = body['trip'] is Map
        ? Map<String, dynamic>.from(body['trip'] as Map)
        : body;
    final created = PlannedTrip.fromJson(tripJson);
    await _serialized(() async {
      final cached = await _readCacheUnlocked();
      await _writeCacheUnlocked(_upsertTripList(cached, created));
    });
    return created;
  }

  /// Joins a planned trip by [inviteCode] (and optional [tripId]) idempotently.
  Future<PlannedTrip> joinTrip({
    String? tripId,
    required String inviteCode,
    String? displayName,
  }) async {
    final cleanCode = inviteCode.trim().toUpperCase();
    final cleanTripId = tripId?.trim() ?? '';
    final pathId = cleanTripId.isNotEmpty ? cleanTripId : cleanCode;
    if (pathId.isEmpty) {
      throw ArgumentError('Either tripId or inviteCode must be provided');
    }

    final payload = <String, dynamic>{
      if (cleanCode.isNotEmpty) 'inviteCode': cleanCode,
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
    };

    final options = await _authHeaders();
    final res = await _dio.post<Object?>(
      _livePath('/trips/${Uri.encodeComponent(pathId)}/join'),
      data: payload,
      options: options,
    );
    final body = _asMap(res.data);
    final tripJson = body['trip'] is Map
        ? Map<String, dynamic>.from(body['trip'] as Map)
        : body;
    final joined = PlannedTrip.fromJson(tripJson);
    await _serialized(() async {
      final cached = await _readCacheUnlocked();
      await _writeCacheUnlocked(_upsertTripList(cached, joined));
    });
    return joined;
  }

  /// Deletes an owned planned trip and removes it from the local cache.
  Future<void> deleteTrip(String tripId) async {
    final cleanId = tripId.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError.value(tripId, 'tripId', 'must not be empty');
    }

    final options = await _authHeaders();
    await _dio.delete<Object?>(
      _livePath('/trips/${Uri.encodeComponent(cleanId)}'),
      options: options,
    );
    await _serialized(() async {
      final cached = await _readCacheUnlocked();
      await _writeCacheUnlocked([
        for (final t in cached)
          if (t.id != cleanId) t,
      ]);
    });
  }

  /// Activates (or reuses) a live hiking group for [tripId] and persists the
  /// resulting `liveGroupCode` in the local cache.
  Future<PlannedTripGroupActivation> activateGroup(
    String tripId, {
    String? displayName,
  }) async {
    final cleanId = tripId.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError.value(tripId, 'tripId', 'must not be empty');
    }

    final options = await _authHeaders();
    final payload = <String, dynamic>{
      if (displayName != null && displayName.trim().isNotEmpty)
        'displayName': displayName.trim(),
    };
    final res = await _dio.post<Object?>(
      _livePath('/trips/${Uri.encodeComponent(cleanId)}/activate-group'),
      data: payload.isEmpty ? null : payload,
      options: options,
    );
    final body = _asMap(res.data);
    final code = body['liveGroupCode']?.toString().trim() ?? '';
    final tripMap = body['trip'] is Map
        ? Map<String, dynamic>.from(body['trip'] as Map)
        : null;

    late PlannedTrip updatedTrip;
    await _serialized(() async {
      final cached = await _readCacheUnlocked();
      if (tripMap != null) {
        updatedTrip = PlannedTrip.fromJson(tripMap);
      } else {
        final existing = cached.cast<PlannedTrip?>().firstWhere(
          (t) => t?.id == cleanId,
          orElse: () => null,
        );
        if (existing == null) {
          throw StateError('Missing trip payload in activate-group response');
        }
        updatedTrip = existing.copyWith(
          liveGroupCode: code,
          fromCache: false,
        );
      }
      await _writeCacheUnlocked(_upsertTripList(cached, updatedTrip));
    });

    return PlannedTripGroupActivation(
      liveGroupCode: code.isNotEmpty ? code : (updatedTrip.liveGroupCode ?? ''),
      trip: updatedTrip,
    );
  }

  /// Deterministically splits [trips] into sorted `upcoming` (ascending by
  /// `startDate`, `endDate`, `id`) and `past` (descending by `endDate`,
  /// `startDate`, `id`) relative to [now].
  static ({List<PlannedTrip> upcoming, List<PlannedTrip> past})
  splitUpcomingAndPast(List<PlannedTrip> trips, {DateTime? now}) {
    final refNow = (now ?? DateTime.now()).toUtc();
    final upcoming = <PlannedTrip>[];
    final past = <PlannedTrip>[];

    for (final trip in trips) {
      if (trip.isUpcoming(refNow)) {
        upcoming.add(trip);
      } else {
        past.add(trip);
      }
    }

    upcoming.sort((a, b) {
      final cmpStart = a.startDate.toUtc().compareTo(b.startDate.toUtc());
      if (cmpStart != 0) return cmpStart;
      final cmpEnd = a.endDate.toUtc().compareTo(b.endDate.toUtc());
      if (cmpEnd != 0) return cmpEnd;
      return a.id.compareTo(b.id);
    });

    past.sort((a, b) {
      final cmpEnd = b.endDate.toUtc().compareTo(a.endDate.toUtc());
      if (cmpEnd != 0) return cmpEnd;
      final cmpStart = b.startDate.toUtc().compareTo(a.startDate.toUtc());
      if (cmpStart != 0) return cmpStart;
      return a.id.compareTo(b.id);
    });

    return (
      upcoming: List<PlannedTrip>.unmodifiable(upcoming),
      past: List<PlannedTrip>.unmodifiable(past),
    );
  }
}

List<PlannedTrip> _upsertTripList(
  List<PlannedTrip> existing,
  PlannedTrip item,
) {
  final out = <PlannedTrip>[];
  var replaced = false;
  for (final trip in existing) {
    if (trip.id == item.id) {
      out.add(item);
      replaced = true;
    } else {
      out.add(trip);
    }
  }
  if (!replaced) {
    out.add(item);
  }
  return List<PlannedTrip>.unmodifiable(out);
}
