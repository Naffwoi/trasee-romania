import 'package:dio/dio.dart';
import 'package:gpx/gpx.dart';
import 'package:intl/intl.dart';
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/gpx/conversion.dart' show parseGpxElevation;
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

final RegExp _placeholderTrailNamePattern = RegExp(
  r'^trail-\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}',
);

const List<String> _roMonths = <String>[
  'ianuarie',
  'februarie',
  'martie',
  'aprilie',
  'mai',
  'iunie',
  'iulie',
  'august',
  'septembrie',
  'octombrie',
  'noiembrie',
  'decembrie',
];

const List<String> _enMonths = <String>[
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

String? _nonEmpty(String? value) {
  if (value == null) return null;
  final trimmed = value.trim();
  return trimmed.isEmpty ? null : trimmed;
}

String _formatAutoNameDate(DateTime date, String localeName) {
  try {
    return DateFormat('d MMMM', localeName).format(date);
  } catch (_) {
    final lang = localeName.split(RegExp(r'[_-]')).first.toLowerCase();
    final month = lang == 'ro'
        ? _roMonths[date.month - 1]
        : _enMonths[date.month - 1];
    return '${date.day} $month';
  }
}

/// Returns `true` when [name] is blank or a machine-generated
/// `trail-<ISO8601>` placeholder produced by [trailFromGpx].
bool isPlaceholderTrailName(String? name) {
  final trimmed = _nonEmpty(name);
  if (trimmed == null) return true;
  return _placeholderTrailNamePattern.hasMatch(trimmed);
}

/// Formats a human-readable default trail name from resolved [start],
/// [summit], and [end] place names, falling back to [date].
String buildAutoTrailName({
  String? start,
  String? summit,
  String? end,
  required DateTime date,
  required AppLocalizations l10n,
}) {
  final s = _nonEmpty(start);
  final pk = _nonEmpty(summit);
  final e = _nonEmpty(end);

  if (s != null) {
    if (pk != null && pk.toLowerCase() != s.toLowerCase()) {
      return l10n.auto_trail_name_route(s, pk);
    }
    if (e != null && e.toLowerCase() != s.toLowerCase()) {
      return l10n.auto_trail_name_route(s, e);
    }
    return s;
  }

  if (pk != null) {
    if (e != null && e.toLowerCase() != pk.toLowerCase()) {
      return l10n.auto_trail_name_route(pk, e);
    }
    return pk;
  }

  if (e != null) return e;

  return l10n.auto_trail_name_date(_formatAutoNameDate(date, l10n.localeName));
}

/// Finds the nearest known peak within [maxM] metres of [track]'s highest
/// point, or `null` if no peak is within range or [track] lacks elevation.
Future<String?> summitNameNear(
  List<Wpt> track,
  OfflinePeakFinder finder, {
  double maxM = 250,
}) async {
  Wpt? highest;
  double highestEle = double.negativeInfinity;

  for (final wpt in track) {
    final lat = wpt.lat;
    final lon = wpt.lon;
    if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
      continue;
    }
    final ele = parseGpxElevation(wpt.ele);
    if (ele == null) continue;
    if (ele > highestEle) {
      highestEle = ele;
      highest = wpt;
    }
  }

  if (highest == null) return null;

  await finder.ensureLoaded();
  final candidates = finder.queryWithinRadius(
    highest.lat!,
    highest.lon!,
    maxRadiusM: maxM,
  );
  if (candidates.isEmpty) return null;

  final origin = SphericalGreatCircle(
    Geographic(lat: highest.lat!, lon: highest.lon!),
  );
  PeakEntryModel? best;
  var bestDist = double.infinity;
  for (final peak in candidates) {
    final d = origin.distanceTo(Geographic(lat: peak.lat, lon: peak.lon));
    if (!d.isFinite || d > maxM) continue;
    if (best == null ||
        d < bestDist ||
        (d == bestDist && peak.ele > best.ele)) {
      best = peak;
      bestDist = d;
    }
  }

  return _nonEmpty(best?.name);
}

/// Extracts `city ?? town ?? village ?? hamlet` from a Nominatim `address` map.
String? placeFromAddress(Map<String, dynamic>? address) {
  if (address == null) return null;
  for (final key in const ['city', 'town', 'village', 'hamlet']) {
    final value = address[key];
    if (value is String) {
      final trimmed = value.trim();
      if (trimmed.isNotEmpty) return trimmed;
    }
  }
  return null;
}

/// Extracts the leading place component from a comma-joined `Trail.location`.
String? placeFromLocationLabel(String? location) {
  final trimmed = _nonEmpty(location);
  if (trimmed == null) return null;
  return _nonEmpty(trimmed.split(',').first);
}

/// Reverse-geocodes ([lat], [lon]) via `/geocoding/reverse` and returns its
/// settlement place name (`city ?? town ?? village ?? hamlet`), if any.
Future<String?> fetchReverseGeocodePlace(
  Dio api,
  double lat,
  double lon,
) async {
  final response = await api.get(
    '/geocoding/reverse',
    queryParameters: {'lat': lat, 'lon': lon},
  );
  final data = response.data;
  if (data is! Map<String, dynamic>) return null;
  final features = data['features'] as List<dynamic>? ?? const [];
  if (features.isEmpty) return null;
  final first = features.first;
  if (first is! Map<String, dynamic>) return null;
  final properties = first['properties'] as Map<String, dynamic>?;
  final address = properties?['address'] as Map<String, dynamic>?;
  return placeFromAddress(address);
}
