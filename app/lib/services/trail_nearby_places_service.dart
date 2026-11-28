import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:maplibre/maplibre.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/util/io/atomic_write.dart';

class TrailCabin {
  final String name;
  final double lat;
  final double lon;
  final String? phone;
  final bool? openNow;
  final int hoursFromStartMinutes;

  const TrailCabin({
    required this.name,
    required this.lat,
    required this.lon,
    this.phone,
    this.openNow,
    this.hoursFromStartMinutes = 0,
  });
}

class TrailParking {
  final double distanceM;
  final String? fee;
  final int? capacity;

  const TrailParking({
    required this.distanceM,
    this.fee,
    this.capacity,
  });

  Map<String, dynamic> toJson() => {
    'distanceM': distanceM,
    if (fee != null) 'fee': fee,
    if (capacity != null) 'capacity': capacity,
  };

  factory TrailParking.fromJson(Map<String, dynamic> json) => TrailParking(
    distanceM: (json['distanceM'] as num?)?.toDouble() ?? 0.0,
    fee: json['fee'] as String?,
    capacity: (json['capacity'] as num?)?.toInt(),
  );
}

class TrailWaterPoint {
  final String name;
  final double lat;
  final double lon;
  final String kind;
  final double? elevationM;
  final bool? openNow;

  const TrailWaterPoint({
    required this.name,
    required this.lat,
    required this.lon,
    this.kind = 'spring',
    this.elevationM,
    this.openNow,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'lat': lat,
    'lon': lon,
    'kind': kind,
    if (elevationM != null) 'elevationM': elevationM,
    if (openNow != null) 'openNow': openNow,
  };

  factory TrailWaterPoint.fromJson(Map<String, dynamic> json) =>
      TrailWaterPoint(
        name: (json['name'] as String?) ?? 'Spring',
        lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
        lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
        kind: (json['kind'] as String?) ?? 'spring',
        elevationM: (json['elevationM'] as num?)?.toDouble(),
        openNow: json['openNow'] as bool?,
      );
}

class TrailTransitStop {
  final String name;
  final double lat;
  final double lon;
  final String kind;
  final bool? openNow;

  const TrailTransitStop({
    required this.name,
    required this.lat,
    required this.lon,
    this.kind = 'bus_stop',
    this.openNow,
  });

  Map<String, dynamic> toJson() => {
    'name': name,
    'lat': lat,
    'lon': lon,
    'kind': kind,
    if (openNow != null) 'openNow': openNow,
  };

  factory TrailTransitStop.fromJson(Map<String, dynamic> json) =>
      TrailTransitStop(
        name: (json['name'] as String?) ?? 'Transit stop',
        lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
        lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
        kind: (json['kind'] as String?) ?? 'bus_stop',
        openNow: json['openNow'] as bool?,
      );
}

enum TrailPlannerPlaceKind { hutRefuge, water, trainBus, parking }

class TrailPlannerOverpassPlace {
  const TrailPlannerOverpassPlace({
    required this.id,
    required this.name,
    required this.kind,
    required this.lat,
    required this.lon,
    this.elevationM,
    this.openNow,
    this.phone,
    this.openingHours,
  });

  final String id;
  final String name;
  final TrailPlannerPlaceKind kind;
  final double lat;
  final double lon;
  final double? elevationM;
  final bool? openNow;
  final String? phone;
  final String? openingHours;
}

class TrailNearbyPlaces {
  final List<TrailCabin> cabins;
  final TrailParking? parking;
  final List<TrailWaterPoint> springs;
  final List<TrailTransitStop> transitStops;

  const TrailNearbyPlaces({
    this.cabins = const [],
    this.parking,
    this.springs = const [],
    this.transitStops = const [],
  });

  static const empty = TrailNearbyPlaces();
}

const Map<String, int> _kOsmMonths = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
};

final RegExp _kMonthRangePattern = RegExp(
  r'^([a-z]{3})(?:\s*-\s*([a-z]{3}))?(?:\s+24/7)?$',
);

final RegExp _kElevationNumberPattern = RegExp(r'-?\d+(?:[.,]\d+)?');

/// Conservatively parses OSM `opening_hours`:
/// - `24/7` -> `true`
/// - Simple month or month range (`May-Oct`, `Nov-Apr`, `Jul`, optionally with `24/7`)
///   compared against `now.month` -> `bool`
/// - Anything more complex or missing -> `null`.
bool? parseOpeningHoursOpenNow(String? raw, DateTime now) {
  if (raw == null) return null;
  final normalized = raw.trim().toLowerCase();
  if (normalized.isEmpty) return null;
  if (normalized == '24/7') return true;

  final match = _kMonthRangePattern.firstMatch(normalized);
  if (match == null) return null;

  final startMonth = _kOsmMonths[match.group(1)];
  if (startMonth == null) return null;

  final endToken = match.group(2);
  if (endToken == null) {
    return now.month == startMonth;
  }

  final endMonth = _kOsmMonths[endToken];
  if (endMonth == null) return null;

  final month = now.month;
  if (startMonth <= endMonth) {
    return month >= startMonth && month <= endMonth;
  }
  // Wrap-around across year boundary (e.g. Nov-Apr).
  return month >= startMonth || month <= endMonth;
}

typedef NearbyCacheDirProvider = Future<Directory> Function();
typedef NearbyClock = DateTime Function();

class _CachedCabinEntry {
  const _CachedCabinEntry({
    required this.cabin,
    this.openingHours,
  });

  final TrailCabin cabin;
  final String? openingHours;

  Map<String, dynamic> toJson() => {
    'name': cabin.name,
    'lat': cabin.lat,
    'lon': cabin.lon,
    if (cabin.phone != null) 'phone': cabin.phone,
    if (cabin.openNow != null) 'openNow': cabin.openNow,
    'hoursFromStartMinutes': cabin.hoursFromStartMinutes,
    if (openingHours != null) 'openingHours': openingHours,
  };

  factory _CachedCabinEntry.fromJson(Map<String, dynamic> json, DateTime now) {
    final openingHours = json['openingHours'] as String?;
    final openNow = openingHours != null
        ? parseOpeningHoursOpenNow(openingHours, now)
        : json['openNow'] as bool?;
    return _CachedCabinEntry(
      openingHours: openingHours,
      cabin: TrailCabin(
        name: (json['name'] as String?) ?? '',
        lat: (json['lat'] as num?)?.toDouble() ?? 0.0,
        lon: (json['lon'] as num?)?.toDouble() ?? 0.0,
        phone: json['phone'] as String?,
        openNow: openNow,
        hoursFromStartMinutes:
            (json['hoursFromStartMinutes'] as num?)?.toInt() ?? 0,
      ),
    );
  }
}

class TrailNearbyPlacesService {
  const TrailNearbyPlacesService({
    this.cacheDirProvider,
    this.clock,
    this.cacheTtl = const Duration(days: 30),
    this.maxCachedTrails = defaultMaxCachedTrails,
  });

  static const int defaultMaxCachedTrails = 100;

  final NearbyCacheDirProvider? cacheDirProvider;
  final NearbyClock? clock;
  final Duration cacheTtl;
  final int maxCachedTrails;

  static const double _kHikingSpeedMetersPerMinute = 4000.0 / 60.0;
  static const int _kMaxSampledTrackPoints = 25;
  static const double _kCabinSearchRadiusM = 300.0;
  static const double _kParkingSearchRadiusM = 500.0;
  static final RegExp _kUnsafeFileChars = RegExp(r'[^A-Za-z0-9_-]');

  DateTime _now() => (clock ?? DateTime.now)();

  /// Builds an Overpass QL query for alpine/wilderness huts within 300 m of
  /// sampled track waypoints and parking within 500 m of the trailhead.
  String? buildOverpassQuery({
    double? startLat,
    double? startLon,
    List<(double, double)> track = const [],
  }) {
    final (double, double)? trailhead =
        (startLat != null &&
            startLon != null &&
            startLat.isFinite &&
            startLon.isFinite)
        ? (startLat, startLon)
        : (track.isNotEmpty ? track.first : null);
    if (trailhead == null) return null;

    final sampled = _sampleTrack(track.isNotEmpty ? track : [trailhead]);
    final polylineCoords = sampled
        .map((pt) => '${pt.$1.toStringAsFixed(5)},${pt.$2.toStringAsFixed(5)}')
        .join(',');
    final thCoord =
        '${trailhead.$1.toStringAsFixed(5)},${trailhead.$2.toStringAsFixed(5)}';

    return '[out:json][timeout:15];('
        'nwr["tourism"~"^(alpine_hut|wilderness_hut)\$"](around:${_kCabinSearchRadiusM.toInt()},$polylineCoords);'
        'nwr["amenity"="parking"](around:${_kParkingSearchRadiusM.toInt()},$thCoord);'
        ');out center tags;';
  }

  /// Builds a bounding-box Overpass QL query for the route planner covering
  /// huts/chalets/shelters, springs/drinking water, train/bus stops, and parking.
  String? buildPlannerBboxQuery({
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
  }) {
    if (!minLat.isFinite ||
        !minLon.isFinite ||
        !maxLat.isFinite ||
        !maxLon.isFinite) {
      return null;
    }
    if (minLat > maxLat || minLon > maxLon) return null;

    final bbox =
        '${minLat.toStringAsFixed(5)},${minLon.toStringAsFixed(5)},'
        '${maxLat.toStringAsFixed(5)},${maxLon.toStringAsFixed(5)}';
    return '[out:json][timeout:15];('
        'nwr["tourism"~"^(alpine_hut|wilderness_hut|chalet)\$"]($bbox);'
        'nwr["amenity"="shelter"]($bbox);'
        'nwr["amenity"="drinking_water"]($bbox);'
        'nwr["natural"="spring"]($bbox);'
        'nwr["railway"~"^(station|halt)\$"]($bbox);'
        'nwr["highway"="bus_stop"]($bbox);'
        'nwr["amenity"="parking"]($bbox);'
        ');out center tags;';
  }

  /// Queries Overpass for planner POIs inside the bounding box.
  /// Returns `null` if the query is invalid, network fails, or payload is invalid.
  Future<List<TrailPlannerOverpassPlace>?> tryFetchPlannerBbox({
    required Dio api,
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
  }) async {
    final query = buildPlannerBboxQuery(
      minLat: minLat,
      minLon: minLon,
      maxLat: maxLat,
      maxLon: maxLon,
    );
    if (query == null) return null;

    try {
      final response = await api.get(
        '/overpass/interpreter',
        queryParameters: {'data': query},
      );
      final jsonMap = _decodeResponseMap(response.data);
      if (jsonMap == null) return null;
      return parsePlannerBboxResponse(jsonMap, now: _now());
    } catch (_) {
      return null;
    }
  }

  /// Queries Overpass for planner POIs inside the bounding box, degrading to
  /// an empty list on error.
  Future<List<TrailPlannerOverpassPlace>> fetchPlannerBbox({
    required Dio api,
    required double minLat,
    required double minLon,
    required double maxLat,
    required double maxLon,
  }) async {
    final res = await tryFetchPlannerBbox(
      api: api,
      minLat: minLat,
      minLon: minLon,
      maxLat: maxLat,
      maxLon: maxLon,
    );
    return res ?? const [];
  }

  /// Parses an Overpass JSON payload into planner-oriented POIs.
  List<TrailPlannerOverpassPlace> parsePlannerBboxResponse(
    Map<String, dynamic> json, {
    DateTime? now,
  }) {
    final elements = json['elements'];
    if (elements is! List) return const [];

    final evalNow = now ?? _now();
    final results = <TrailPlannerOverpassPlace>[];

    for (final raw in elements) {
      if (raw is! Map) continue;
      final tagsRaw = raw['tags'];
      if (tagsRaw is! Map) continue;

      final coords = _extractElementLatLon(raw);
      if (coords == null) continue;

      final classification = _classifyPlannerElement(tagsRaw);
      if (classification == null) continue;

      final name = _extractOsmName(
        tagsRaw,
        fallback: classification.fallbackName,
      )!;
      final openingHours = _nonEmptyTag(tagsRaw['opening_hours']);
      final openNow = parseOpeningHoursOpenNow(openingHours, evalNow);
      final phone = _extractOsmPhone(tagsRaw);
      final ele = _extractOsmElevation(tagsRaw);
      final type = raw['type']?.toString() ?? 'node';
      final rawId = raw['id']?.toString() ??
          '${coords.$1.toStringAsFixed(5)},${coords.$2.toStringAsFixed(5)}';

      results.add(
        TrailPlannerOverpassPlace(
          id: 'osm:$type/$rawId',
          name: name,
          kind: classification.kind,
          lat: coords.$1,
          lon: coords.$2,
          elevationM: ele,
          openNow: openNow,
          phone: phone,
          openingHours: openingHours,
        ),
      );
    }

    return results;
  }

  Future<TrailNearbyPlaces> fetch({
    required Dio api,
    required String trailId,
    double? startLat,
    double? startLon,
    List<(double, double)> track = const [],
  }) async {
    final now = _now();
    final cached = await _readCache(trailId, now);
    if (cached != null && cached.isFresh) {
      return cached.places;
    }

    final query = buildOverpassQuery(
      startLat: startLat,
      startLon: startLon,
      track: track,
    );
    if (query == null) {
      return cached?.places ?? TrailNearbyPlaces.empty;
    }

    try {
      final response = await api.get(
        '/overpass/interpreter',
        queryParameters: {'data': query},
      );
      final jsonMap = _decodeResponseMap(response.data);
      if (jsonMap == null) {
        return cached?.places ?? TrailNearbyPlaces.empty;
      }

      final parsed = _parseOverpassResponse(
        jsonMap,
        now: now,
        startLat: startLat,
        startLon: startLon,
        track: track,
      );
      await _writeCacheAtomic(
        trailId,
        parsed.entries,
        parsed.parking,
        parsed.springs,
        parsed.transitStops,
        now,
      );
      return TrailNearbyPlaces(
        cabins: parsed.entries.map((e) => e.cabin).toList(growable: false),
        parking: parsed.parking,
        springs: parsed.springs,
        transitStops: parsed.transitStops,
      );
    } catch (_) {
      return cached?.places ?? TrailNearbyPlaces.empty;
    }
  }

  Map<String, dynamic>? _decodeResponseMap(dynamic data) {
    if (data is Map<String, dynamic>) return data;
    if (data is Map) return Map<String, dynamic>.from(data);
    if (data is String) {
      final decoded = jsonDecode(data);
      return decoded is Map ? Map<String, dynamic>.from(decoded) : null;
    }
    return null;
  }

  (double, double)? _extractElementLatLon(Map raw) {
    final center = raw['center'] is Map ? raw['center'] as Map : null;
    final lat =
        (raw['lat'] as num?)?.toDouble() ??
        (center?['lat'] as num?)?.toDouble();
    final lon =
        (raw['lon'] as num?)?.toDouble() ??
        (center?['lon'] as num?)?.toDouble();
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      return null;
    }
    return (lat, lon);
  }

  String? _nonEmptyTag(dynamic raw) {
    final value = raw?.toString().trim();
    return (value != null && value.isNotEmpty) ? value : null;
  }

  String? _extractOsmName(Map tags, {String? fallback}) {
    return _nonEmptyTag(tags['name']) ??
        _nonEmptyTag(tags['name:ro']) ??
        _nonEmptyTag(tags['name:en']) ??
        fallback;
  }

  String? _extractOsmPhone(Map tags) {
    return _nonEmptyTag(tags['phone']) ??
        _nonEmptyTag(tags['contact:phone']) ??
        _nonEmptyTag(tags['contact:mobile']);
  }

  double? _extractOsmElevation(Map tags) {
    final raw = _nonEmptyTag(tags['ele']);
    if (raw == null) return null;
    final match = _kElevationNumberPattern.firstMatch(raw);
    if (match == null) return null;
    return double.tryParse(match.group(0)!.replaceAll(',', '.'));
  }

  ({TrailPlannerPlaceKind kind, String fallbackName})? _classifyPlannerElement(
    Map tags,
  ) {
    final tourism = tags['tourism']?.toString();
    final amenity = tags['amenity']?.toString();
    final natural = tags['natural']?.toString();
    final railway = tags['railway']?.toString();
    final highway = tags['highway']?.toString();

    if (tourism == 'alpine_hut' ||
        tourism == 'wilderness_hut' ||
        tourism == 'chalet' ||
        amenity == 'shelter') {
      final fallback = switch (tourism) {
        'chalet' => 'Mountain chalet',
        'alpine_hut' || 'wilderness_hut' => 'Mountain hut',
        _ => 'Mountain shelter',
      };
      return (kind: TrailPlannerPlaceKind.hutRefuge, fallbackName: fallback);
    }

    if (amenity == 'drinking_water' || natural == 'spring') {
      return (
        kind: TrailPlannerPlaceKind.water,
        fallbackName: natural == 'spring' ? 'Spring' : 'Drinking water',
      );
    }

    if (railway == 'station' || railway == 'halt' || highway == 'bus_stop') {
      return (
        kind: TrailPlannerPlaceKind.trainBus,
        fallbackName: highway == 'bus_stop' ? 'Bus stop' : 'Train station',
      );
    }

    if (amenity == 'parking') {
      return (kind: TrailPlannerPlaceKind.parking, fallbackName: 'Parking');
    }

    return null;
  }

  List<(double, double)> _sampleTrack(List<(double, double)> track) {
    final usable = track
        .where((pt) => pt.$1.isFinite && pt.$2.isFinite)
        .toList();
    if (usable.length <= _kMaxSampledTrackPoints) return usable;

    final result = <(double, double)>[];
    final step = (usable.length - 1) / (_kMaxSampledTrackPoints - 1);
    for (var i = 0; i < _kMaxSampledTrackPoints; i++) {
      final idx = (i * step).round().clamp(0, usable.length - 1);
      result.add(usable[idx]);
    }
    return result;
  }

  double _distanceMeters(double lat1, double lon1, double lat2, double lon2) {
    final d = SphericalGreatCircle(
      Geographic(lat: lat1, lon: lon1),
    ).distanceTo(Geographic(lat: lat2, lon: lon2));
    return d.isFinite ? d : double.infinity;
  }

  int _estimateMinutesFromStart(
    double lat,
    double lon,
    List<(double, double)> track,
    (double, double) trailhead,
  ) {
    if (track.length < 2) {
      final d = _distanceMeters(trailhead.$1, trailhead.$2, lat, lon);
      if (!d.isFinite) return 0;
      return math.max(0, (d / _kHikingSpeedMetersPerMinute).round());
    }

    var cumDist = 0.0;
    var bestSnapDist = double.infinity;
    var bestCumDist = 0.0;

    for (var i = 0; i < track.length; i++) {
      final pt = track[i];
      if (i > 0) {
        final hop = _distanceMeters(
          track[i - 1].$1,
          track[i - 1].$2,
          pt.$1,
          pt.$2,
        );
        if (hop.isFinite) cumDist += hop;
      }
      final distToCabin = _distanceMeters(pt.$1, pt.$2, lat, lon);
      if (distToCabin < bestSnapDist) {
        bestSnapDist = distToCabin;
        bestCumDist = cumDist;
      }
    }

    return math.max(0, (bestCumDist / _kHikingSpeedMetersPerMinute).round());
  }

  ({
    List<_CachedCabinEntry> entries,
    TrailParking? parking,
    List<TrailWaterPoint> springs,
    List<TrailTransitStop> transitStops,
  })
  _parseOverpassResponse(
    Map<String, dynamic> json, {
    required DateTime now,
    double? startLat,
    double? startLon,
    List<(double, double)> track = const [],
  }) {
    final elements = json['elements'];
    if (elements is! List) {
      return (
        entries: const [],
        parking: null,
        springs: const [],
        transitStops: const [],
      );
    }

    final trailhead =
        (startLat != null &&
            startLon != null &&
            startLat.isFinite &&
            startLon.isFinite)
        ? (startLat, startLon)
        : (track.isNotEmpty ? track.first : (0.0, 0.0));

    final cabinsByKey = <String, _CachedCabinEntry>{};
    TrailParking? closestParking;
    final springs = <TrailWaterPoint>[];
    final transitStops = <TrailTransitStop>[];

    for (final raw in elements) {
      if (raw is! Map) continue;
      final tagsRaw = raw['tags'];
      if (tagsRaw is! Map) continue;

      final coords = _extractElementLatLon(raw);
      if (coords == null) continue;
      final lat = coords.$1;
      final lon = coords.$2;

      final tourism = tagsRaw['tourism']?.toString();
      final amenity = tagsRaw['amenity']?.toString();
      final natural = tagsRaw['natural']?.toString();
      final railway = tagsRaw['railway']?.toString();
      final highway = tagsRaw['highway']?.toString();

      if (tourism == 'alpine_hut' || tourism == 'wilderness_hut') {
        final name = _extractOsmName(tagsRaw);
        if (name == null) continue;

        final phone = _extractOsmPhone(tagsRaw);
        final openingHours = _nonEmptyTag(tagsRaw['opening_hours']);
        final openNow = parseOpeningHoursOpenNow(openingHours, now);
        final minutes = _estimateMinutesFromStart(lat, lon, track, trailhead);

        final entry = _CachedCabinEntry(
          openingHours: openingHours,
          cabin: TrailCabin(
            name: name,
            lat: lat,
            lon: lon,
            phone: phone,
            openNow: openNow,
            hoursFromStartMinutes: minutes,
          ),
        );

        final dedupeKey = name.toLowerCase();
        final existing = cabinsByKey[dedupeKey];
        if (existing == null ||
            _cabinRichness(entry) > _cabinRichness(existing)) {
          cabinsByKey[dedupeKey] = entry;
        }
      } else if (amenity == 'parking') {
        final distM = _distanceMeters(trailhead.$1, trailhead.$2, lat, lon);
        if (!distM.isFinite) continue;
        final fee = _nonEmptyTag(tagsRaw['fee']);
        final capacity = int.tryParse(
          tagsRaw['capacity']?.toString().trim() ?? '',
        );

        if (closestParking == null || distM < closestParking.distanceM) {
          closestParking = TrailParking(
            distanceM: distM,
            fee: fee,
            capacity: capacity,
          );
        }
      } else if (amenity == 'drinking_water' || natural == 'spring') {
        final kind = natural == 'spring' ? 'spring' : 'drinking_water';
        final name = _extractOsmName(
          tagsRaw,
          fallback: kind == 'spring' ? 'Spring' : 'Drinking water',
        )!;
        final openingHours = _nonEmptyTag(tagsRaw['opening_hours']);
        springs.add(
          TrailWaterPoint(
            name: name,
            lat: lat,
            lon: lon,
            kind: kind,
            elevationM: _extractOsmElevation(tagsRaw),
            openNow: parseOpeningHoursOpenNow(openingHours, now),
          ),
        );
      } else if (railway == 'station' ||
          railway == 'halt' ||
          highway == 'bus_stop') {
        final kind = highway == 'bus_stop' ? 'bus_stop' : railway!;
        final name = _extractOsmName(
          tagsRaw,
          fallback: kind == 'bus_stop' ? 'Bus stop' : 'Train station',
        )!;
        final openingHours = _nonEmptyTag(tagsRaw['opening_hours']);
        transitStops.add(
          TrailTransitStop(
            name: name,
            lat: lat,
            lon: lon,
            kind: kind,
            openNow: parseOpeningHoursOpenNow(openingHours, now),
          ),
        );
      }
    }

    final sortedCabins = cabinsByKey.values.toList()
      ..sort((a, b) {
        final byEta = a.cabin.hoursFromStartMinutes.compareTo(
          b.cabin.hoursFromStartMinutes,
        );
        if (byEta != 0) return byEta;
        return a.cabin.name.compareTo(b.cabin.name);
      });

    return (
      entries: sortedCabins,
      parking: closestParking,
      springs: springs,
      transitStops: transitStops,
    );
  }

  int _cabinRichness(_CachedCabinEntry entry) {
    var score = 0;
    if (entry.cabin.phone != null) score += 2;
    if (entry.openingHours != null) score += 1;
    if (entry.cabin.openNow != null) score += 1;
    return score;
  }

  Future<File?> _cacheFileFor(String trailId) async {
    final safeId = trailId.trim().replaceAll(_kUnsafeFileChars, '_');
    if (safeId.isEmpty) return null;
    final baseDir = await (cacheDirProvider ?? getApplicationSupportDirectory)();
    return File(p.join(baseDir.path, 'trail_nearby_places', '$safeId.json'));
  }

  Future<({TrailNearbyPlaces places, bool isFresh})?> _readCache(
    String trailId,
    DateTime now,
  ) async {
    try {
      final file = await _cacheFileFor(trailId);
      if (file == null || !await file.exists()) return null;
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;

      final cachedAtStr = decoded['cachedAt'] as String?;
      final cachedAt = cachedAtStr != null
          ? DateTime.tryParse(cachedAtStr)?.toUtc()
          : null;
      final isFresh =
          cachedAt != null &&
          !now.toUtc().isBefore(cachedAt) &&
          now.toUtc().difference(cachedAt) <= cacheTtl;

      final rawCabins = decoded['cabins'] as List? ?? const [];
      final cabins = rawCabins
          .whereType<Map>()
          .map(
            (m) => _CachedCabinEntry.fromJson(
              Map<String, dynamic>.from(m),
              now,
            ).cabin,
          )
          .where((c) => c.name.isNotEmpty)
          .toList(growable: false);

      final rawParking = decoded['parking'];
      final parking = rawParking is Map
          ? TrailParking.fromJson(Map<String, dynamic>.from(rawParking))
          : null;

      final rawSprings = decoded['springs'] as List? ?? const [];
      final springs = rawSprings
          .whereType<Map>()
          .map((m) => TrailWaterPoint.fromJson(Map<String, dynamic>.from(m)))
          .toList(growable: false);

      final rawTransit = decoded['transitStops'] as List? ?? const [];
      final transitStops = rawTransit
          .whereType<Map>()
          .map((m) => TrailTransitStop.fromJson(Map<String, dynamic>.from(m)))
          .toList(growable: false);

      return (
        places: TrailNearbyPlaces(
          cabins: cabins,
          parking: parking,
          springs: springs,
          transitStops: transitStops,
        ),
        isFresh: isFresh,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _writeCacheAtomic(
    String trailId,
    List<_CachedCabinEntry> cabins,
    TrailParking? parking,
    List<TrailWaterPoint> springs,
    List<TrailTransitStop> transitStops,
    DateTime now,
  ) async {
    try {
      final file = await _cacheFileFor(trailId);
      if (file == null) return;

      final payload = <String, dynamic>{
        'cachedAt': now.toUtc().toIso8601String(),
        'cabins': cabins.map((c) => c.toJson()).toList(growable: false),
        if (parking != null) 'parking': parking.toJson(),
        if (springs.isNotEmpty)
          'springs': springs.map((s) => s.toJson()).toList(growable: false),
        if (transitStops.isNotEmpty)
          'transitStops': transitStops
              .map((t) => t.toJson())
              .toList(growable: false),
      };

      await atomicWriteString(file, jsonEncode(payload));
      await _pruneCacheDirIfNeeded(file.parent);
    } catch (_) {
      // Cache persistence is best-effort.
    }
  }

  Future<void> _pruneCacheDirIfNeeded(Directory cacheDir) async {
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
}
