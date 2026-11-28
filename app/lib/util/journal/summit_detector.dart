import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';

/// Default radius (in metres) around a track point within which a `peak` counts
/// as climbed (DD-4.7).
const double kSummitDetectionRadiusM = 75.0;

/// Default maximum track points sampled per hike for summit detection.
const int kMaxSampledTrackPoints = 400;

/// Evenly downsamples [track] to at most [maxPoints] entries while preserving
/// the first and last points.
List<T> sampleTrack<T>(List<T> track, {int maxPoints = kMaxSampledTrackPoints}) {
  if (maxPoints <= 0 || track.isEmpty) return const [];
  if (track.length <= maxPoints) return List<T>.of(track, growable: false);
  if (maxPoints == 1) return <T>[track.first];

  final lastIndex = track.length - 1;
  final divisor = maxPoints - 1;
  return List<T>.generate(
    maxPoints,
    (i) => track[(i * lastIndex / divisor).round()],
    growable: false,
  );
}

String _normalizePeakName(String raw) =>
    raw.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

bool _isSamePeakLocation(double latA, double lonA, double latB, double lonB) =>
    (latA - latB).abs() <= 0.002 && (lonA - lonB).abs() <= 0.002;

/// Detects `kind == 'peak'` summits within `<= 75 m` of sampled points along
/// [track], deduplicated by normalized name + coordinates and sorted highest
/// elevation first.
List<ClimbedPeak> detectPeaks(
  List<(double lat, double lon, double? ele)> track,
  OfflinePeakFinder finder, {
  DateTime? hikeDate,
  double maxRadiusM = kSummitDetectionRadiusM,
  int maxPoints = kMaxSampledTrackPoints,
}) {
  if (track.isEmpty) return const [];
  final sampled = sampleTrack(track, maxPoints: maxPoints);
  final effectiveDate =
      hikeDate ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

  final collected = <ClimbedPeak>[];
  for (final pt in sampled) {
    final lat = pt.$1;
    final lon = pt.$2;
    if (!lat.isFinite || !lon.isFinite) continue;

    final nearby = finder.queryWithinRadius(lat, lon, maxRadiusM: maxRadiusM);
    for (final entry in nearby) {
      if (entry.kind != 'peak') continue;
      collected.add(
        ClimbedPeak(
          name: entry.name.trim(),
          lat: entry.lat,
          lon: entry.lon,
          ele: entry.ele,
          firstDate: effectiveDate,
        ),
      );
    }
  }

  return mergeClimbedPeaks(collected);
}

/// Deduplicates [peaks] by normalized name + nearby coordinates (`<= ~200 m`),
/// keeping the earliest [ClimbedPeak.firstDate] and highest [ClimbedPeak.ele],
/// then sorts highest elevation first.
List<ClimbedPeak> mergeClimbedPeaks(Iterable<ClimbedPeak> peaks) {
  final byNormName = <String, List<ClimbedPeak>>{};

  for (final p in peaks) {
    final norm = _normalizePeakName(p.name);
    if (norm.isEmpty) continue;
    final bucket = byNormName.putIfAbsent(norm, () => <ClimbedPeak>[]);

    var matchedIndex = -1;
    for (var i = 0; i < bucket.length; i++) {
      final existing = bucket[i];
      if (_isSamePeakLocation(existing.lat, existing.lon, p.lat, p.lon)) {
        matchedIndex = i;
        break;
      }
    }

    if (matchedIndex == -1) {
      bucket.add(p);
    } else {
      final existing = bucket[matchedIndex];
      final preferNewMeta = p.ele > existing.ele;
      final earliest = p.firstDate.isBefore(existing.firstDate)
          ? p.firstDate
          : existing.firstDate;
      bucket[matchedIndex] = ClimbedPeak(
        name: preferNewMeta ? p.name : existing.name,
        lat: preferNewMeta ? p.lat : existing.lat,
        lon: preferNewMeta ? p.lon : existing.lon,
        ele: preferNewMeta ? p.ele : existing.ele,
        firstDate: earliest,
      );
    }
  }

  final merged = <ClimbedPeak>[
    for (final bucket in byNormName.values) ...bucket,
  ];
  merged.sort((a, b) {
    final cmpEle = b.ele.compareTo(a.ele);
    if (cmpEle != 0) return cmpEle;
    return a.name.compareTo(b.name);
  });
  return merged;
}
