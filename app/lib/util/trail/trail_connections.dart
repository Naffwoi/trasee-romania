import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;

const double kConnectionMaxGapM = 1000;
const double kConnectionStationRadiusM = 2200;
const int kConnectionMaxResults = 3;

class ConnectionCandidate {
  const ConnectionCandidate({
    required this.id,
    required this.name,
    required this.startLat,
    required this.startLon,
    required this.endLat,
    required this.endLon,
    this.distance = 0,
    this.duration = 0,
    this.trainAccessible = false,
    this.railStationName = '',
    this.railStationLat,
    this.railStationLon,
  });

  final String id;
  final String name;
  final double startLat;
  final double startLon;
  final double endLat;
  final double endLon;
  final double distance;
  final double duration;
  final bool trainAccessible;
  final String railStationName;
  final double? railStationLat;
  final double? railStationLon;
}

class TrailConnection {
  const TrailConnection({
    required this.candidate,
    required this.gapMeters,
    required this.reversed,
    required this.reachesStation,
  });

  final ConnectionCandidate candidate;
  final double gapMeters;
  final bool reversed;
  final bool reachesStation;
}

double _haversineM(double lat1, double lon1, double lat2, double lon2) =>
    haversineMeters(lat1, lon1, lat2, lon2);

List<TrailConnection> rankConnections({
  required String selfId,
  required double endLat,
  required double endLon,
  required Iterable<ConnectionCandidate> candidates,
}) {
  if (!endLat.isFinite || !endLon.isFinite) return const [];

  final matches = <TrailConnection>[];
  for (final c in candidates) {
    if (c.id == selfId) continue;
    final dStart = _haversineM(endLat, endLon, c.startLat, c.startLon);
    final dEnd = _haversineM(endLat, endLon, c.endLat, c.endLon);
    final reversed = dEnd < dStart;
    final gap = reversed ? dEnd : dStart;
    if (!gap.isFinite || gap > kConnectionMaxGapM) continue;

    final farLat = reversed ? c.startLat : c.endLat;
    final farLon = reversed ? c.startLon : c.endLon;

    final sLat = c.railStationLat;
    final sLon = c.railStationLon;
    final stationName = c.railStationName.trim();
    final hasStation =
        c.trainAccessible &&
        stationName.isNotEmpty &&
        sLat != null &&
        sLon != null &&
        sLat.isFinite &&
        sLon.isFinite &&
        (sLat != 0 || sLon != 0) &&
        _haversineM(farLat, farLon, sLat, sLon) <= kConnectionStationRadiusM &&
        _haversineM(endLat, endLon, sLat, sLon) >
            _haversineM(farLat, farLon, sLat, sLon);

    matches.add(
      TrailConnection(
        candidate: c,
        gapMeters: gap,
        reversed: reversed,
        reachesStation: hasStation,
      ),
    );
  }

  matches.sort((a, b) {
    if (a.reachesStation != b.reachesStation) {
      return a.reachesStation ? -1 : 1;
    }
    return a.gapMeters.compareTo(b.gapMeters);
  });

  return matches.take(kConnectionMaxResults).toList(growable: false);
}
