import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/models/journal/hike_summary.dart';

/// Maximum great-circle distance (in metres) from a massif anchor for a point
/// to belong to that massif (DD-4.6).
const double kMaxMassifAnchorDistanceM = 15000.0;

/// Built-in fallback mirror of `assets/data/ro_massifs_v1.json` so synchronous
/// callers of [massifFor] (e.g. feed cards, pure unit tests, and background
/// isolates without `rootBundle`) always resolve massifs deterministically.
const List<Massif> kDefaultRomaniaMassifs = <Massif>[
  Massif(
    id: 'bucegi',
    name: 'Bucegi',
    anchors: [
      MassifAnchor(peak: 'Vârful Omu', lat: 45.44572, lon: 25.45628, ele: 2505),
      MassifAnchor(
        peak: 'Vârful Caraiman',
        lat: 45.41614,
        lon: 25.48789,
        ele: 2384,
      ),
    ],
  ),
  Massif(
    id: 'fagaras',
    name: 'Făgăraș',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Moldoveanu',
        lat: 45.5995,
        lon: 24.7362,
        ele: 2544,
      ),
      MassifAnchor(
        peak: 'Vârful Negoiu',
        lat: 45.58478,
        lon: 24.55864,
        ele: 2535,
      ),
    ],
  ),
  Massif(
    id: 'retezat',
    name: 'Retezat',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Peleaga',
        lat: 45.36619,
        lon: 22.89389,
        ele: 2509,
      ),
    ],
  ),
  Massif(
    id: 'parang',
    name: 'Parâng',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Parângul Mare',
        lat: 45.34014,
        lon: 23.54106,
        ele: 2519,
      ),
    ],
  ),
  Massif(
    id: 'rodna',
    name: 'Rodna',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Pietrosul Rodnei',
        lat: 47.59819,
        lon: 24.63614,
        ele: 2303,
      ),
      MassifAnchor(peak: 'Vârful Ineu', lat: 47.52556, lon: 24.88389, ele: 2279),
    ],
  ),
  Massif(
    id: 'piatra_craiului',
    name: 'Piatra Craiului',
    anchors: [
      MassifAnchor(
        peak: 'Vârful La Om (Piscul Baciului)',
        lat: 45.52453,
        lon: 25.21453,
        ele: 2238,
      ),
    ],
  ),
  Massif(
    id: 'ceahlau',
    name: 'Ceahlău',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Ocolașul Mare',
        lat: 46.95314,
        lon: 25.94558,
        ele: 1907,
      ),
      MassifAnchor(
        peak: 'Vârful Toaca (Ceahlău)',
        lat: 46.97744,
        lon: 25.94983,
        ele: 1904,
      ),
    ],
  ),
  Massif(
    id: 'ciucas',
    name: 'Ciucaș',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Ciucaș',
        lat: 45.52108,
        lon: 25.92703,
        ele: 1954,
      ),
    ],
  ),
  Massif(
    id: 'postavarul',
    name: 'Postăvarul',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Postăvaru',
        lat: 45.56883,
        lon: 25.56667,
        ele: 1799,
      ),
    ],
  ),
  Massif(
    id: 'piatra_mare',
    name: 'Piatra Mare',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Piatra Mare',
        lat: 45.54986,
        lon: 25.64589,
        ele: 1844,
      ),
    ],
  ),
  Massif(
    id: 'iezer',
    name: 'Iezer-Păpușa',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Roșu (Iezer-Păpușa)',
        lat: 45.50919,
        lon: 24.94889,
        ele: 2469,
      ),
    ],
  ),
  Massif(
    id: 'cozia',
    name: 'Cozia',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Cozia (Ciuha Mare)',
        lat: 45.321,
        lon: 24.337,
        ele: 1668,
      ),
    ],
  ),
  Massif(
    id: 'buila',
    name: 'Buila-Vânturarița',
    anchors: [
      MassifAnchor(peak: 'Vârful Buila', lat: 45.24211, lon: 24.12281, ele: 1849),
    ],
  ),
  Massif(
    id: 'lotrului',
    name: 'Lotrului',
    anchors: [
      MassifAnchor(peak: 'Șteflești', lat: 45.53181, lon: 23.80596, ele: 2242),
    ],
  ),
  Massif(
    id: 'cindrel',
    name: 'Cindrel',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Cindrel',
        lat: 45.57972,
        lon: 23.79444,
        ele: 2244,
      ),
    ],
  ),
  Massif(
    id: 'sureanu',
    name: 'Șureanu',
    anchors: [
      MassifAnchor(
        peak: 'Vârfu lui Pătru',
        lat: 45.54969,
        lon: 23.53671,
        ele: 2130,
      ),
    ],
  ),
  Massif(
    id: 'tarcu',
    name: 'Țarcu',
    anchors: [
      MassifAnchor(peak: 'Vârful Țarcu', lat: 45.28139, lon: 22.53389, ele: 2190),
    ],
  ),
  Massif(
    id: 'godeanu',
    name: 'Godeanu',
    anchors: [
      MassifAnchor(peak: 'Gugu', lat: 45.27731, lon: 22.67385, ele: 2291),
    ],
  ),
  Massif(
    id: 'valcan',
    name: 'Vâlcan',
    anchors: [
      MassifAnchor(peak: 'Straja', lat: 45.30794, lon: 23.26517, ele: 1868),
    ],
  ),
  Massif(
    id: 'mehedinti',
    name: 'Mehedinți',
    anchors: [
      MassifAnchor(
        peak: 'Domogledul Mare',
        lat: 44.87161,
        lon: 22.44364,
        ele: 1105,
      ),
    ],
  ),
  Massif(
    id: 'semenic',
    name: 'Semenic',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Semenic',
        lat: 45.18056,
        lon: 22.05611,
        ele: 1447,
      ),
    ],
  ),
  Massif(
    id: 'bihor',
    name: 'Bihor',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Bihorul Mare (Curcubăta Mare)',
        lat: 46.44097,
        lon: 22.68858,
        ele: 1849,
      ),
    ],
  ),
  Massif(
    id: 'vladeasa',
    name: 'Vlădeasa',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Vlădeasa',
        lat: 46.75917,
        lon: 22.79417,
        ele: 1836,
      ),
    ],
  ),
  Massif(
    id: 'gilau',
    name: 'Gilău-Muntele Mare',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Muntele Mare',
        lat: 46.49111,
        lon: 23.22917,
        ele: 1826,
      ),
    ],
  ),
  Massif(
    id: 'trascau',
    name: 'Trascău',
    anchors: [
      MassifAnchor(
        peak: 'Piatra Secuiului',
        lat: 46.44644,
        lon: 23.58771,
        ele: 1129,
      ),
    ],
  ),
  Massif(
    id: 'calimani',
    name: 'Călimani',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Pietrosul Călimanilor',
        lat: 47.11972,
        lon: 25.1825,
        ele: 2100,
      ),
    ],
  ),
  Massif(
    id: 'rarau',
    name: 'Rarău-Giumalău',
    anchors: [
      MassifAnchor(peak: 'Vârful Rarău', lat: 47.45194, lon: 25.57472, ele: 1651),
      MassifAnchor(
        peak: 'Vârful Giumalău',
        lat: 47.435,
        lon: 25.48361,
        ele: 1857,
      ),
    ],
  ),
  Massif(
    id: 'hasmas',
    name: 'Hășmaș',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Hășmașul Mare',
        lat: 46.69611,
        lon: 25.81611,
        ele: 1792,
      ),
    ],
  ),
  Massif(
    id: 'harghita',
    name: 'Harghita',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Harghita-Mădăraș',
        lat: 46.45611,
        lon: 25.57667,
        ele: 1801,
      ),
    ],
  ),
  Massif(
    id: 'maramures',
    name: 'Maramureșului',
    anchors: [
      MassifAnchor(peak: 'Farcău', lat: 47.92096, lon: 24.45038, ele: 1961),
      MassifAnchor(peak: 'Pop Ivan', lat: 47.92381, lon: 24.32792, ele: 1938),
    ],
  ),
  Massif(
    id: 'gutai',
    name: 'Gutâi',
    anchors: [
      MassifAnchor(peak: 'Vârful Gutâi', lat: 47.70028, lon: 23.84889, ele: 1443),
    ],
  ),
  Massif(
    id: 'penteleu',
    name: 'Siriu-Penteleu',
    anchors: [
      MassifAnchor(
        peak: 'Vârful Penteleu',
        lat: 45.60528,
        lon: 26.41611,
        ele: 1772,
      ),
      MassifAnchor(peak: 'Siriu', lat: 45.52295, lon: 26.14583, ele: 1657),
    ],
  ),
];

List<Massif>? _cachedMassifs;

/// Parses a `ro_massifs_v1.json` JSON string into an unmodifiable list of [Massif]s.
List<Massif> parseMassifsJson(String rawJson) {
  final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
  return MassifIndex.fromJson(decoded).massifs;
}

/// Loads the 32 Romanian massifs from `assets/data/ro_massifs_v1.json` (cached
/// after first load), degrading gracefully to [kDefaultRomaniaMassifs] in bare
/// test environments without a Flutter asset bundle.
Future<List<Massif>> loadMassifs({
  String assetPath = 'assets/data/ro_massifs_v1.json',
}) async {
  final cached = _cachedMassifs;
  if (cached != null && assetPath == 'assets/data/ro_massifs_v1.json') {
    return cached;
  }
  try {
    final raw = await rootBundle.loadString(assetPath);
    final parsed = parseMassifsJson(raw);
    if (assetPath == 'assets/data/ro_massifs_v1.json') {
      _cachedMassifs = parsed;
    }
    return parsed;
  } catch (_) {
    return kDefaultRomaniaMassifs;
  }
}

/// Lookup index over Romanian mountain massifs.
class MassifIndex {
  const MassifIndex(this.massifs);

  factory MassifIndex.fromJson(Map<String, dynamic> json) {
    final list = (json['massifs'] as List<dynamic>? ?? const [])
        .map((e) => Massif.fromJson(e as Map<String, dynamic>))
        .toList(growable: false);
    return MassifIndex(list);
  }

  final List<Massif> massifs;

  /// Returns the [Massif] with matching [id], or `null`.
  Massif? byId(String id) {
    for (final m in massifs) {
      if (m.id == id) return m;
    }
    return null;
  }

  /// Returns the [Massif] whose nearest anchor is within [maxDistanceM]
  /// (default 15 000 m) of `(lat, lon)`, or `null` if none is close enough.
  Massif? massifFor(
    double lat,
    double lon, {
    double maxDistanceM = kMaxMassifAnchorDistanceM,
  }) {
    if (!lat.isFinite || !lon.isFinite) return null;
    final origin = SphericalGreatCircle(Geographic(lat: lat, lon: lon));
    Massif? nearest;
    var bestDistanceM = maxDistanceM;
    var found = false;

    for (final massif in massifs) {
      for (final anchor in massif.anchors) {
        final distM = origin.distanceTo(
          Geographic(lat: anchor.lat, lon: anchor.lon),
        );
        if (!distM.isFinite || distM > maxDistanceM) continue;
        if (!found || distM < bestDistanceM) {
          bestDistanceM = distM;
          nearest = massif;
          found = true;
        }
      }
    }
    return nearest;
  }
}

/// Picks the [Massif] whose nearest anchor lies within `<= 15 000 m` of
/// `(lat, lon)`, or `null` when outside every massif radius.
Massif? massifFor(
  double lat,
  double lon, {
  List<Massif>? massifs,
  double maxDistanceM = kMaxMassifAnchorDistanceM,
}) {
  final list = massifs ?? _cachedMassifs ?? kDefaultRomaniaMassifs;
  return MassifIndex(list).massifFor(lat, lon, maxDistanceM: maxDistanceM);
}

/// Resolves the massif for a hike [track] per DD-4.6: uses the track's highest
/// point when elevations are present, or its start point when no elevation is
/// available.
Massif? massifForTrack(
  List<(double lat, double lon, double? ele)> track, {
  List<Massif>? massifs,
  double maxDistanceM = kMaxMassifAnchorDistanceM,
}) {
  if (track.isEmpty) return null;

  (double lat, double lon, double? ele)? highest;
  for (final pt in track) {
    final ele = pt.$3;
    if (ele != null && ele.isFinite && pt.$1.isFinite && pt.$2.isFinite) {
      if (highest == null || ele > highest.$3!) {
        highest = pt;
      }
    }
  }

  final target = highest ?? track.first;
  return massifFor(
    target.$1,
    target.$2,
    massifs: massifs,
    maxDistanceM: maxDistanceM,
  );
}
