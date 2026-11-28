import 'dart:typed_data';

import 'package:exif/exif.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/util/geo/geo_math.dart'
    show haversineMeters, projectPointOnSegment;
import 'package:hiiko/util/live/exif_photo_verifier.dart';

/// Default grace margin before [startedAt] and after [endedAt] when matching
/// photos taken during a tour.
const Duration kTourPhotoTimeMargin = Duration(minutes: 10);

/// Default maximum distance (meters) from the recorded GPX track for a photo's
/// EXIF GPS coordinates to match the tour.
const double kTourPhotoMaxTrackDistanceM = 500.0;

/// Parsed EXIF metadata relevant to tour photo selection.
class TourPhotoExif {
  const TourPhotoExif({
    this.rawDateTime,
    this.rawOffset,
    this.lat,
    this.lon,
  });

  final String? rawDateTime;
  final String? rawOffset;
  final double? lat;
  final double? lon;

  bool get hasAnyMetadata =>
      (rawDateTime != null && rawDateTime!.trim().isNotEmpty) ||
      (lat != null && lon != null);

  /// Resolves [rawDateTime] + [rawOffset] into a [DateTime].
  ///
  /// When [rawOffset] is absent (common on camera EXIF), interprets the
  /// wall-clock components in UTC when [referenceIsUtc] is `true` and in local
  /// time otherwise so comparisons against [startedAt]/[endedAt] match in the
  /// same clock frame.
  DateTime? resolveCapturedAt({required bool referenceIsUtc}) {
    final raw = rawDateTime?.trim();
    if (raw == null || raw.isEmpty) return null;
    final match = RegExp(
      r'^(\d{4}):(\d{2}):(\d{2})\s+(\d{2}):(\d{2}):(\d{2})$',
    ).firstMatch(raw);
    if (match == null) return null;

    final y = int.parse(match.group(1)!);
    final mo = int.parse(match.group(2)!);
    final d = int.parse(match.group(3)!);
    final hh = int.parse(match.group(4)!);
    final mm = int.parse(match.group(5)!);
    final ss = int.parse(match.group(6)!);

    final off = rawOffset?.trim();
    if (off != null && RegExp(r'^[+-]\d{2}:\d{2}$').hasMatch(off)) {
      final yStr = match.group(1)!;
      final moStr = match.group(2)!;
      final dStr = match.group(3)!;
      final hhStr = match.group(4)!;
      final mmStr = match.group(5)!;
      final ssStr = match.group(6)!;
      return DateTime.tryParse('$yStr-$moStr-${dStr}T$hhStr:$mmStr:$ssStr$off');
    }

    return referenceIsUtc
        ? DateTime.utc(y, mo, d, hh, mm, ss)
        : DateTime(y, mo, d, hh, mm, ss);
  }
}

double? _dmsToDecimal(IfdTag? dms, IfdTag? ref) {
  if (dms == null || ref == null) return null;
  final parts = dms.values.toList();
  if (parts.length < 3) return null;
  final d = parts[0];
  final m = parts[1];
  final s = parts[2];
  if (d is! Ratio || m is! Ratio || s is! Ratio) return null;
  if (d.denominator == 0 || m.denominator == 0 || s.denominator == 0) {
    return null;
  }

  var dd = d.toDouble() + m.toDouble() / 60.0 + s.toDouble() / 3600.0;
  final dir = ref.printable.trim().toUpperCase();
  if (dir == 'S' || dir == 'W') dd = -dd;
  return dd.isFinite ? dd : null;
}

/// Minimum distance in meters from `(lat, lon)` to the polyline [trackPoints].
/// Returns [double.infinity] when [trackPoints] is empty.
double minDistanceToTrackMeters(
  double lat,
  double lon,
  List<Geographic> trackPoints,
) {
  if (trackPoints.isEmpty) return double.infinity;
  if (trackPoints.length == 1) {
    final p = trackPoints.first;
    return haversineMeters(lat, lon, p.lat, p.lon);
  }

  var best = double.infinity;
  for (var i = 0; i < trackPoints.length - 1; i++) {
    final a = trackPoints[i];
    final b = trackPoints[i + 1];
    final proj = projectPointOnSegment(
      lat,
      lon,
      a.lat,
      a.lon,
      b.lat,
      b.lon,
      minCosLat: 0.05,
    );
    final dist = haversineMeters(lat, lon, proj.lat, proj.lon);
    if (dist < best) best = dist;
  }
  return best;
}

/// Extracts EXIF capture timestamp and GPS coordinates from [bytes].
Future<TourPhotoExif> extractTourPhotoExif(Uint8List bytes) async {
  try {
    final tags = await readExifFromBytes(bytes);
    if (tags.isEmpty) return const TourPhotoExif();

    final dtStr =
        (tags['EXIF DateTimeOriginal'] ??
                tags['EXIF DateTimeDigitized'] ??
                tags['Image DateTime'])
            ?.printable;
    final offStr =
        (tags['EXIF OffsetTimeOriginal'] ??
                tags['EXIF OffsetTimeDigitized'] ??
                tags['EXIF OffsetTime'])
            ?.printable;
    final lat = _dmsToDecimal(
      tags['GPS GPSLatitude'],
      tags['GPS GPSLatitudeRef'],
    );
    final lon = _dmsToDecimal(
      tags['GPS GPSLongitude'],
      tags['GPS GPSLongitudeRef'],
    );

    return TourPhotoExif(
      rawDateTime: dtStr,
      rawOffset: offStr,
      lat: lat,
      lon: lon,
    );
  } catch (_) {
    return const TourPhotoExif();
  }
}

/// Pure predicate checking whether [exif] falls within
/// `[startedAt - timeMargin, endedAt + timeMargin]` and within [maxDistanceM]
/// of [trackPoints].
bool isExifInTourWindow(
  TourPhotoExif exif, {
  required DateTime startedAt,
  required DateTime endedAt,
  required List<Geographic> trackPoints,
  Duration timeMargin = kTourPhotoTimeMargin,
  double maxDistanceM = kTourPhotoMaxTrackDistanceM,
}) {
  final lat = exif.lat;
  final lon = exif.lon;
  if (lat == null || lon == null || !lat.isFinite || !lon.isFinite) {
    return false;
  }
  if (trackPoints.isEmpty) return false;

  final capturedAt = exif.resolveCapturedAt(
    referenceIsUtc: startedAt.isUtc && endedAt.isUtc,
  );
  if (capturedAt == null) return false;

  final minTime = startedAt.toUtc().subtract(timeMargin);
  final maxTime = endedAt.toUtc().add(timeMargin);
  final capturedUtc = capturedAt.toUtc();
  if (capturedUtc.isBefore(minTime) || capturedUtc.isAfter(maxTime)) {
    return false;
  }

  final distM = minDistanceToTrackMeters(lat, lon, trackPoints);
  return distM <= maxDistanceM;
}

/// Convenience helper parsing EXIF from [bytes] and checking tour window match.
Future<bool> isPhotoBytesInTourWindow(
  Uint8List bytes, {
  required DateTime startedAt,
  required DateTime endedAt,
  required List<Geographic> trackPoints,
  Duration timeMargin = kTourPhotoTimeMargin,
  double maxDistanceM = kTourPhotoMaxTrackDistanceM,
}) async {
  final exif = await extractTourPhotoExif(bytes);
  return isExifInTourWindow(
    exif,
    startedAt: startedAt,
    endedAt: endedAt,
    trackPoints: trackPoints,
    timeMargin: timeMargin,
    maxDistanceM: maxDistanceM,
  );
}

/// Filters [candidates] to those whose EXIF timestamp falls in
/// `[startedAt - timeMargin, endedAt + timeMargin]` AND whose EXIF GPS
/// coordinates lie within [maxDistanceM] of [trackPoints].
Future<List<T>> selectPhotosInTourWindow<T>({
  required List<T> candidates,
  required Future<Uint8List> Function(T item) readBytes,
  required DateTime startedAt,
  required DateTime endedAt,
  required List<Geographic> trackPoints,
  Duration timeMargin = kTourPhotoTimeMargin,
  double maxDistanceM = kTourPhotoMaxTrackDistanceM,
}) async {
  if (candidates.isEmpty || trackPoints.isEmpty) return <T>[];
  final matched = <T>[];
  for (final item in candidates) {
    try {
      final bytes = await readBytes(item);
      if (await isPhotoBytesInTourWindow(
        bytes,
        startedAt: startedAt,
        endedAt: endedAt,
        trackPoints: trackPoints,
        timeMargin: timeMargin,
        maxDistanceM: maxDistanceM,
      )) {
        matched.add(item);
      }
    } catch (_) {
      // Unreadable candidate is skipped.
    }
  }
  return matched;
}

/// Strips EXIF metadata (including GPS coordinates and timestamps) and
/// normalizes orientation/dimensions via [verifyAndStripReportPhotoBytes].
///
/// [verifyAndStripReportPhotoBytes] never rejects older timestamps or far
/// coordinates — it only sets `photoVerified: false` while still baking
/// orientation, capping max dimension to 1280 px, clearing `exif`, and
/// re-encoding clean JPEG bytes.
Future<Uint8List> stripTourPhotoBytes(Uint8List rawBytes) async {
  final sanitized = await verifyAndStripReportPhotoBytes(
    rawBytes: rawBytes,
    pinLat: 0,
    pinLon: 0,
  );
  return sanitized.strippedJpegBytes;
}
