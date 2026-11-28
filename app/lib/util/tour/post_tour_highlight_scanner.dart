import 'dart:math' as math;
import 'dart:typed_data';

import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;
import 'package:hiiko/util/tour/photo_window.dart';

/// Matched photo candidate found along the recorded tour (`<= 50 m`, `J3-3`).
class PostTourPhotoCandidate {
  const PostTourPhotoCandidate({
    required this.id,
    this.path,
    required this.fileName,
    required this.lat,
    required this.lon,
    required this.ele,
    required this.alongTrackM,
    required this.distanceToTrackM,
    required this.capturedMonth,
    this.capturedAt,
    this.gpsVerified = true,
    required Future<Uint8List> Function() readBytes,
  }) : _readBytes = readBytes; // ignore: prefer_initializing_formals

  final String id;
  final String? path;
  final String fileName;
  final double lat;
  final double lon;
  final double ele;
  final double alongTrackM;
  final double distanceToTrackM;
  final int capturedMonth;
  final DateTime? capturedAt;
  final bool gpsVerified;
  final Future<Uint8List> Function() _readBytes;

  /// Reads the original photo bytes and strips sensitive EXIF metadata via
  /// [stripTourPhotoBytes] prior to upload or offline outbox queueing.
  Future<Uint8List> prepareStrippedBytes() async {
    final raw = await _readBytes();
    return stripTourPhotoBytes(raw);
  }
}

/// Clustered highlight proposal built from one or more nearby tour photos
/// (`<= 80 m` radius, `J3-3`).
class PostTourHighlightProposal {
  const PostTourHighlightProposal({
    required this.id,
    this.category = HighlightCategory.viewpoint,
    required this.lat,
    required this.lon,
    required this.ele,
    required this.alongTrackM,
    required this.capturedMonth,
    this.gpsVerified = true,
    required this.photos,
  });

  final String id;
  final HighlightCategory category;
  final double lat;
  final double lon;
  final double ele;
  final double alongTrackM;
  final int capturedMonth;
  final bool gpsVerified;
  final List<PostTourPhotoCandidate> photos;
}

/// Scans tour photos using EXIF timestamps and strict GPS proximity
/// (`<= 50 m`) to propose deduplicated community highlights (`J3-3`, `DJ-10`).
class PostTourHighlightScanner {
  const PostTourHighlightScanner._();

  static const double defaultMaxDistanceM = 50.0;
  static const double defaultClusterRadiusM = 80.0;

  /// Scans [candidates], keeps only photos within `[startedAt, endedAt]` (with
  /// [timeMargin]) and within [maxDistanceM] (`50 m`) of [trackPoints],
  /// computes `alongTrackM` + interpolated elevation, and clusters photos
  /// within [clusterRadiusM] (`80 m`) into [PostTourHighlightProposal]s.
  static Future<List<PostTourHighlightProposal>> scan<T>({
    required List<T> candidates,
    required Future<Uint8List> Function(T item) readBytes,
    String? Function(T item)? pathOf,
    String Function(T item)? fileNameOf,
    required DateTime startedAt,
    required DateTime endedAt,
    required List<Geographic> trackPoints,
    List<double?>? trackElevations,
    Duration timeMargin = kTourPhotoTimeMargin,
    double maxDistanceM = defaultMaxDistanceM,
    double clusterRadiusM = defaultClusterRadiusM,
    Future<TourPhotoExif> Function(Uint8List bytes)? exifExtractor,
  }) async {
    if (candidates.isEmpty || trackPoints.isEmpty) {
      return const <PostTourHighlightProposal>[];
    }

    final extractExif = exifExtractor ?? extractTourPhotoExif;
    final cumDistances = _cumulativeTrackDistances(trackPoints);
    final referenceIsUtc = startedAt.isUtc && endedAt.isUtc;
    final matched = <PostTourPhotoCandidate>[];

    for (var i = 0; i < candidates.length; i++) {
      final item = candidates[i];
      try {
        final rawBytes = await readBytes(item);
        if (rawBytes.isEmpty) continue;
        final exif = await extractExif(rawBytes);
        if (!isExifInTourWindow(
          exif,
          startedAt: startedAt,
          endedAt: endedAt,
          trackPoints: trackPoints,
          timeMargin: timeMargin,
          maxDistanceM: maxDistanceM,
        )) {
          continue;
        }

        final lat = exif.lat!;
        final lon = exif.lon!;
        final proj = _projectOntoTrack(
          lat: lat,
          lon: lon,
          trackPoints: trackPoints,
          cumDistances: cumDistances,
          trackElevations: trackElevations,
        );
        if (proj.distanceM > maxDistanceM) continue;

        final capturedAt = exif.resolveCapturedAt(
          referenceIsUtc: referenceIsUtc,
        );
        final month = (capturedAt?.month ?? startedAt.month).clamp(1, 12);
        final path = pathOf?.call(item);
        final fileName =
            fileNameOf?.call(item) ?? _defaultFileName(path, index: i);

        matched.add(
          PostTourPhotoCandidate(
            id: 'candidate-$i',
            path: path,
            fileName: fileName,
            lat: lat,
            lon: lon,
            ele: proj.ele,
            alongTrackM: proj.alongTrackM,
            distanceToTrackM: proj.distanceM,
            capturedMonth: month,
            capturedAt: capturedAt,
            gpsVerified: true,
            readBytes: () => readBytes(item),
          ),
        );
      } catch (_) {
        // Unreadable/corrupt photo candidate is skipped cleanly.
      }
    }

    if (matched.isEmpty) return const <PostTourHighlightProposal>[];

    matched.sort((a, b) {
      final alongCmp = a.alongTrackM.compareTo(b.alongTrackM);
      if (alongCmp != 0) return alongCmp;
      final ta = a.capturedAt?.millisecondsSinceEpoch ?? 0;
      final tb = b.capturedAt?.millisecondsSinceEpoch ?? 0;
      return ta.compareTo(tb);
    });

    return _clusterCandidates(matched, clusterRadiusM: clusterRadiusM);
  }

  static List<PostTourHighlightProposal> _clusterCandidates(
    List<PostTourPhotoCandidate> sorted, {
    required double clusterRadiusM,
  }) {
    final clusters = <List<PostTourPhotoCandidate>>[];

    for (final candidate in sorted) {
      var joined = false;
      for (final cluster in clusters) {
        final centroid = _centroidOf(cluster);
        final distM = _haversineM(
          centroid.lat,
          centroid.lon,
          candidate.lat,
          candidate.lon,
        );
        if (distM <= clusterRadiusM) {
          cluster.add(candidate);
          joined = true;
          break;
        }
      }
      if (!joined) {
        clusters.add(<PostTourPhotoCandidate>[candidate]);
      }
    }

    return List<PostTourHighlightProposal>.unmodifiable([
      for (var i = 0; i < clusters.length; i++)
        _buildProposal(index: i, photos: clusters[i]),
    ]);
  }

  static PostTourHighlightProposal _buildProposal({
    required int index,
    required List<PostTourPhotoCandidate> photos,
  }) {
    final centroid = _centroidOf(photos);
    return PostTourHighlightProposal(
      id: 'proposal-$index',
      category: HighlightCategory.viewpoint,
      lat: centroid.lat,
      lon: centroid.lon,
      ele: centroid.ele,
      alongTrackM: centroid.alongTrackM,
      capturedMonth: photos.first.capturedMonth,
      gpsVerified: photos.every((p) => p.gpsVerified),
      photos: List<PostTourPhotoCandidate>.unmodifiable(photos),
    );
  }

  static ({double lat, double lon, double ele, double alongTrackM}) _centroidOf(
    List<PostTourPhotoCandidate> photos,
  ) {
    final count = photos.length;
    var sumLat = 0.0;
    var sumLon = 0.0;
    var sumEle = 0.0;
    var sumAlong = 0.0;
    for (final p in photos) {
      sumLat += p.lat;
      sumLon += p.lon;
      sumEle += p.ele;
      sumAlong += p.alongTrackM;
    }
    return (
      lat: sumLat / count,
      lon: sumLon / count,
      ele: sumEle / count,
      alongTrackM: sumAlong / count,
    );
  }

  static List<double> _cumulativeTrackDistances(List<Geographic> trackPoints) {
    final cum = List<double>.filled(trackPoints.length, 0.0);
    for (var i = 1; i < trackPoints.length; i++) {
      final a = trackPoints[i - 1];
      final b = trackPoints[i];
      final hop = _haversineM(a.lat, a.lon, b.lat, b.lon);
      cum[i] = cum[i - 1] + (hop.isFinite ? hop : 0.0);
    }
    return cum;
  }

  static ({double distanceM, double alongTrackM, double ele})
  _projectOntoTrack({
    required double lat,
    required double lon,
    required List<Geographic> trackPoints,
    required List<double> cumDistances,
    List<double?>? trackElevations,
  }) {
    double? eleAt(int idx) {
      if (trackElevations == null || idx < 0 || idx >= trackElevations.length) {
        return null;
      }
      final val = trackElevations[idx];
      return val != null && val.isFinite ? val : null;
    }

    if (trackPoints.length == 1) {
      final p = trackPoints.first;
      return (
        distanceM: _haversineM(lat, lon, p.lat, p.lon),
        alongTrackM: 0.0,
        ele: eleAt(0) ?? 0.0,
      );
    }

    const metersPerDegLat = 111320.0;
    final metersPerDegLon =
        metersPerDegLat * math.max(0.05, math.cos(lat * math.pi / 180.0));

    var bestDist = double.infinity;
    var bestAlong = 0.0;
    var bestEle = 0.0;

    for (var i = 0; i < trackPoints.length - 1; i++) {
      final a = trackPoints[i];
      final b = trackPoints[i + 1];
      final ax = (a.lon - lon) * metersPerDegLon;
      final ay = (a.lat - lat) * metersPerDegLat;
      final bx = (b.lon - lon) * metersPerDegLon;
      final by = (b.lat - lat) * metersPerDegLat;
      final dx = bx - ax;
      final dy = by - ay;
      final lenSq = dx * dx + dy * dy;

      final t = lenSq <= 1e-9
          ? 0.0
          : (-(ax * dx + ay * dy) / lenSq).clamp(0.0, 1.0);
      final projLat = a.lat + t * (b.lat - a.lat);
      final projLon = a.lon + t * (b.lon - a.lon);
      final dist = _haversineM(lat, lon, projLat, projLon);

      if (dist < bestDist) {
        bestDist = dist;
        final span = cumDistances[i + 1] - cumDistances[i];
        bestAlong = cumDistances[i] + t * span;
        final eleA = eleAt(i);
        final eleB = eleAt(i + 1);
        if (eleA != null && eleB != null) {
          bestEle = eleA + t * (eleB - eleA);
        } else {
          bestEle = eleA ?? eleB ?? 0.0;
        }
      }
    }

    return (distanceM: bestDist, alongTrackM: bestAlong, ele: bestEle);
  }

  static double _haversineM(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) => haversineMeters(lat1, lon1, lat2, lon2);

  static String _defaultFileName(String? path, {required int index}) {
    if (path != null && path.trim().isNotEmpty) {
      final parts = path.split(RegExp(r'[/\\]'));
      final last = parts.isNotEmpty ? parts.last.trim() : '';
      if (last.isNotEmpty) return last;
    }
    return 'trailview_$index.jpg';
  }
}
