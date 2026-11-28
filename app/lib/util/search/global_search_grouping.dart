import 'dart:math' as math;

import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/emergency/rescue_coordinates.dart'
    show stripRomanianDiacritics;

/// A railway station extracted from existing trail rail metadata or geocoding.
class StationSearchResult {
  final String name;
  final double lat;
  final double lon;
  final int trailCount;
  final String description;

  const StationSearchResult({
    required this.name,
    required this.lat,
    required this.lon,
    this.trailCount = 0,
    this.description = '',
  });
}

String normalizeSearchText(String raw) =>
    stripRomanianDiacritics(raw, asciiOnly: false).trim().toLowerCase();

String normalizeStationKey(String raw) {
  final norm = normalizeSearchText(raw);
  if (norm.startsWith('gara ')) return norm.substring(5).trim();
  return norm;
}

/// Diacritic-insensitive search across Romania's bundled [massifs] catalog.
List<Massif> searchLocalMassifs(List<Massif> massifs, String query) {
  final q = normalizeSearchText(query);
  if (q.isEmpty) return const <Massif>[];

  final scored = <(int score, Massif massif)>[];
  for (final massif in massifs) {
    final name = normalizeSearchText(massif.name);
    var score = 0;
    if (name == q) {
      score = 4;
    } else if (name.startsWith(q)) {
      score = 3;
    } else if (name.contains(q)) {
      score = 2;
    } else if (massif.anchors.any(
      (a) => normalizeSearchText(a.peak).contains(q),
    )) {
      score = 1;
    }
    if (score > 0) {
      scored.add((score, massif));
    }
  }
  scored.sort((a, b) {
    final cmp = b.$1.compareTo(a.$1);
    if (cmp != 0) return cmp;
    return a.$2.name.compareTo(b.$2.name);
  });
  return [for (final entry in scored) entry.$2];
}

/// Returns whether a geocoded [LocationSearchResult] represents a mountain hut,
/// chalet, or refuge (`Cabane`).
bool isCabinGeocodingResult(LocationSearchResult loc) {
  final cat = loc.category.trim().toLowerCase();
  final type = loc.type.trim().toLowerCase();
  return (cat == 'tourism' &&
          const {'alpine_hut', 'wilderness_hut', 'chalet'}.contains(type)) ||
      (cat == 'amenity' && type == 'shelter');
}

/// Returns whether a geocoded [LocationSearchResult] represents a railway
/// station or halt (`Gări`).
bool isStationGeocodingResult(LocationSearchResult loc) {
  final cat = loc.category.trim().toLowerCase();
  final type = loc.type.trim().toLowerCase();
  return cat == 'railway' && const {'station', 'halt'}.contains(type);
}

/// Extracts unique railway stations referenced by [trails] via their real
/// `rail_station_*` fields, counting how many trails start at each station.
List<StationSearchResult> collectStationsFromTrails(
  Iterable<TrailSearchResult> trails,
) {
  final grouped =
      <String, ({String name, double lat, double lon, Set<String> trailIds})>{};
  for (final trail in trails) {
    final name = trail.railStationName.trim();
    final lat = trail.railStationLat;
    final lon = trail.railStationLon;
    if (!trail.trainAccessible ||
        name.isEmpty ||
        lat == null ||
        lon == null ||
        (lat == 0 && lon == 0)) {
      continue;
    }
    final key = normalizeStationKey(name);
    if (key.isEmpty) continue;
    final existing = grouped[key];
    if (existing == null) {
      grouped[key] = (name: name, lat: lat, lon: lon, trailIds: {trail.id});
    } else {
      existing.trailIds.add(trail.id);
    }
  }
  final stations = [
    for (final entry in grouped.values)
      StationSearchResult(
        name: entry.name,
        lat: entry.lat,
        lon: entry.lon,
        trailCount: entry.trailIds.length,
      ),
  ];
  stations.sort((a, b) {
    final cmp = b.trailCount.compareTo(a.trailCount);
    if (cmp != 0) return cmp;
    return a.name.compareTo(b.name);
  });
  return stations;
}

/// Merges stations extracted from trails with geocoded railway stations without
/// duplicates.
List<StationSearchResult> mergeStationResults(
  List<StationSearchResult> trailStations,
  Iterable<LocationSearchResult> geocodedStations,
) {
  final seen = <String>{
    for (final s in trailStations) normalizeStationKey(s.name),
  };
  final merged = List<StationSearchResult>.from(trailStations);
  for (final loc in geocodedStations) {
    final key = normalizeStationKey(loc.name);
    if (key.isEmpty || !seen.add(key)) continue;
    merged.add(
      StationSearchResult(
        name: loc.name,
        lat: loc.lat,
        lon: loc.lon,
        description: loc.description,
      ),
    );
  }
  return merged;
}

/// Computes a padded bounding box around [massif]'s peak anchors for querying
/// nearby train-accessible trails.
({double south, double west, double north, double east})? massifSearchBounds(
  Massif massif,
) {
  if (massif.anchors.isEmpty) return null;
  var minLat = massif.anchors.first.lat;
  var maxLat = massif.anchors.first.lat;
  var minLon = massif.anchors.first.lon;
  var maxLon = massif.anchors.first.lon;
  for (final anchor in massif.anchors.skip(1)) {
    minLat = math.min(minLat, anchor.lat);
    maxLat = math.max(maxLat, anchor.lat);
    minLon = math.min(minLon, anchor.lon);
    maxLon = math.max(maxLon, anchor.lon);
  }
  return (
    south: minLat - 0.15,
    west: minLon - 0.20,
    north: maxLat + 0.15,
    east: maxLon + 0.20,
  );
}
