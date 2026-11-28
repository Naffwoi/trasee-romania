import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg;
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, parseGpxElevation;
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/sun_calc.dart';
import 'package:hiiko/util/trail/trail_shape.dart';

enum TrailTimeStatus { ok, tight, late }

class TrailTopPoint {
  final double lat;
  final double lon;
  final double? ele;

  const TrailTopPoint({
    required this.lat,
    required this.lon,
    this.ele,
  });
}

class TrailTimeCheck {
  final DateTime arriveTop;
  final DateTime finishAt;
  final DateTime sunset;
  final DateTime latestStart;
  final TrailTimeStatus status;
  final double topLat;
  final double topLon;
  final double? topEle;

  const TrailTimeCheck({
    required this.arriveTop,
    required this.finishAt,
    required this.sunset,
    required this.latestStart,
    required this.status,
    required this.topLat,
    required this.topLon,
    this.topEle,
  });
}

const Duration _kTightSunsetMargin = Duration(minutes: 30);

Gpx _normalizeTrackGpx(Gpx gpx) {
  final hasTrackPts = gpx.trks
      .expand((t) => t.trksegs)
      .expand((s) => s.trkpts)
      .any(hasUsablePosition);
  if (hasTrackPts) return gpx;

  final rtePts = gpx.rtes
      .expand((r) => r.rtepts)
      .where(hasUsablePosition)
      .toList();
  if (rtePts.isEmpty) return gpx;

  return Gpx()
    ..trks = [
      Trk(trksegs: [Trkseg(trkpts: rtePts)]),
    ];
}

({int index, double? ele}) _resolveTopPointIndex(
  Gpx normalizedGpx,
  int navPointCount,
) {
  // Match the exact source waypoint list used by extractNavTrackPoints so
  // indices align 1-to-1 with navPoints while preserving raw peak elevations.
  final allWpts = normalizedGpx.trks
      .expand((t) => t.trksegs)
      .expand((s) => s.trkpts)
      .where(hasUsablePosition)
      .toList();
  final withEle = allWpts
      .where((w) => parseGpxElevation(w.ele) != null)
      .toList();
  final hasElevation = withEle.length >= 2;
  final sourceWpts = hasElevation ? withEle : allWpts;

  if (hasElevation) {
    var topIdx = 0;
    var bestEle = parseGpxElevation(sourceWpts.first.ele)!;
    for (var i = 1; i < sourceWpts.length; i++) {
      final ele = parseGpxElevation(sourceWpts[i].ele)!;
      if (ele > bestEle) {
        bestEle = ele;
        topIdx = i;
      }
    }
    return (index: topIdx, ele: bestEle);
  }
  final topIdx = isLoop(normalizedGpx)
      ? navPointCount ~/ 2
      : navPointCount - 1;
  final singleEle = sourceWpts.isNotEmpty
      ? parseGpxElevation(sourceWpts[topIdx].ele)
      : null;
  return (index: topIdx, ele: singleEle);
}

TrailTopPoint? computeTrailTopPoint(Gpx? gpx) {
  if (gpx == null) return null;
  final normalizedGpx = _normalizeTrackGpx(gpx);
  final calc = EtaCalculator.fromGpx(normalizedGpx);
  final navPoints = calc.points;
  if (navPoints.isEmpty) return null;
  final resolved = _resolveTopPointIndex(normalizedGpx, navPoints.length);
  final topPoint = navPoints[resolved.index];
  return TrailTopPoint(
    lat: topPoint.lat,
    lon: topPoint.lon,
    ele: resolved.ele,
  );
}

TrailTimeCheck? computeTrailTimeCheck({
  required Gpx gpx,
  required DateTime now,
  double? displayDurationSec,
}) {
  final normalizedGpx = _normalizeTrackGpx(gpx);
  final calc = EtaCalculator.fromGpx(normalizedGpx);
  final navPoints = calc.points;
  if (navPoints.isEmpty) return null;

  final resolved = _resolveTopPointIndex(normalizedGpx, navPoints.length);
  final topPoint = navPoints[resolved.index];
  final topEle = resolved.ele;
  final finishPoint = navPoints.last;

  final sunTimes = getSunTimes(now, finishPoint.lat, finishPoint.lon);
  final rawSunset = sunTimes.sunset;
  if (rawSunset == null) return null;
  final sunset = now.isUtc ? rawSunset : rawSunset.toLocal();

  if (now.isAfter(sunset)) return null;

  final rawTotalSec = calc.baseSecondsAt(calc.totalDistanceM);
  final rawToTopSec = calc.baseSecondsAt(topPoint.distanceM);

  double totalSec;
  double toTopSec;
  if (displayDurationSec != null &&
      displayDurationSec.isFinite &&
      displayDurationSec > 0) {
    totalSec = displayDurationSec;
    if (rawTotalSec > 0) {
      toTopSec = displayDurationSec * (rawToTopSec / rawTotalSec);
    } else if (calc.totalDistanceM > 0) {
      toTopSec =
          displayDurationSec * (topPoint.distanceM / calc.totalDistanceM);
    } else {
      toTopSec = displayDurationSec;
    }
  } else {
    totalSec = rawTotalSec;
    toTopSec = rawToTopSec;
  }

  final totalDuration = Duration(seconds: totalSec.round());
  final toTopDuration = Duration(seconds: toTopSec.round());

  final arriveTop = now.add(toTopDuration);
  final finishAt = now.add(totalDuration);
  final latestStart = sunset.subtract(totalDuration);

  final TrailTimeStatus status;
  if (finishAt.isAfter(sunset)) {
    status = TrailTimeStatus.late;
  } else if (sunset.difference(finishAt) <= _kTightSunsetMargin) {
    status = TrailTimeStatus.tight;
  } else {
    status = TrailTimeStatus.ok;
  }

  return TrailTimeCheck(
    arriveTop: arriveTop,
    finishAt: finishAt,
    sunset: sunset,
    latestStart: latestStart,
    status: status,
    topLat: topPoint.lat,
    topLon: topPoint.lon,
    topEle: topEle,
  );
}
