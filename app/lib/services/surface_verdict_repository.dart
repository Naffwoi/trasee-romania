import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/surface_verdict.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/services/outbox/live_outbox.dart'
    show isOfflineEditConnectionError;
import 'package:hiiko/services/trail_live_service.dart'
    show LiveDeviceTokenStore;
import 'package:hiiko/util/io/atomic_write.dart';

/// Injectable directory provider for [SurfaceVerdictRepository] (defaults to
/// `getApplicationSupportDirectory`, guarded for web/headless tests).
final surfaceVerdictDirectoryProvider =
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
final surfaceVerdictDeviceTokenProvider = Provider<Future<String> Function()>(
  (ref) => LiveDeviceTokenStore.getOrCreateToken,
);

/// Riverpod 3 provider exposing [SurfaceVerdictRepository] and auto-flushing
/// pending offline surface votes when connectivity recovers.
final surfaceVerdictRepositoryProvider = Provider<SurfaceVerdictRepository>((
  ref,
) {
  final dio = ref.watch(apiProvider);
  final directoryProvider = ref.watch(surfaceVerdictDirectoryProvider);
  final tokenLoader = ref.watch(surfaceVerdictDeviceTokenProvider);
  final repo = SurfaceVerdictRepository(
    dio: dio,
    directoryProvider: directoryProvider,
    tokenLoader: tokenLoader,
  );
  ref.listen<bool>(onlineStatusProvider, (prev, next) {
    if (prev == false && next == true) {
      unawaited(repo.flushPending());
    }
  });
  return repo;
});

/// Fetches the fused [TrailRideVerdict] for [trailId], with atomic disk cache
/// fallback when offline.
final trailRideVerdictProvider = FutureProvider.autoDispose
    .family<TrailRideVerdict?, String>((ref, trailId) async {
      if (!isLiveSummaryTrailId(trailId)) return null;
      final repo = ref.watch(surfaceVerdictRepositoryProvider);
      return repo.fetchVerdict(trailId);
    });

/// Single queued surface firmness vote persisted in `surface_verdict_outbox.json`.
@immutable
class PendingSurfaceVote {
  const PendingSurfaceVote({
    required this.id,
    required this.trailId,
    required this.firmness,
    this.snowDepthCm,
    required this.cramponsNeeded,
    required this.createdAt,
  });

  final String id;
  final String trailId;
  final SurfaceFirmness firmness;
  final double? snowDepthCm;
  final bool cramponsNeeded;
  final DateTime createdAt;

  Map<String, dynamic> toRequestPayload() {
    return <String, dynamic>{
      'firmness': firmness.wireValue,
      'snowDepthCm': ?snowDepthCm,
      'cramponsNeeded': cramponsNeeded,
    };
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'trailId': trailId,
      'firmness': firmness.wireValue,
      'snowDepthCm': ?snowDepthCm,
      'cramponsNeeded': cramponsNeeded,
      'createdAt': createdAt.toUtc().toIso8601String(),
    };
  }

  static PendingSurfaceVote? tryFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final trailId = json['trailId']?.toString().trim() ?? '';
    final firmness = SurfaceFirmness.tryFromWire(json['firmness']);
    final createdAt = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    if (id.isEmpty ||
        trailId.isEmpty ||
        firmness == null ||
        createdAt == null) {
      return null;
    }
    final rawDepth = json['snowDepthCm'];
    double? depth;
    if (rawDepth is num && rawDepth.isFinite && rawDepth >= 0) {
      depth = rawDepth.toDouble();
    }
    return PendingSurfaceVote(
      id: id,
      trailId: trailId,
      firmness: firmness,
      snowDepthCm: depth,
      cramponsNeeded: json['cramponsNeeded'] == true,
      createdAt: createdAt.toUtc(),
    );
  }
}

/// Offline-first repository for trail surface firmness verdicts & votes (`K2-1`).
class SurfaceVerdictRepository {
  SurfaceVerdictRepository({
    required this._dio,
    Future<Directory?> Function()? directoryProvider,
    Future<String> Function()? tokenLoader,
    DateTime Function()? clock,
    this.maxCachedTrails = defaultMaxCachedTrails,
  }) : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider,
       _tokenLoader = tokenLoader ?? LiveDeviceTokenStore.getOrCreateToken,
       _clock = clock ?? DateTime.now;

  static const String cacheDirName = 'surface_verdict_cache';
  static const String outboxFileName = 'surface_verdict_outbox.json';
  static const int defaultMaxCachedTrails = 100;

  final Dio _dio;
  final Future<Directory?> Function() _directoryProvider;
  final Future<String> Function() _tokenLoader;
  final DateTime Function() _clock;
  final int maxCachedTrails;

  Future<void> _diskQueue = Future<void>.value();
  Future<int>? _inFlightFlush;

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

  static String _sanitizeIdForFile(String trailId) {
    final cleaned = trailId.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  static String _mintPendingId() {
    final rng = math.Random.secure();
    final sb = StringBuffer('sv-');
    for (var i = 0; i < 12; i++) {
      sb.write(rng.nextInt(16).toRadixString(16));
    }
    return sb.toString();
  }

  Future<File?> _cacheFileForTrail(String trailId) async {
    final base = await _directoryProvider();
    if (base == null) return null;
    return File(
      p.join(base.path, cacheDirName, '${_sanitizeIdForFile(trailId)}.json'),
    );
  }

  Future<File?> _outboxFile() async {
    final base = await _directoryProvider();
    if (base == null) return null;
    return File(p.join(base.path, outboxFileName));
  }

  Future<TrailRideVerdict?> _readCacheUnlocked(String trailId) async {
    final file = await _cacheFileForTrail(trailId);
    if (file == null || !await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) {
        return TrailRideVerdict.fromJson(
          Map<String, dynamic>.from(decoded),
          fromCache: true,
        );
      }
    } catch (_) {}
    return null;
  }

  Future<void> _writeCache(TrailRideVerdict verdict) => _serialized(() async {
    final file = await _cacheFileForTrail(verdict.trailId);
    if (file == null) return;
    try {
      await atomicWriteString(file, jsonEncode(verdict.toJson()));
      await _pruneCacheIfNeeded(file.parent);
    } catch (e) {
      debugPrint('SurfaceVerdictRepository: cache write failed — $e');
    }
  });

  Future<void> _pruneCacheIfNeeded(Directory cacheDir) async {
    if (maxCachedTrails <= 0 || !await cacheDir.exists()) return;
    try {
      final files = <File>[];
      await for (final entity in cacheDir.list()) {
        if (entity is File && entity.path.endsWith('.json')) {
          files.add(entity);
        }
      }
      if (files.length <= maxCachedTrails) return;

      final entries = await Future.wait(
        files.map((f) async {
          try {
            final stat = await f.stat();
            return (file: f, modified: stat.modified);
          } catch (_) {
            return (file: f, modified: DateTime.fromMillisecondsSinceEpoch(0));
          }
        }),
      );
      entries.sort((a, b) => a.modified.compareTo(b.modified));
      final excess = entries.length - maxCachedTrails;
      for (var i = 0; i < excess; i++) {
        try {
          await entries[i].file.delete();
        } catch (_) {}
      }
    } catch (_) {}
  }

  Future<List<PendingSurfaceVote>> _readOutboxUnlocked() async {
    final file = await _outboxFile();
    if (file == null || !await file.exists()) {
      return <PendingSurfaceVote>[];
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return <PendingSurfaceVote>[];
      final rawItems = decoded['items'];
      if (rawItems is! List) return <PendingSurfaceVote>[];
      return <PendingSurfaceVote>[
        for (final entry in rawItems)
          if (entry is Map)
            ?PendingSurfaceVote.tryFromJson(Map<String, dynamic>.from(entry)),
      ];
    } catch (_) {
      return <PendingSurfaceVote>[];
    }
  }

  Future<void> _writeOutboxUnlocked(List<PendingSurfaceVote> items) async {
    final file = await _outboxFile();
    if (file == null) return;
    try {
      await atomicWriteString(
        file,
        jsonEncode(<String, dynamic>{
          'version': 1,
          'items': [for (final item in items) item.toJson()],
        }),
      );
    } catch (e) {
      debugPrint('SurfaceVerdictRepository: outbox write failed — $e');
    }
  }

  Future<List<PendingSurfaceVote>> loadPendingVotes() =>
      _serialized(_readOutboxUnlocked);

  Future<void> _enqueuePending(PendingSurfaceVote vote) =>
      _serialized(() async {
        final items = await _readOutboxUnlocked();
        items.add(vote);
        await _writeOutboxUnlocked(items);
      });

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

  static bool _shouldQueueOfflineError(Object error) {
    if (isOfflineEditConnectionError(error)) return true;
    if (error is DioException) {
      final status = error.response?.statusCode;
      if (status == null) return true;
      return status >= 500;
    }
    return false;
  }

  /// Fetches the fused surface verdict for [trailId], caching atomically on
  /// success and falling back to disk cache when offline.
  Future<TrailRideVerdict?> fetchVerdict(
    String trailId, {
    double? lat,
    double? lon,
    double? maxEle,
    DateTime? arriveAt,
  }) async {
    final cleanId = trailId.trim();
    if (cleanId.isEmpty) return null;

    final query = <String, dynamic>{
      'lat': ?lat,
      'lon': ?lon,
      'maxEle': ?maxEle,
      if (arriveAt != null) 'arriveAt': arriveAt.toUtc().toIso8601String(),
    };

    try {
      final options = await _authHeaders();
      final res = await _dio.get<Object?>(
        _livePath('/trail/${Uri.encodeComponent(cleanId)}/ride-verdict'),
        queryParameters: query.isEmpty ? null : query,
        options: options,
      );
      final body = _asMap(res.data);
      final verdict = TrailRideVerdict.fromJson(body);
      await _writeCache(verdict);
      return verdict;
    } catch (_) {
      final cached = await _serialized(() => _readCacheUnlocked(cleanId));
      final pending = await loadPendingVotes();
      final pendingForTrail = pending
          .where((v) => v.trailId == cleanId)
          .toList(growable: false);
      if (pendingForTrail.isEmpty) {
        return cached;
      }
      final latest = pendingForTrail.last;
      return _buildOptimisticVerdict(
        cleanId,
        latest.firmness,
        latest.snowDepthCm,
        latest.cramponsNeeded,
        latest.createdAt,
        cached: cached,
        fromCache: true,
      );
    }
  }

  /// Submits a community surface firmness vote for [trailId]. Queues atomically
  /// in `surface_verdict_outbox.json` on offline/transient failures and returns
  /// an optimistic [TrailRideVerdict] marked `isPendingSync = true`.
  Future<TrailRideVerdict> submitVote(
    String trailId, {
    required SurfaceFirmness firmness,
    double? snowDepthCm,
    bool cramponsNeeded = false,
  }) async {
    final cleanId = trailId.trim();
    if (cleanId.isEmpty) {
      throw ArgumentError.value(trailId, 'trailId', 'must not be empty');
    }
    if (snowDepthCm != null && (!snowDepthCm.isFinite || snowDepthCm < 0)) {
      throw ArgumentError.value(
        snowDepthCm,
        'snowDepthCm',
        'must be a non-negative finite number',
      );
    }

    final payload = <String, dynamic>{
      'firmness': firmness.wireValue,
      'snowDepthCm': ?snowDepthCm,
      'cramponsNeeded': cramponsNeeded,
    };

    try {
      final options = await _authHeaders();
      final res = await _dio.post<Object?>(
        _livePath('/trail/${Uri.encodeComponent(cleanId)}/ride-verdict'),
        data: payload,
        options: options,
      );
      final body = _asMap(res.data);
      final verdict = TrailRideVerdict.fromJson(body);
      await _writeCache(verdict);
      return verdict;
    } catch (e) {
      if (!_shouldQueueOfflineError(e)) rethrow;
      final now = _clock().toUtc();
      await _enqueuePending(
        PendingSurfaceVote(
          id: _mintPendingId(),
          trailId: cleanId,
          firmness: firmness,
          snowDepthCm: snowDepthCm,
          cramponsNeeded: cramponsNeeded,
          createdAt: now,
        ),
      );
      final cached = await _serialized(() => _readCacheUnlocked(cleanId));
      final optimistic = _buildOptimisticVerdict(
        cleanId,
        firmness,
        snowDepthCm,
        cramponsNeeded,
        now,
        cached: cached,
        fromCache: false,
      );
      await _writeCache(optimistic);
      return optimistic;
    }
  }

  /// Flushes queued offline surface votes strictly in FIFO order when online.
  Future<int> flushPending() {
    final existing = _inFlightFlush;
    if (existing != null) return existing;
    final future = _runFlushPending().whenComplete(() {
      _inFlightFlush = null;
    });
    _inFlightFlush = future;
    return future;
  }

  Future<int> _runFlushPending() async {
    final queue = await loadPendingVotes();
    if (queue.isEmpty) return 0;

    final removedIds = <String>{};
    var flushedCount = 0;

    for (final item in queue) {
      try {
        final options = await _authHeaders();
        final res = await _dio.post<Object?>(
          _livePath(
            '/trail/${Uri.encodeComponent(item.trailId)}/ride-verdict',
          ),
          data: item.toRequestPayload(),
          options: options,
        );
        final body = _asMap(res.data);
        if (body.isNotEmpty) {
          final verdict = TrailRideVerdict.fromJson(body);
          await _writeCache(verdict);
        }
        removedIds.add(item.id);
        flushedCount++;
      } catch (e) {
        if (_shouldQueueOfflineError(e)) {
          break;
        }
        // Permanent 4xx rejection: drop malformed vote so queue cannot stall.
        removedIds.add(item.id);
      }
    }

    if (removedIds.isNotEmpty) {
      await _serialized(() async {
        final latest = await _readOutboxUnlocked();
        final remaining = <PendingSurfaceVote>[
          for (final item in latest)
            if (!removedIds.contains(item.id)) item,
        ];
        await _writeOutboxUnlocked(remaining);
      });
    }

    return flushedCount;
  }

  TrailRideVerdict _buildOptimisticVerdict(
    String trailId,
    SurfaceFirmness firmness,
    double? snowDepthCm,
    bool cramponsNeeded,
    DateTime now, {
    TrailRideVerdict? cached,
    required bool fromCache,
  }) {
    return TrailRideVerdict(
      trailId: trailId,
      firmness: firmness,
      firmnessScores:
          cached?.firmnessScores.isNotEmpty == true
              ? cached!.firmnessScores
              : <SurfaceFirmness, double>{firmness: 1.0},
      recentVotesCount: (cached?.recentVotesCount ?? 0) + 1,
      isWeatherEstimated: false,
      cramponsRecommended: cramponsNeeded || firmness == SurfaceFirmness.icy,
      windHoldRisk: cached?.windHoldRisk ?? false,
      snowDepthCm: snowDepthCm ?? cached?.snowDepthCm ?? 0.0,
      updatedAt: now,
      fromCache: fromCache,
      isPendingSync: true,
    );
  }
}
