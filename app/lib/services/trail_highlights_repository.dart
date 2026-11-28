import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart'
    show isLiveSummaryTrailId;
import 'package:hiiko/services/outbox/live_outbox.dart'
    show isOfflineEditConnectionError;
import 'package:hiiko/services/trail_live_service.dart'
    show LiveDeviceTokenStore;
import 'package:hiiko/util/io/atomic_write.dart';

/// Injectable directory provider for [TrailHighlightsRepository] (defaults to
/// `getApplicationSupportDirectory`, guarded for web/headless tests).
final highlightsDirectoryProvider = Provider<Future<Directory?> Function()>(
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
final highlightsDeviceTokenProvider = Provider<Future<String> Function()>(
  (ref) => LiveDeviceTokenStore.getOrCreateToken,
);

/// Riverpod 3 provider exposing [TrailHighlightsRepository] and auto-flushing
/// pending offline submissions when connectivity recovers.
final trailHighlightsRepositoryProvider = Provider<TrailHighlightsRepository>((
  ref,
) {
  final dio = ref.watch(apiProvider);
  final directoryProvider = ref.watch(highlightsDirectoryProvider);
  final tokenLoader = ref.watch(highlightsDeviceTokenProvider);
  final repo = TrailHighlightsRepository(
    dio: dio,
    directoryProvider: directoryProvider,
    tokenLoader: tokenLoader,
  );
  ref.listen<bool>(onlineStatusProvider, (prev, next) {
    if (prev == false && next == true) {
      unawaited(repo.syncPending());
    }
  });
  return repo;
});

/// Fetches community highlights & tips for [trailId], with atomic disk cache
/// fallback and pending offline submissions merged.
final trailHighlightsProvider = FutureProvider.autoDispose
    .family<TrailHighlightsResponse, String>((ref, trailId) async {
      if (!isLiveSummaryTrailId(trailId)) {
        return TrailHighlightsResponse(
          trailId: trailId,
          highlights: const [],
          trailViewCount: 0,
        );
      }
      final repo = ref.watch(trailHighlightsRepositoryProvider);
      return repo.fetchHighlights(trailId);
    });

/// Request key for [trailViewPhotosProvider].
typedef TrailViewRequest = ({String trailId, TrailSeasonFilter season});

/// Fetches seasonal Trail View photos for [req], with offline cache fallback.
final trailViewPhotosProvider = FutureProvider.autoDispose
    .family<List<TrailViewPhoto>, TrailViewRequest>((ref, req) async {
      if (!isLiveSummaryTrailId(req.trailId)) {
        return const <TrailViewPhoto>[];
      }
      final repo = ref.watch(trailHighlightsRepositoryProvider);
      return repo.fetchTrailView(req.trailId, season: req.season);
    });

/// Kind of offline queued action persisted in `highlights_pending_outbox.json`.
enum PendingHighlightActionKind {
  createHighlight,
  addTip,
  uploadPhoto,
  vote;

  String get wireValue => switch (this) {
    PendingHighlightActionKind.createHighlight => 'create_highlight',
    PendingHighlightActionKind.addTip => 'add_tip',
    PendingHighlightActionKind.uploadPhoto => 'upload_photo',
    PendingHighlightActionKind.vote => 'vote',
  };

  static PendingHighlightActionKind? fromWire(Object? raw) {
    return switch (raw?.toString()) {
      'create_highlight' => PendingHighlightActionKind.createHighlight,
      'add_tip' => PendingHighlightActionKind.addTip,
      'upload_photo' => PendingHighlightActionKind.uploadPhoto,
      'vote' => PendingHighlightActionKind.vote,
      _ => null,
    };
  }
}

/// Single entry in the dedicated atomic FIFO outbox
/// (`highlights_pending_outbox.json`).
class PendingHighlightAction {
  const PendingHighlightAction({
    required this.id,
    required this.kind,
    required this.trailId,
    required this.payload,
    required this.createdAt,
    this.localPhotoPath,
  });

  final String id;
  final PendingHighlightActionKind kind;
  final String trailId;
  final Map<String, dynamic> payload;
  final DateTime createdAt;
  final String? localPhotoPath;

  PendingHighlightAction copyWith({
    Map<String, dynamic>? payload,
    String? localPhotoPath,
  }) {
    return PendingHighlightAction(
      id: id,
      kind: kind,
      trailId: trailId,
      payload: payload ?? this.payload,
      createdAt: createdAt,
      localPhotoPath: localPhotoPath ?? this.localPhotoPath,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'kind': kind.wireValue,
      'trailId': trailId,
      'payload': payload,
      'createdAt': createdAt.toUtc().toIso8601String(),
      if (localPhotoPath != null && localPhotoPath!.isNotEmpty)
        'localPhotoPath': localPhotoPath,
    };
  }

  static PendingHighlightAction? tryFromJson(Map<String, dynamic> json) {
    final id = json['id']?.toString().trim() ?? '';
    final kind = PendingHighlightActionKind.fromWire(json['kind']);
    final rawPayload = json['payload'];
    final createdAt = DateTime.tryParse(json['createdAt']?.toString() ?? '');
    if (id.isEmpty ||
        kind == null ||
        rawPayload is! Map ||
        createdAt == null) {
      return null;
    }
    return PendingHighlightAction(
      id: id,
      kind: kind,
      trailId: json['trailId']?.toString().trim() ?? '',
      payload: Map<String, dynamic>.from(rawPayload),
      createdAt: createdAt.toUtc(),
      localPhotoPath: json['localPhotoPath']?.toString(),
    );
  }
}

/// Offline-first repository for Trail Highlights, tips, Trail View seasonal
/// photos, and community votes (`CJ-8`, `DJ-10`).
class TrailHighlightsRepository {
  TrailHighlightsRepository({
    required this._dio,
    Future<Directory?> Function()? directoryProvider,
    Future<String> Function()? tokenLoader,
    DateTime Function()? clock,
    this.maxCachedTrails = defaultMaxCachedTrails,
  }) : _directoryProvider = directoryProvider ?? _defaultDirectoryProvider,
       _tokenLoader = tokenLoader ?? LiveDeviceTokenStore.getOrCreateToken,
       _clock = clock ?? DateTime.now;

  static const String cacheDirName = 'highlights_cache';
  static const String pendingPhotosDirName = 'pending_photos';
  static const String outboxFileName = 'highlights_pending_outbox.json';
  static const int defaultMaxCachedTrails = 100;

  final Dio _dio;
  final Future<Directory?> Function() _directoryProvider;
  final Future<String> Function() _tokenLoader;
  final DateTime Function() _clock;
  final int maxCachedTrails;

  Future<void> _diskQueue = Future<void>.value();
  Future<int>? _inFlightSync;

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

  Future<Options> _authHeaders({String? contentType}) async {
    String token = '';
    try {
      token = await _tokenLoader();
    } catch (_) {}
    return Options(
      headers: <String, dynamic>{
        if (token.isNotEmpty) 'X-Device-Token': token,
      },
      contentType: contentType,
    );
  }

  static String _sanitizeIdForFile(String trailId) {
    final cleaned = trailId.trim().replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    return cleaned.isEmpty ? 'unknown' : cleaned;
  }

  static String _mintPendingId(String prefix) {
    final rng = math.Random.secure();
    final sb = StringBuffer(prefix);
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

  static Future<void> _atomicWriteJson(File file, Object jsonValue) =>
      atomicWriteString(file, jsonEncode(jsonValue));

  static Future<void> _atomicWriteBytes(File file, Uint8List bytes) =>
      atomicWriteBytes(file, bytes);

  Future<Map<String, dynamic>?> _readTrailCacheMap(String trailId) async {
    final file = await _cacheFileForTrail(trailId);
    if (file == null || !await file.exists()) return null;
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return null;
  }

  Future<void> _writeTrailCache(
    String trailId, {
    List<TrailHighlight>? highlights,
    int? trailViewCount,
    List<TrailViewPhoto>? photos,
  }) => _serialized(() async {
    final file = await _cacheFileForTrail(trailId);
    if (file == null) return;
    Map<String, dynamic> existing = const <String, dynamic>{};
    if (await file.exists()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is Map) existing = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    }
    final next = <String, dynamic>{
      'trailId': trailId,
      'trailViewCount': trailViewCount ?? existing['trailViewCount'] ?? 0,
      'highlights': highlights != null
          ? [for (final h in highlights) h.toJson()]
          : (existing['highlights'] ?? const <Object?>[]),
      'photos': photos != null
          ? [for (final photo in photos) photo.toJson()]
          : (existing['photos'] ?? const <Object?>[]),
      'updatedAt': _clock().toUtc().toIso8601String(),
    };
    try {
      await _atomicWriteJson(file, next);
      await _pruneTrailCacheIfNeeded(file.parent);
    } catch (e) {
      debugPrint('TrailHighlightsRepository: cache write failed — $e');
    }
  });

  Future<void> _pruneTrailCacheIfNeeded(Directory cacheDir) async {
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

  Future<List<PendingHighlightAction>> _readOutboxUnlocked() async {
    final file = await _outboxFile();
    if (file == null || !await file.exists()) {
      return <PendingHighlightAction>[];
    }
    try {
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map) return <PendingHighlightAction>[];
      final rawItems = decoded['items'];
      if (rawItems is! List) return <PendingHighlightAction>[];
      return <PendingHighlightAction>[
        for (final entry in rawItems)
          if (entry is Map)
            ?PendingHighlightAction.tryFromJson(
              Map<String, dynamic>.from(entry),
            ),
      ];
    } catch (_) {
      return <PendingHighlightAction>[];
    }
  }

  Future<void> _writeOutboxUnlocked(List<PendingHighlightAction> items) async {
    final file = await _outboxFile();
    if (file == null) return;
    try {
      await _atomicWriteJson(file, <String, dynamic>{
        'version': 1,
        'items': [for (final item in items) item.toJson()],
      });
    } catch (e) {
      debugPrint('TrailHighlightsRepository: outbox write failed — $e');
    }
  }

  Future<List<PendingHighlightAction>> loadPendingActions() =>
      _serialized(_readOutboxUnlocked);

  Future<void> _enqueuePending(PendingHighlightAction action) =>
      _serialized(() async {
        final items = await _readOutboxUnlocked();
        items.add(action);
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

  /// Fetches highlights & top tips for [trailId], caching atomically on
  /// success and falling back to the local cache + pending FIFO outbox when
  /// offline.
  Future<TrailHighlightsResponse> fetchHighlights(String trailId) async {
    final cleanId = trailId.trim();
    if (cleanId.isEmpty) {
      return const TrailHighlightsResponse(
        trailId: '',
        highlights: [],
        trailViewCount: 0,
      );
    }

    List<TrailHighlight> baseHighlights = const [];
    int viewCount = 0;
    bool fromCache = false;

    try {
      final options = await _authHeaders();
      final res = await _dio.get<Object?>(
        _livePath('/trail/${Uri.encodeComponent(cleanId)}/highlights'),
        options: options,
      );
      final body = _asMap(res.data);
      final rawList = body['highlights'];
      baseHighlights = <TrailHighlight>[
        if (rawList is List)
          for (final item in rawList)
            if (item is Map)
              TrailHighlight.fromJson(Map<String, dynamic>.from(item)),
      ];
      final rawCount = body['trailViewCount'];
      viewCount = rawCount is num ? rawCount.round() : 0;
      await _writeTrailCache(
        cleanId,
        highlights: baseHighlights,
        trailViewCount: viewCount,
      );
    } catch (_) {
      fromCache = true;
      final cached = await _serialized(() => _readTrailCacheMap(cleanId));
      if (cached != null) {
        final rawList = cached['highlights'];
        baseHighlights = <TrailHighlight>[
          if (rawList is List)
            for (final item in rawList)
              if (item is Map)
                TrailHighlight.fromJson(Map<String, dynamic>.from(item)),
        ];
        final rawCount = cached['trailViewCount'];
        viewCount = rawCount is num ? rawCount.round() : 0;
      }
    }

    final pending = await loadPendingActions();
    final merged = _mergePendingIntoHighlights(cleanId, baseHighlights, pending);
    return TrailHighlightsResponse(
      trailId: cleanId,
      highlights: merged,
      trailViewCount: viewCount,
      fromCache: fromCache,
    );
  }

  /// Fetches seasonal Trail View photos for [trailId], updating disk cache and
  /// falling back offline to cached + pending photos matching [season].
  Future<List<TrailViewPhoto>> fetchTrailView(
    String trailId, {
    TrailSeasonFilter season = TrailSeasonFilter.all,
  }) async {
    final cleanId = trailId.trim();
    if (cleanId.isEmpty) return const <TrailViewPhoto>[];

    List<TrailViewPhoto> basePhotos = const [];
    try {
      final options = await _authHeaders();
      final res = await _dio.get<Object?>(
        _livePath('/trail/${Uri.encodeComponent(cleanId)}/trail-view'),
        queryParameters: <String, dynamic>{'season': season.wireValue},
        options: options,
      );
      final body = _asMap(res.data);
      final rawPhotos = body['photos'];
      final parsed = <TrailViewPhoto>[
        if (rawPhotos is List)
          for (final entry in rawPhotos)
            if (entry is Map)
              TrailViewPhoto.fromJson(
                Map<String, dynamic>.from(entry),
              ).withResolvedPhotoUrls(_dio.options.baseUrl),
      ];
      basePhotos = parsed;
      if (season == TrailSeasonFilter.all) {
        await _writeTrailCache(
          cleanId,
          photos: parsed,
          trailViewCount: parsed.length,
        );
      } else {
        await _mergeFilteredPhotosIntoCache(cleanId, parsed);
      }
    } catch (_) {
      final cached = await _serialized(() => _readTrailCacheMap(cleanId));
      if (cached != null) {
        final rawPhotos = cached['photos'];
        basePhotos = <TrailViewPhoto>[
          if (rawPhotos is List)
            for (final entry in rawPhotos)
              if (entry is Map)
                TrailViewPhoto.fromJson(
                  Map<String, dynamic>.from(entry),
                ).withResolvedPhotoUrls(_dio.options.baseUrl),
        ];
      }
    }

    final pending = await loadPendingActions();
    final merged = _mergePendingIntoPhotos(cleanId, basePhotos, pending)
        .where((p) => season.matchesMonth(p.capturedMonth))
        .toList(growable: false)
      ..sort((a, b) {
        final alongCmp = a.alongTrackM.compareTo(b.alongTrackM);
        if (alongCmp != 0) return alongCmp;
        return b.upvotes.compareTo(a.upvotes);
      });
    return List<TrailViewPhoto>.unmodifiable(merged);
  }

  Future<void> _mergeFilteredPhotosIntoCache(
    String trailId,
    List<TrailViewPhoto> incoming,
  ) async {
    if (incoming.isEmpty) return;
    final cached = await _serialized(() => _readTrailCacheMap(trailId));
    final byId = <String, TrailViewPhoto>{};
    if (cached != null && cached['photos'] is List) {
      for (final entry in cached['photos'] as List) {
        if (entry is Map) {
          final photo = TrailViewPhoto.fromJson(
            Map<String, dynamic>.from(entry),
          );
          if (photo.id.isNotEmpty) byId[photo.id] = photo;
        }
      }
    }
    for (final p in incoming) {
      if (p.id.isNotEmpty) byId[p.id] = p;
    }
    await _writeTrailCache(trailId, photos: byId.values.toList());
  }

  /// Creates a highlight (with optional tip). If offline/unreachable, queues in
  /// `highlights_pending_outbox.json` and returns an optimistic item marked
  /// `isPendingSync = true`.
  Future<TrailHighlight> addHighlight({
    required String trailId,
    TrailHighlightKind kind = TrailHighlightKind.point,
    required HighlightCategory category,
    required String title,
    String description = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    double? alongTrackStartM,
    double? alongTrackEndM,
    bool privateLandWarning = false,
    String? tip,
    TrailSeasonFilter seasonTag = TrailSeasonFilter.all,
  }) async {
    final trimmedTip = tip?.trim() ?? '';
    if (trimmedTip.isNotEmpty && !isValidHighlightTip(trimmedTip)) {
      throw ArgumentError(
        'Tip must be between $kMinHighlightTipWords words and '
        '$kMaxHighlightTipRunes characters.',
      );
    }

    final payload = <String, dynamic>{
      'kind': kind.wireValue,
      'category': category.wireValue,
      'title': title.trim(),
      'description': description.trim(),
      'lat': lat,
      'lon': lon,
      'ele': ele,
      'alongTrackStartM': ?alongTrackStartM,
      'alongTrackEndM': ?alongTrackEndM,
      'privateLandWarning': privateLandWarning,
      if (trimmedTip.isNotEmpty) ...{
        'tip': trimmedTip,
        'seasonTag': seasonTag.wireValue,
      },
    };

    try {
      final options = await _authHeaders();
      final res = await _dio.post<Object?>(
        _livePath('/trail/${Uri.encodeComponent(trailId)}/highlights'),
        data: payload,
        options: options,
      );
      final body = _asMap(res.data);
      final rawHl = body['highlight'];
      if (rawHl is Map) {
        final saved = TrailHighlight.fromJson(
          Map<String, dynamic>.from(rawHl),
        );
        await _appendHighlightToCache(trailId, saved);
        return saved;
      }
      throw const FormatException('Missing highlight in server response');
    } catch (e) {
      if (!_shouldQueueOfflineError(e)) rethrow;
      final tempId = _mintPendingId('pending-hl-');
      final now = _clock().toUtc();
      final tips = <TrailHighlightTip>[
        if (trimmedTip.isNotEmpty)
          TrailHighlightTip(
            id: _mintPendingId('pending-tip-'),
            highlightId: tempId,
            tip: trimmedTip,
            seasonTag: seasonTag,
            createdAt: now,
            isPendingSync: true,
          ),
      ];
      final optimistic = TrailHighlight(
        id: tempId,
        trailId: trailId,
        kind: kind,
        category: category,
        title: title.trim(),
        description: description.trim(),
        lat: lat,
        lon: lon,
        ele: ele,
        alongTrackStartM: alongTrackStartM ?? 0.0,
        alongTrackEndM: alongTrackEndM ?? alongTrackStartM ?? 0.0,
        privateLandWarning: privateLandWarning,
        tips: tips,
        createdAt: now,
        isPendingSync: true,
      );
      await _enqueuePending(
        PendingHighlightAction(
          id: _mintPendingId('op-'),
          kind: PendingHighlightActionKind.createHighlight,
          trailId: trailId,
          payload: <String, dynamic>{...payload, 'tempId': tempId},
          createdAt: now,
        ),
      );
      return optimistic;
    }
  }

  /// Adds a community tip (`>= 4` words) to [highlightId]. Queues offline when
  /// unreachable and returns an optimistic [TrailHighlightTip] with
  /// `isPendingSync = true`.
  Future<TrailHighlightTip> addTip({
    required String highlightId,
    required String trailId,
    required String tip,
    TrailSeasonFilter seasonTag = TrailSeasonFilter.all,
    double? lat,
    double? lon,
  }) async {
    final trimmed = tip.trim();
    if (!isValidHighlightTip(trimmed)) {
      throw ArgumentError(
        'Tip must contain at least $kMinHighlightTipWords words and at most '
        '$kMaxHighlightTipRunes characters.',
      );
    }

    final payload = <String, dynamic>{
      'tip': trimmed,
      'seasonTag': seasonTag.wireValue,
      'lat': ?lat,
      'lon': ?lon,
    };

    if (!highlightId.startsWith('pending-hl-')) {
      try {
        final options = await _authHeaders();
        final res = await _dio.post<Object?>(
          _livePath('/highlights/${Uri.encodeComponent(highlightId)}/tips'),
          data: payload,
          options: options,
        );
        final body = _asMap(res.data);
        final rawTip = body['tip'];
        if (rawTip is Map) {
          return TrailHighlightTip.fromJson(Map<String, dynamic>.from(rawTip));
        }
        throw const FormatException('Missing tip in server response');
      } catch (e) {
        if (!_shouldQueueOfflineError(e)) rethrow;
      }
    }

    final now = _clock().toUtc();
    final tempTipId = _mintPendingId('pending-tip-');
    final optimistic = TrailHighlightTip(
      id: tempTipId,
      highlightId: highlightId,
      tip: trimmed,
      seasonTag: seasonTag,
      createdAt: now,
      isPendingSync: true,
    );
    await _enqueuePending(
      PendingHighlightAction(
        id: _mintPendingId('op-'),
        kind: PendingHighlightActionKind.addTip,
        trailId: trailId,
        payload: <String, dynamic>{
          ...payload,
          'highlightId': highlightId,
          'tempId': tempTipId,
        },
        createdAt: now,
      ),
    );
    return optimistic;
  }

  /// Uploads a Trail View photo (JPEG/PNG/WebP). Queues bytes atomically offline
  /// when unreachable and returns an optimistic [TrailViewPhoto] with
  /// `isPendingSync = true`.
  Future<TrailViewPhoto> uploadTrailViewPhoto({
    required String trailId,
    String? highlightId,
    required Uint8List photoBytes,
    String fileName = 'trailview.jpg',
    String caption = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    double? alongTrackM,
    required int capturedMonth,
  }) async {
    final safeMonth = capturedMonth.clamp(1, 12);
    final payload = <String, dynamic>{
      if (highlightId != null && highlightId.isNotEmpty)
        'highlightId': highlightId,
      'caption': caption.trim(),
      'lat': lat,
      'lon': lon,
      'ele': ele,
      'alongTrackM': ?alongTrackM,
      'capturedMonth': safeMonth,
      'fileName': fileName,
    };

    try {
      final options = await _authHeaders(contentType: 'multipart/form-data');
      final form = FormData.fromMap(<String, dynamic>{
        'lat': lat.toString(),
        'lon': lon.toString(),
        'ele': ele.toString(),
        if (alongTrackM != null) 'alongTrackM': alongTrackM.toString(),
        'capturedMonth': safeMonth.toString(),
        'caption': caption.trim(),
        if (highlightId != null && highlightId.isNotEmpty)
          'highlightId': highlightId,
        'photo': MultipartFile.fromBytes(photoBytes, filename: fileName),
      });
      final res = await _dio.post<Object?>(
        _livePath('/trail/${Uri.encodeComponent(trailId)}/trail-view'),
        data: form,
        options: options,
      );
      final body = _asMap(res.data);
      final rawPhoto = body['photo'];
      if (rawPhoto is Map) {
        return TrailViewPhoto.fromJson(
          Map<String, dynamic>.from(rawPhoto),
        ).withResolvedPhotoUrls(_dio.options.baseUrl);
      }
      throw const FormatException('Missing photo in server response');
    } catch (e) {
      if (!_shouldQueueOfflineError(e)) rethrow;
      final now = _clock().toUtc();
      final tempPhotoId = _mintPendingId('pending-photo-');
      String? savedPath;
      final base = await _directoryProvider();
      if (base != null) {
        final ext = p.extension(fileName).isEmpty
            ? '.jpg'
            : p.extension(fileName);
        final file = File(
          p.join(base.path, cacheDirName, pendingPhotosDirName, '$tempPhotoId$ext'),
        );
        await _serialized(() => _atomicWriteBytes(file, photoBytes));
        savedPath = file.path;
      }

      await _enqueuePending(
        PendingHighlightAction(
          id: _mintPendingId('op-'),
          kind: PendingHighlightActionKind.uploadPhoto,
          trailId: trailId,
          payload: <String, dynamic>{...payload, 'tempId': tempPhotoId},
          createdAt: now,
          localPhotoPath: savedPath,
        ),
      );
      return TrailViewPhoto(
        id: tempPhotoId,
        trailId: trailId,
        highlightId: highlightId,
        caption: caption.trim(),
        lat: lat,
        lon: lon,
        ele: ele,
        alongTrackM: alongTrackM ?? 0.0,
        capturedMonth: safeMonth,
        season: TrailSeasonFilter.fromMonth(safeMonth),
        localFilePath: savedPath,
        createdAt: now,
        isPendingSync: true,
      );
    }
  }

  /// Submits an upvote (`'up'`) or moderation report (`'report'`) for a
  /// `'highlight'`, `'tip'`, or `'photo'`. Queues offline when unreachable.
  Future<HighlightVoteResult> vote({
    required String targetType,
    required String targetId,
    required String vote,
    String? reason,
    String trailId = '',
  }) async {
    final payload = <String, dynamic>{
      'targetType': targetType,
      'targetId': targetId,
      'vote': vote,
      if (reason != null && reason.trim().isNotEmpty) 'reason': reason.trim(),
    };

    if (!targetId.startsWith('pending-')) {
      try {
        final options = await _authHeaders();
        final res = await _dio.post<Object?>(
          _livePath('/highlights/vote'),
          data: payload,
          options: options,
        );
        final body = _asMap(res.data);
        return HighlightVoteResult.fromJson(body);
      } catch (e) {
        if (!_shouldQueueOfflineError(e)) rethrow;
      }
    }

    await _enqueuePending(
      PendingHighlightAction(
        id: _mintPendingId('op-'),
        kind: PendingHighlightActionKind.vote,
        trailId: trailId,
        payload: payload,
        createdAt: _clock().toUtc(),
      ),
    );
    return HighlightVoteResult(
      targetType: targetType,
      targetId: targetId,
      vote: vote,
      upvotes: vote == 'up' ? 1 : 0,
      reportCount: vote == 'report' ? 1 : 0,
      hidden: false,
      alreadyVoted: false,
      isPendingSync: true,
    );
  }

  /// Flushes queued offline submissions strictly in FIFO order, mapping any
  /// temporary highlight IDs to the server IDs minted earlier in the flush.
  Future<int> syncPending() {
    final existing = _inFlightSync;
    if (existing != null) return existing;
    final future = _runSyncPending().whenComplete(() {
      _inFlightSync = null;
    });
    _inFlightSync = future;
    return future;
  }

  Future<int> _runSyncPending() async {
    final queue = await loadPendingActions();
    if (queue.isEmpty) return 0;

    final idMap = <String, String>{};
    final removedIds = <String>{};
    var syncedCount = 0;

    for (var i = 0; i < queue.length; i++) {
      final item = _rewriteMappedIds(queue[i], idMap);
      try {
        await _dispatchPendingItem(item, idMap);
        syncedCount++;
        removedIds.add(item.id);
        if (item.localPhotoPath != null) {
          try {
            final f = File(item.localPhotoPath!);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      } catch (e) {
        if (_shouldQueueOfflineError(e)) {
          // Preserve strict FIFO ordering for this and all trailing items.
          break;
        }
        // Permanent 4xx rejection: drop malformed item so queue cannot stall.
        removedIds.add(item.id);
        if (item.localPhotoPath != null) {
          try {
            final f = File(item.localPhotoPath!);
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      }
    }

    if (removedIds.isNotEmpty || idMap.isNotEmpty) {
      await _serialized(() async {
        final latest = await _readOutboxUnlocked();
        final next = <PendingHighlightAction>[
          for (final item in latest)
            if (!removedIds.contains(item.id))
              _rewriteMappedIds(item, idMap),
        ];
        await _writeOutboxUnlocked(next);
      });
    }
    return syncedCount;
  }

  PendingHighlightAction _rewriteMappedIds(
    PendingHighlightAction action,
    Map<String, String> idMap,
  ) {
    if (idMap.isEmpty) return action;
    final payload = Map<String, dynamic>.from(action.payload);
    var changed = false;
    final hlId = payload['highlightId']?.toString();
    if (hlId != null && idMap.containsKey(hlId)) {
      payload['highlightId'] = idMap[hlId];
      changed = true;
    }
    final targetId = payload['targetId']?.toString();
    if (targetId != null && idMap.containsKey(targetId)) {
      payload['targetId'] = idMap[targetId];
      changed = true;
    }
    return changed ? action.copyWith(payload: payload) : action;
  }

  Future<void> _dispatchPendingItem(
    PendingHighlightAction item,
    Map<String, String> idMap,
  ) async {
    switch (item.kind) {
      case PendingHighlightActionKind.createHighlight:
        final options = await _authHeaders();
        final body = Map<String, dynamic>.from(item.payload);
        final tempId = body.remove('tempId')?.toString();
        final res = await _dio.post<Object?>(
          _livePath('/trail/${Uri.encodeComponent(item.trailId)}/highlights'),
          data: body,
          options: options,
        );
        final map = _asMap(res.data);
        final rawHl = map['highlight'];
        if (rawHl is Map && tempId != null && tempId.isNotEmpty) {
          final serverId = rawHl['id']?.toString() ?? '';
          if (serverId.isNotEmpty) idMap[tempId] = serverId;
        }
      case PendingHighlightActionKind.addTip:
        final options = await _authHeaders();
        final body = Map<String, dynamic>.from(item.payload);
        final tempId = body.remove('tempId')?.toString();
        final highlightId = body.remove('highlightId')?.toString() ?? '';
        final res = await _dio.post<Object?>(
          _livePath('/highlights/${Uri.encodeComponent(highlightId)}/tips'),
          data: body,
          options: options,
        );
        final map = _asMap(res.data);
        final rawTip = map['tip'];
        if (rawTip is Map && tempId != null && tempId.isNotEmpty) {
          final serverId = rawTip['id']?.toString() ?? '';
          if (serverId.isNotEmpty) idMap[tempId] = serverId;
        }
      case PendingHighlightActionKind.uploadPhoto:
        final photoPath = item.localPhotoPath;
        if (photoPath == null || !await File(photoPath).exists()) {
          throw StateError('Missing queued photo file');
        }
        final bytes = await File(photoPath).readAsBytes();
        final p = item.payload;
        final options = await _authHeaders(contentType: 'multipart/form-data');
        final form = FormData.fromMap(<String, dynamic>{
          'lat': (p['lat'] ?? 0).toString(),
          'lon': (p['lon'] ?? 0).toString(),
          'ele': (p['ele'] ?? 0).toString(),
          if (p['alongTrackM'] != null)
            'alongTrackM': p['alongTrackM'].toString(),
          'capturedMonth': (p['capturedMonth'] ?? 1).toString(),
          'caption': (p['caption'] ?? '').toString(),
          if (p['highlightId'] != null)
            'highlightId': p['highlightId'].toString(),
          'photo': MultipartFile.fromBytes(
            bytes,
            filename: (p['fileName'] ?? 'trailview.jpg').toString(),
          ),
        });
        await _dio.post<Object?>(
          _livePath('/trail/${Uri.encodeComponent(item.trailId)}/trail-view'),
          data: form,
          options: options,
        );
      case PendingHighlightActionKind.vote:
        final options = await _authHeaders();
        await _dio.post<Object?>(
          _livePath('/highlights/vote'),
          data: item.payload,
          options: options,
        );
    }
  }

  Future<void> _appendHighlightToCache(
    String trailId,
    TrailHighlight saved,
  ) async {
    final cached = await _serialized(() => _readTrailCacheMap(trailId));
    final list = <TrailHighlight>[
      if (cached != null && cached['highlights'] is List)
        for (final entry in cached['highlights'] as List)
          if (entry is Map)
            TrailHighlight.fromJson(Map<String, dynamic>.from(entry)),
    ];
    list.removeWhere((h) => h.id == saved.id);
    list.insert(0, saved);
    await _writeTrailCache(trailId, highlights: list);
  }

  /// Reads all cached highlights & Trail View photos on disk that fall inside
  /// the bounding box (`RoutePlannerScreen` offline-first overlay).
  Future<({List<TrailHighlight> highlights, List<TrailViewPhoto> photos})>
  loadCachedInBounds({
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
  }) async {
    final base = await _directoryProvider();
    if (base == null) {
      return (
        highlights: const <TrailHighlight>[],
        photos: const <TrailViewPhoto>[],
      );
    }
    final dir = Directory(p.join(base.path, cacheDirName));
    if (!await dir.exists()) {
      return (
        highlights: const <TrailHighlight>[],
        photos: const <TrailViewPhoto>[],
      );
    }

    final highlights = <TrailHighlight>[];
    final photos = <TrailViewPhoto>[];
    bool inBox(double lat, double lon) =>
        lat >= minLat && lat <= maxLat && lon >= minLon && lon <= maxLon;

    final files = <File>[];
    await for (final entity in dir.list()) {
      if (entity is File && entity.path.endsWith('.json')) {
        files.add(entity);
      }
    }

    final decodedResults = await Future.wait(
      files.map((file) async {
        try {
          final decoded = jsonDecode(await file.readAsString());
          return decoded is Map ? decoded : null;
        } catch (_) {
          return null;
        }
      }),
    );

    for (final decoded in decodedResults) {
      if (decoded == null) continue;
      try {
        final rawHl = decoded['highlights'];
        if (rawHl is List) {
          for (final item in rawHl) {
            if (item is Map) {
              final hl = TrailHighlight.fromJson(
                Map<String, dynamic>.from(item),
              );
              if (inBox(hl.lat, hl.lon)) highlights.add(hl);
            }
          }
        }
        final rawPhotos = decoded['photos'];
        if (rawPhotos is List) {
          for (final item in rawPhotos) {
            if (item is Map) {
              final ph = TrailViewPhoto.fromJson(
                Map<String, dynamic>.from(item),
              ).withResolvedPhotoUrls(_dio.options.baseUrl);
              if (inBox(ph.lat, ph.lon)) photos.add(ph);
            }
          }
        }
      } catch (_) {}
    }

    return (highlights: highlights, photos: photos);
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

  List<TrailHighlight> _mergePendingIntoHighlights(
    String trailId,
    List<TrailHighlight> base,
    List<PendingHighlightAction> pending,
  ) {
    if (pending.isEmpty) return base;
    final list = <TrailHighlight>[...base];

    for (final op in pending) {
      if (op.trailId != trailId &&
          op.kind != PendingHighlightActionKind.vote) {
        continue;
      }
      switch (op.kind) {
        case PendingHighlightActionKind.createHighlight:
          final p = op.payload;
          final tempId = p['tempId']?.toString() ?? op.id;
          final tipText = p['tip']?.toString().trim() ?? '';
          final hl = TrailHighlight(
            id: tempId,
            trailId: trailId,
            kind: TrailHighlightKind.fromWire(p['kind']),
            category: HighlightCategory.fromWire(p['category']),
            title: p['title']?.toString() ?? '',
            description: p['description']?.toString() ?? '',
            lat: (p['lat'] as num?)?.toDouble() ?? 0.0,
            lon: (p['lon'] as num?)?.toDouble() ?? 0.0,
            ele: (p['ele'] as num?)?.toDouble() ?? 0.0,
            alongTrackStartM:
                (p['alongTrackStartM'] as num?)?.toDouble() ?? 0.0,
            alongTrackEndM:
                (p['alongTrackEndM'] as num?)?.toDouble() ??
                (p['alongTrackStartM'] as num?)?.toDouble() ??
                0.0,
            privateLandWarning: p['privateLandWarning'] == true,
            tips: tipText.isEmpty
                ? const []
                : [
                    TrailHighlightTip(
                      id: '${tempId}_tip',
                      highlightId: tempId,
                      tip: tipText,
                      seasonTag: TrailSeasonFilter.fromWire(p['seasonTag']),
                      createdAt: op.createdAt,
                      isPendingSync: true,
                    ),
                  ],
            createdAt: op.createdAt,
            isPendingSync: true,
          );
          list.insert(0, hl);
        case PendingHighlightActionKind.addTip:
          final p = op.payload;
          final hlId = p['highlightId']?.toString() ?? '';
          final idx = list.indexWhere((h) => h.id == hlId);
          if (idx >= 0) {
            final target = list[idx];
            final newTip = TrailHighlightTip(
              id: p['tempId']?.toString() ?? op.id,
              highlightId: hlId,
              tip: p['tip']?.toString() ?? '',
              seasonTag: TrailSeasonFilter.fromWire(p['seasonTag']),
              createdAt: op.createdAt,
              isPendingSync: true,
            );
            list[idx] = target.copyWith(
              tips: <TrailHighlightTip>[newTip, ...target.tips],
            );
          }
        case PendingHighlightActionKind.vote:
          final p = op.payload;
          final targetType = p['targetType']?.toString();
          final targetId = p['targetId']?.toString();
          final voteType = p['vote']?.toString();
          if (targetType == 'highlight' && voteType == 'up') {
            final idx = list.indexWhere((h) => h.id == targetId);
            if (idx >= 0) {
              list[idx] = list[idx].copyWith(upvotes: list[idx].upvotes + 1);
            }
          } else if (targetType == 'tip' && voteType == 'up') {
            for (var i = 0; i < list.length; i++) {
              final tipIdx = list[i].tips.indexWhere((t) => t.id == targetId);
              if (tipIdx >= 0) {
                final updatedTips = List<TrailHighlightTip>.from(list[i].tips);
                updatedTips[tipIdx] = updatedTips[tipIdx].copyWith(
                  upvotes: updatedTips[tipIdx].upvotes + 1,
                );
                list[i] = list[i].copyWith(tips: updatedTips);
                break;
              }
            }
          }
        case PendingHighlightActionKind.uploadPhoto:
          break;
      }
    }

    return List<TrailHighlight>.unmodifiable(list);
  }

  List<TrailViewPhoto> _mergePendingIntoPhotos(
    String trailId,
    List<TrailViewPhoto> base,
    List<PendingHighlightAction> pending,
  ) {
    if (pending.isEmpty) return base;
    final list = <TrailViewPhoto>[...base];
    for (final op in pending) {
      if (op.kind == PendingHighlightActionKind.uploadPhoto &&
          op.trailId == trailId) {
        final p = op.payload;
        final month = ((p['capturedMonth'] as num?)?.toInt() ?? 1).clamp(1, 12);
        list.add(
          TrailViewPhoto(
            id: p['tempId']?.toString() ?? op.id,
            trailId: trailId,
            highlightId: p['highlightId']?.toString(),
            caption: p['caption']?.toString() ?? '',
            lat: (p['lat'] as num?)?.toDouble() ?? 0.0,
            lon: (p['lon'] as num?)?.toDouble() ?? 0.0,
            ele: (p['ele'] as num?)?.toDouble() ?? 0.0,
            alongTrackM: (p['alongTrackM'] as num?)?.toDouble() ?? 0.0,
            capturedMonth: month,
            season: TrailSeasonFilter.fromMonth(month),
            localFilePath: op.localPhotoPath,
            createdAt: op.createdAt,
            isPendingSync: true,
          ),
        );
      } else if (op.kind == PendingHighlightActionKind.vote &&
          op.payload['targetType'] == 'photo' &&
          op.payload['vote'] == 'up') {
        final targetId = op.payload['targetId']?.toString();
        final idx = list.indexWhere((ph) => ph.id == targetId);
        if (idx >= 0) {
          list[idx] = list[idx].copyWith(upvotes: list[idx].upvotes + 1);
        }
      }
    }
    return list;
  }
}
