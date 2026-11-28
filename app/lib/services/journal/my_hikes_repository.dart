import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show compute, debugPrint;
import 'package:gpx/gpx.dart' show Gpx;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/summit_log.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/store/local_trail_store.dart';
import 'package:hiiko/util/format.dart' show sanitizeTrailDate;
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, parseGpxElevation, parseGpxSafely;
import 'package:hiiko/util/journal/summit_detector.dart'
    show kMaxSampledTrackPoints, sampleTrack;
import 'package:hiiko/util/local/id.dart';
import 'package:hiiko/util/pb_filter.dart';

/// Result of loading a hiker's local + server hikes.
///
/// [partial] is `true` when signed-in server data could not be fetched and the
/// result fell back to device-only rows.
typedef MyHikesLoadResult = ({List<HikeSummary> hikes, bool partial});

typedef _LocalHikeCandidate = ({
  HikeSummary summary,
  String? serverId,
  String? pendingServerId,
});

/// Merges device-local captures, server-recorded trails, and summit logs into
/// a deduplicated list of [HikeSummary] entries for Eu and Jurnalul meu.
class MyHikesRepository {
  MyHikesRepository({
    required this.dio,
    required Store store,
  }) : _store = store;

  static const int _perPage = 200;
  static const int _maxPages = 50;

  final Dio dio;
  final Store _store;

  /// Loads guest-captured local hikes (`owner == null`, `localId != null`) as
  /// [HikeSource.device] with zero network requests.
  Future<MyHikesLoadResult> loadGuest() async {
    final box = _store.box<TrailEntity>();
    final query = box
        .query(
          TrailEntity_.owner.isNull() &
              TrailEntity_.localId.notNull() &
              TrailEntity_.dbSyncState.notEquals(TrailSyncState.synced.index),
        )
        .build();
    final entities = query.find();
    query.close();

    final hikes = <HikeSummary>[];

    for (final entity in entities) {
      if (!isGuestLocalTrailRow(entity)) continue;
      final Trail trail;
      try {
        trail = entity.toModel(includeGpx: false);
      } catch (e, st) {
        debugPrint(
          'MyHikesRepository.loadGuest skipping "${entity.id}" -- '
          'toModel() failed: $e\n$st',
        );
        continue;
      }
      final localId = trail.localId;
      if (localId == null || localId.isEmpty) continue;
      final isRecordedHike =
          trail.completed ||
          (trail.movingDuration != null && trail.movingDuration! > 0);
      if (!isRecordedHike) continue;
      final track = await _extractTrackFromTrailOrEntity(trail, entity);
      hikes.add(
        HikeSummary(
          key: 'local:$localId',
          trailId: trail.id.isNotEmpty ? trail.id : null,
          name: trail.name,
          date: trail.summaryDate ?? trail.date ?? trail.created,
          distanceM: trail.distance,
          elevationGainM: trail.elevationGain,
          durationS: _resolveTrailDurationS(trail),
          track: track,
          source: HikeSource.device,
          updated: trail.updated,
        ),
      );
    }

    _sortHikesNewestFirst(hikes);
    return (hikes: hikes, partial: false);
  }

  /// Loads server hikes + summit logs + own unsynced local captures for a
  /// signed-in account, falling back to local rows (`partial: true`) on
  /// offline / network errors.
  Future<MyHikesLoadResult> loadForUser({
    required String accountId,
    required String actorId,
    bool isOnline = true,
  }) async {
    if (!isOnline || actorId.isEmpty) {
      final candidates = await _readOwnLocalCandidates(
        accountId: accountId,
        actorId: actorId,
        includeSyncedOfflineHikes: true,
      );
      final fallback = candidates.map((c) => c.summary).toList();
      _sortHikesNewestFirst(fallback);
      return (hikes: fallback, partial: true);
    }

    try {
      final fetched = await Future.wait<Object>([
        _fetchOwnRecordedTrails(actorId),
        _fetchOwnSummitLogs(actorId),
      ]);
      final serverTrails = fetched[0] as List<Trail>;
      final summitLogs = fetched[1] as List<SummitLog>;

      final serverTrailIds = <String>{
        for (final t in serverTrails)
          if (t.id.isNotEmpty) t.id,
      };

      final serverSummaries = <HikeSummary>[
        for (final t in serverTrails) await _trailToSummary(t),
      ];

      final localCandidates = await _readOwnLocalCandidates(
        accountId: accountId,
        actorId: actorId,
        includeSyncedOfflineHikes: false,
      );

      final keptLocals = <_LocalHikeCandidate>[];
      for (final candidate in localCandidates) {
        final srvId = candidate.serverId;
        final pendingId = candidate.pendingServerId;
        if (srvId != null && serverTrailIds.contains(srvId)) continue;
        if (pendingId != null && serverTrailIds.contains(pendingId)) continue;
        keptLocals.add(candidate);
      }

      final ownRecordedTrailIds = <String>{
        ...serverTrailIds,
        for (final kept in keptLocals) ...[
          if (kept.serverId != null) kept.serverId!,
          if (kept.pendingServerId != null) kept.pendingServerId!,
        ],
      };

      final keptSummitSummaries = <HikeSummary>[];
      for (final log in summitLogs) {
        final trailId = _resolveSummitLogTrailId(log);
        if (trailId != null && ownRecordedTrailIds.contains(trailId)) {
          continue;
        }
        keptSummitSummaries.add(
          await _summitLogToSummary(log, trailId: trailId),
        );
      }

      final combined = <HikeSummary>[
        for (final kept in keptLocals) kept.summary,
        ...serverSummaries,
        ...keptSummitSummaries,
      ];
      _sortHikesNewestFirst(combined);
      return (hikes: combined, partial: false);
    } catch (e, st) {
      debugPrint('MyHikesRepository.loadForUser network fallback: $e\n$st');
      final candidates = await _readOwnLocalCandidates(
        accountId: accountId,
        actorId: actorId,
        includeSyncedOfflineHikes: true,
      );
      final fallback = candidates.map((c) => c.summary).toList();
      _sortHikesNewestFirst(fallback);
      return (hikes: fallback, partial: true);
    }
  }

  Future<List<Trail>> _fetchOwnRecordedTrails(String actorId) async {
    final safeAuthor = escapePbFilterValue(actorId);
    final filter = "author='$safeAuthor'&&(completed=true||moving_duration>0)";
    final out = <Trail>[];

    for (var page = 1; page <= _maxPages; page++) {
      final response = await dio.get<dynamic>(
        '/trail',
        queryParameters: <String, dynamic>{
          'filter': filter,
          'perPage': _perPage,
          'sort': '-date',
          'page': page,
        },
      );
      final map = _asMap(response.data);
      final rawItems = map['items'] as List<dynamic>? ?? const [];
      if (rawItems.isEmpty) break;

      for (final raw in rawItems) {
        if (raw is Map) {
          out.add(Trail.fromJson(Map<String, dynamic>.from(raw)));
        }
      }

      final totalPages = (map['totalPages'] as num?)?.toInt();
      if (totalPages != null) {
        if (page >= totalPages) break;
      } else if (rawItems.length < _perPage) {
        break;
      }
    }
    return out;
  }

  Future<List<SummitLog>> _fetchOwnSummitLogs(String actorId) async {
    final safeAuthor = escapePbFilterValue(actorId);
    final filter = "author='$safeAuthor'";
    final out = <SummitLog>[];

    for (var page = 1; page <= _maxPages; page++) {
      final response = await dio.get<dynamic>(
        '/summit-log',
        queryParameters: <String, dynamic>{
          'filter': filter,
          'expand': 'trail',
          'perPage': _perPage,
          'page': page,
        },
      );
      final map = _asMap(response.data);
      final rawItems = map['items'] as List<dynamic>? ?? const [];
      if (rawItems.isEmpty) break;

      for (final raw in rawItems) {
        if (raw is Map) {
          out.add(SummitLog.fromJson(Map<String, dynamic>.from(raw)));
        }
      }

      final totalPages = (map['totalPages'] as num?)?.toInt();
      if (totalPages != null) {
        if (page >= totalPages) break;
      } else if (rawItems.length < _perPage) {
        break;
      }
    }
    return out;
  }

  Future<List<_LocalHikeCandidate>> _readOwnLocalCandidates({
    required String accountId,
    required String actorId,
    required bool includeSyncedOfflineHikes,
  }) async {
    final authorActorId = actorId.isNotEmpty ? actorId : null;
    final box = _store.box<TrailEntity>();
    final query = box
        .query(
          TrailEntity_.owner.equals(accountId) |
              TrailEntity_.savedByUserIds.containsElement(accountId),
        )
        .build();
    final entities = query.find();
    query.close();

    final results = <_LocalHikeCandidate>[];

    for (final entity in entities) {
      final isOwn = entity.owner == accountId;
      final isAuthoredByThisAccount =
          authorActorId != null &&
          (entity.authorRecordId ?? entity.author.target?.id) == authorActorId;
      if (!isOwn && !isAuthoredByThisAccount) continue;

      final Trail trail;
      try {
        trail = entity.toModel(includeGpx: false);
      } catch (e, st) {
        debugPrint(
          'MyHikesRepository._readOwnLocalCandidates skipping "${entity.id}" -- '
          'toModel() failed: $e\n$st',
        );
        continue;
      }

      final localId = trail.localId;
      final isUnsyncedCapture =
          entity.owner == accountId && isLiveCaptureRow(entity);

      if (!isUnsyncedCapture) {
        if (!includeSyncedOfflineHikes) continue;
        final isRecordedHike =
            trail.completed ||
            (trail.movingDuration != null && trail.movingDuration! > 0);
        if (!isRecordedHike) continue;
      }

      final rawEntityId = entity.id.isNotEmpty ? entity.id : trail.id;
      final serverId = (rawEntityId.isNotEmpty && !isLocalId(rawEntityId))
          ? rawEntityId
          : null;
      final pendingId =
          (entity.pendingServerId != null &&
              entity.pendingServerId!.isNotEmpty)
          ? entity.pendingServerId
          : null;

      final key = (localId != null && localId.isNotEmpty)
          ? 'local:$localId'
          : 'trail:${serverId ?? trail.name}';
      final track = await _extractTrackFromTrailOrEntity(trail, entity);

      results.add((
        summary: HikeSummary(
          key: key,
          trailId: serverId,
          name: trail.name,
          date: trail.summaryDate ?? trail.date ?? trail.created,
          distanceM: trail.distance,
          elevationGainM: trail.elevationGain,
          durationS: _resolveTrailDurationS(trail),
          track: track,
          source: HikeSource.device,
          updated: trail.updated,
        ),
        serverId: serverId,
        pendingServerId: pendingId,
      ));
    }

    return results;
  }

  Future<HikeSummary> _trailToSummary(Trail trail) async {
    final track = await _extractTrackFromTrailOrEntity(trail, null);
    return HikeSummary(
      key: 'trail:${trail.id}',
      trailId: trail.id.isNotEmpty ? trail.id : null,
      name: trail.name,
      date: trail.summaryDate ?? trail.date ?? trail.created,
      distanceM: trail.distance,
      elevationGainM: trail.elevationGain,
      durationS: _resolveTrailDurationS(trail),
      track: track,
      source: HikeSource.trail,
      updated: trail.updated,
    );
  }

  Future<HikeSummary> _summitLogToSummary(
    SummitLog log, {
    required String? trailId,
  }) async {
    final expandedTrail = log.expand?.trail;
    final parsedDate = sanitizeTrailDate(DateTime.tryParse(log.date));
    final date = parsedDate ?? log.created;
    final distanceM = log.distance ?? expandedTrail?.distance ?? 0.0;
    final elevationGainM =
        log.elevationGain ?? expandedTrail?.elevationGain ?? 0.0;
    final durationS = _resolveSummitLogDurationS(log, expandedTrail);

    List<(double lat, double lon, double? ele)> track = const [];
    final poly = expandedTrail?.polyline;
    if (poly != null && poly.isNotEmpty) {
      track = decodePolylineTrack(poly);
    } else if (log.expand?.gpxData != null && log.expand!.gpxData!.isNotEmpty) {
      track = await _extractTrackFromGpxXml(log.expand!.gpxData!);
    }

    final name = (expandedTrail != null && expandedTrail.name.isNotEmpty)
        ? expandedTrail.name
        : (log.text.trim().isNotEmpty ? log.text.trim() : log.id);

    return HikeSummary(
      key: 'summit:${log.id}',
      trailId: trailId,
      name: name,
      date: date,
      distanceM: distanceM,
      elevationGainM: elevationGainM,
      durationS: durationS,
      track: track,
      source: HikeSource.summitLog,
      updated: log.updated,
    );
  }

  String? _resolveSummitLogTrailId(SummitLog log) {
    if (log.trail != null && log.trail!.isNotEmpty) return log.trail;
    final expandedId = log.expand?.trail?.id;
    if (expandedId != null && expandedId.isNotEmpty) return expandedId;
    return null;
  }

  double? _resolveTrailDurationS(Trail trail) {
    if (trail.movingDuration != null && trail.movingDuration! > 0) {
      return trail.movingDuration;
    }
    if (trail.duration > 0) return trail.duration;
    return null;
  }

  double? _resolveSummitLogDurationS(SummitLog log, Trail? expandedTrail) {
    if (log.ascentSeconds != null && log.ascentSeconds! > 0) {
      return log.ascentSeconds!.toDouble();
    }
    if (log.duration != null && log.duration! > 0) return log.duration;
    if (expandedTrail != null) return _resolveTrailDurationS(expandedTrail);
    return null;
  }

  Future<List<(double lat, double lon, double? ele)>>
  _extractTrackFromTrailOrEntity(Trail trail, TrailEntity? entity) async {
    final poly = trail.polyline;
    if (poly != null && poly.isNotEmpty) {
      return decodePolylineTrack(poly);
    }
    final parsedGpx = trail.expand?.gpx;
    if (parsedGpx != null) {
      return _extractTrackFromGpx(parsedGpx);
    }
    final xml = entity?.gpxData ?? trail.expand?.gpxData;
    if (xml != null && xml.isNotEmpty) {
      return _extractTrackFromGpxXml(xml);
    }
    return const [];
  }

  Future<List<(double lat, double lon, double? ele)>> _extractTrackFromGpxXml(
    String xml,
  ) async {
    try {
      return await compute(extractSampledTrackFromGpxXml, xml);
    } catch (e) {
      debugPrint('MyHikesRepository: failed to parse GPX track: $e');
      return const [];
    }
  }

  List<(double lat, double lon, double? ele)> _extractTrackFromGpx(Gpx gpx) {
    final pts = <(double lat, double lon, double? ele)>[];
    for (final trk in gpx.trks) {
      for (final seg in trk.trksegs) {
        for (final pt in seg.trkpts) {
          if (!hasUsablePosition(pt)) continue;
          pts.add((pt.lat!, pt.lon!, parseGpxElevation(pt.ele)));
        }
      }
    }
    if (pts.isEmpty) {
      for (final rte in gpx.rtes) {
        for (final pt in rte.rtepts) {
          if (!hasUsablePosition(pt)) continue;
          pts.add((pt.lat!, pt.lon!, parseGpxElevation(pt.ele)));
        }
      }
    }
    return sampleTrack(pts, maxPoints: kMaxSampledTrackPoints);
  }

  void _sortHikesNewestFirst(List<HikeSummary> hikes) {
    hikes.sort((a, b) {
      final cmpDate = b.date.compareTo(a.date);
      if (cmpDate != 0) return cmpDate;
      final cmpUpdated = b.updated.compareTo(a.updated);
      if (cmpUpdated != 0) return cmpUpdated;
      return a.key.compareTo(b.key);
    });
  }

  Map<String, dynamic> _asMap(Object? data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    return const <String, dynamic>{};
  }
}

/// Top-level helper suitable for [compute] that parses GPX XML off the UI
/// isolate and returns up to [kMaxSampledTrackPoints] `(lat, lon, ele)` tuples.
List<(double lat, double lon, double? ele)> extractSampledTrackFromGpxXml(
  String xml,
) {
  final gpx = parseGpxSafely(xml);
  final pts = <(double lat, double lon, double? ele)>[];
  for (final trk in gpx.trks) {
    for (final seg in trk.trksegs) {
      for (final pt in seg.trkpts) {
        if (!hasUsablePosition(pt)) continue;
        pts.add((pt.lat!, pt.lon!, parseGpxElevation(pt.ele)));
      }
    }
  }
  if (pts.isEmpty) {
    for (final rte in gpx.rtes) {
      for (final pt in rte.rtepts) {
        if (!hasUsablePosition(pt)) continue;
        pts.add((pt.lat!, pt.lon!, parseGpxElevation(pt.ele)));
      }
    }
  }
  return sampleTrack(pts, maxPoints: kMaxSampledTrackPoints);
}

/// Decodes a Google-encoded [polyline] via [PolylineUtil.decode] and downsamples
/// it to at most [maxPoints] `(lat, lon, null)` tuples.
List<(double lat, double lon, double? ele)> decodePolylineTrack(
  String polyline, {
  int maxPoints = kMaxSampledTrackPoints,
}) {
  if (polyline.isEmpty) return const [];
  try {
    final decoded = PolylineUtil.decode(polyline);
    if (decoded.isEmpty) return const [];
    final sampled = sampleTrack(decoded, maxPoints: maxPoints);
    return <(double lat, double lon, double? ele)>[
      for (final pt in sampled)
        if (pt.lat.isFinite && pt.lon.isFinite) (pt.lat, pt.lon, null),
    ];
  } catch (_) {
    return const [];
  }
}
