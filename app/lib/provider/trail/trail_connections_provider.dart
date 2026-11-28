import 'package:collection/collection.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/journal/my_hikes_repository.dart'
    show decodePolylineTrack;
import 'package:hiiko/util/gpx/gpx.dart';
import 'package:hiiko/util/trail/trail_connections.dart';

/// Stable lookup key for [trailConnectionsProvider] so unrelated [Trail] field
/// changes (such as `likeCount`) do not re-trigger `/search/trails`.
class TrailConnectionsRequest {
  const TrailConnectionsRequest({
    required this.trailId,
    required this.endLat,
    required this.endLon,
  });

  final String trailId;
  final double endLat;
  final double endLon;

  static Object _coordKey(double v) => v.isFinite ? (v * 100000).round() : v;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TrailConnectionsRequest &&
          other.trailId == trailId &&
          _coordKey(other.endLat) == _coordKey(endLat) &&
          _coordKey(other.endLon) == _coordKey(endLon);

  @override
  int get hashCode =>
      Object.hash(trailId, _coordKey(endLat), _coordKey(endLon));
}

/// Resolves the end coordinates of [trail] (GPX last point, else polyline last
/// point), or returns `null` when none can be determined.
TrailConnectionsRequest? trailConnectionsRequestFor(Trail trail) {
  double? endLat;
  double? endLon;

  final gpxLast = trail.expand?.gpx?.allPoints.lastOrNull;
  if (gpxLast != null && gpxLast.lat.isFinite && gpxLast.lon.isFinite) {
    endLat = gpxLast.lat;
    endLon = gpxLast.lon;
  } else if (trail.polyline != null && trail.polyline!.isNotEmpty) {
    final polyLast = decodePolylineTrack(
      trail.polyline!,
      maxPoints: 80,
    ).lastOrNull;
    if (polyLast != null) {
      endLat = polyLast.$1;
      endLon = polyLast.$2;
    }
  }

  if (endLat == null ||
      endLon == null ||
      !endLat.isFinite ||
      !endLon.isFinite) {
    return null;
  }

  return TrailConnectionsRequest(
    trailId: trail.id,
    endLat: endLat,
    endLon: endLon,
  );
}

final trailConnectionsProvider = FutureProvider.autoDispose
    .family<List<TrailConnection>, TrailConnectionsRequest>((ref, req) async {
      final endLat = req.endLat;
      final endLon = req.endLon;

      if (!endLat.isFinite || !endLon.isFinite) {
        return const <TrailConnection>[];
      }

      final api = ref.watch(apiProvider);
      Response<dynamic> response;
      try {
        response = await api.post(
          '/search/trails',
          data: {
            'q': '',
            'options': {
              'filter': [
                'min_lat <= ${endLat + 0.02}',
                'max_lat >= ${endLat - 0.02}',
                'min_lon <= ${endLon + 0.03}',
                'max_lon >= ${endLon - 0.03}',
              ],
              'attributesToRetrieve': [
                ...defaultTrailSearchAttributes,
                'polyline',
              ],
              'hitsPerPage': 30,
              'page': 1,
            },
          },
        );
      } on DioException {
        return const <TrailConnection>[];
      } catch (_) {
        return const <TrailConnection>[];
      }

      final data = response.data;
      final rawHits = data is Map ? data['hits'] : null;
      if (rawHits is! List) return const <TrailConnection>[];

      final candidates = <ConnectionCandidate>[];
      for (final raw in rawHits) {
        if (raw is! Map) continue;
        final h = Map<String, dynamic>.from(raw);
        final id = (h['id'] as String?) ?? '';
        if (id.isEmpty) continue;

        final polyRaw = (h['polyline'] as String?) ?? '';
        final decoded = polyRaw.isNotEmpty
            ? decodePolylineTrack(polyRaw, maxPoints: 80)
            : const <(double, double, double?)>[];

        final geo = h['_geo'];
        final startLat =
            (h['lat'] as num?)?.toDouble() ??
            (geo is Map ? (geo['lat'] as num?)?.toDouble() : null) ??
            decoded.firstOrNull?.$1;
        final startLon =
            (h['lon'] as num?)?.toDouble() ??
            (geo is Map
                ? ((geo['lng'] as num?) ?? (geo['lon'] as num?))?.toDouble()
                : null) ??
            decoded.firstOrNull?.$2;

        if (startLat == null ||
            startLon == null ||
            !startLat.isFinite ||
            !startLon.isFinite) {
          continue;
        }

        final lastPt = decoded.lastOrNull;
        final cEndLat = lastPt != null ? lastPt.$1 : startLat;
        final cEndLon = lastPt != null ? lastPt.$2 : startLon;

        final movingDur = (h['moving_duration'] as num?)?.toDouble();
        final dur = (movingDur != null && movingDur > 0)
            ? movingDur
            : ((h['duration'] as num?)?.toDouble() ?? 0);

        candidates.add(
          ConnectionCandidate(
            id: id,
            name: (h['name'] as String?) ?? '',
            startLat: startLat,
            startLon: startLon,
            endLat: cEndLat,
            endLon: cEndLon,
            distance: (h['distance'] as num?)?.toDouble() ?? 0,
            duration: dur,
            trainAccessible: (h['train_accessible'] as bool?) ?? false,
            railStationName: (h['rail_station_name'] as String?) ?? '',
            railStationLat: (h['rail_station_lat'] as num?)?.toDouble(),
            railStationLon: (h['rail_station_lon'] as num?)?.toDouble(),
          ),
        );
      }

      return rankConnections(
        selfId: req.trailId,
        endLat: endLat,
        endLon: endLon,
        candidates: candidates,
      );
    });
