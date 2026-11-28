import 'dart:math' as math;

import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, haversineMeters, parseGpxElevation;
import 'package:hiiko/util/navigation/eta_calculator.dart'
    show NavTrackPoint;

/// [NavTrackPoint] carrying the original GPX `<time>` timestamp and whether a
/// finite `<ele>` tag was present on the source `<trkpt>`.
///
/// Subtypes [NavTrackPoint] so [GpsTrackCropper.extractTrackPoints] satisfies
/// every `List<NavTrackPoint>` signature in contract `CI-6` while keeping 1:1
/// index parity with [GpsTrackCropper.cropGpx] and preserving raw elevation and
/// timestamps.
class TimedNavTrackPoint extends NavTrackPoint {
  const TimedNavTrackPoint({
    required super.lat,
    required super.lon,
    required super.ele,
    required super.distanceM,
    required super.gradePct,
    this.time,
    this.hasElevation = true,
  });

  final DateTime? time;
  final bool hasElevation;
}

/// Auto-detected vehicle tail at the end of a recorded hike (`CI-6`, `DI-11`).
class VehicleTailSuggestion {
  const VehicleTailSuggestion({
    required this.suggestedEndIndex,
    required this.vehicleDuration,
    required this.maxDetectedSpeedMps,
  });

  final int suggestedEndIndex;
  final Duration vehicleDuration;
  final double maxDetectedSpeedMps;
}

/// Recalculated metrics for a candidate `[startIndex .. endIndex]` slice (`CI-6`).
class TrackCropPreview {
  const TrackCropPreview({
    required this.startIndex,
    required this.endIndex,
    required this.distanceM,
    required this.elevationGainM,
    required this.duration,
    this.elevationLossM = 0.0,
  });

  final int startIndex;
  final int endIndex;
  final double distanceM;
  final double elevationGainM;
  final double elevationLossM;
  final Duration duration;
}

/// Offline GPX track cropper & vehicle-tail detector (`CI-6`, `DI-11`).
class GpsTrackCropper {
  const GpsTrackCropper._();

  /// Matches `NavigationStatsNotifier.kAltitudeNoiseFloorMeters` (2.0 m).
  static const double kElevationHysteresisM = 2.0;

  /// Maximum idle/parking tail at the very end of the recording after which a
  /// high-speed segment is still considered the recording's end.
  static const Duration _kMaxEndParkingTail = Duration(seconds: 60);

  /// Brief red-light / intersection pause tolerated inside a sustained drive.
  static const Duration _kMaxTrafficPauseGap = Duration(seconds: 30);

  /// Extracts usable trackpoints from [source] with cumulative haversine
  /// distance, raw elevation, local grade, and timestamps, preserving 1:1 index
  /// alignment with [cropGpx].
  static List<TimedNavTrackPoint> extractTrackPoints(Gpx source) {
    final wpts = _usableTrackpoints(source);
    if (wpts.isEmpty) return const <TimedNavTrackPoint>[];

    final n = wpts.length;
    final dists = List<double>.filled(n, 0.0);
    final eles = List<double>.filled(n, 0.0);
    final hasEle = List<bool>.filled(n, false);

    double lastValidEle = 0.0;
    for (var i = 0; i < n; i++) {
      final w = wpts[i];
      final parsedEle = parseGpxElevation(w.ele);
      if (parsedEle != null) {
        eles[i] = parsedEle;
        hasEle[i] = true;
        lastValidEle = parsedEle;
      } else {
        eles[i] = lastValidEle;
        hasEle[i] = false;
      }
      if (i > 0) {
        final hop = haversineMeters(wpts[i - 1], w);
        dists[i] = dists[i - 1] + (hop.isFinite ? hop : 0.0);
      }
    }

    return List<TimedNavTrackPoint>.generate(n, (i) {
      var gradePct = 0.0;
      if (i > 0) {
        final dDist = dists[i] - dists[i - 1];
        if (dDist > 0.5 && hasEle[i] && hasEle[i - 1]) {
          gradePct = ((eles[i] - eles[i - 1]) / dDist) * 100.0;
        }
      }
      return TimedNavTrackPoint(
        lat: wpts[i].lat!,
        lon: wpts[i].lon!,
        ele: eles[i],
        distanceM: dists[i],
        gradePct: gradePct,
        time: wpts[i].time,
        hasElevation: hasEle[i],
      );
    }, growable: false);
  }

  /// Detects if the user forgot to stop recording after getting into a vehicle
  /// at the end of a hike (`speed > 5.5 m/s` sustained for `>= 90s` reaching
  /// within the final minute of the recording).
  static VehicleTailSuggestion? detectVehicleTail(
    List<NavTrackPoint> points, {
    double speedThresholdMps = 5.5,
    Duration minSustainedDuration = const Duration(seconds: 90),
    List<DateTime?>? timestamps,
  }) {
    final n = points.length;
    if (n < 3) return null;

    final times = List<DateTime?>.generate(
      n,
      (i) => _resolveTime(points[i], timestamps, i),
      growable: false,
    );

    final lastTime = times[n - 1];
    if (lastTime == null) return null;

    // Segment distance & dt for step i (from i - 1 to i), indices 1 .. n - 1.
    final segDist = List<double>.filled(n, 0.0);
    final segDtSec = List<double>.filled(n, 0.0);
    final rawSpeed = List<double>.filled(n, 0.0);

    var validTimedSegments = 0;
    for (var i = 1; i < n; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      final d = haversineMeters(
        Wpt(lat: prev.lat, lon: prev.lon),
        Wpt(lat: curr.lat, lon: curr.lon),
      );
      segDist[i] = d.isFinite ? d : 0.0;

      final tPrev = times[i - 1];
      final tCurr = times[i];
      if (tPrev != null && tCurr != null) {
        final dt = tCurr.difference(tPrev).inMilliseconds / 1000.0;
        if (dt > 0) {
          segDtSec[i] = dt;
          rawSpeed[i] = segDist[i] / dt;
          validTimedSegments++;
        }
      }
    }
    if (validTimedSegments < 2) return null;

    // 3-segment sliding average to suppress a single isolated GPS spike.
    // A single-segment speed jump surrounded by slow walking segments is capped
    // via median-of-3 when surrounded on both sides so 1 teleport glitch cannot
    // inflate adjacent segments into a fake high-speed run.
    final smoothSpeed = List<double>.filled(n, 0.0);
    for (var i = 1; i < n; i++) {
      final lo = math.max(1, i - 1);
      final hi = math.min(n - 1, i + 1);
      var winDist = 0.0;
      var winDt = 0.0;
      for (var k = lo; k <= hi; k++) {
        winDist += segDist[k];
        winDt += segDtSec[k];
      }
      final meanSpeed = winDt > 0 ? winDist / winDt : 0.0;
      if (i > 1 && i < n - 1) {
        final med = _median3(rawSpeed[i - 1], rawSpeed[i], rawSpeed[i + 1]);
        // If median is below threshold while mean was pulled up by a single
        // outlier spike, trust the median; otherwise use the 3-point mean.
        smoothSpeed[i] = med <= speedThresholdMps
            ? math.min(meanSpeed, med)
            : meanSpeed;
      } else {
        smoothSpeed[i] = meanSpeed;
      }
    }

    // Find the latest fast segment near the end of the track.
    var tailEndSeg = -1;
    for (var i = n - 1; i >= 1; i--) {
      if (smoothSpeed[i] > speedThresholdMps) {
        tailEndSeg = i;
        break;
      }
    }
    if (tailEndSeg < 1) return null;

    final tailEndTime = times[tailEndSeg];
    if (tailEndTime == null ||
        lastTime.difference(tailEndTime) > _kMaxEndParkingTail) {
      return null;
    }

    // Walk backwards from tailEndSeg across sustained vehicle speeds, bridging
    // brief traffic pauses (<= 30s) if preceded by at least 15s of driving.
    var tailStartSeg = tailEndSeg;
    var idx = tailEndSeg - 1;
    while (idx >= 1) {
      if (smoothSpeed[idx] > speedThresholdMps) {
        tailStartSeg = idx;
        idx--;
        continue;
      }

      // Check if this slow dip is just a brief traffic stop inside a longer drive.
      final pauseEndTime = times[idx];
      var probe = idx - 1;
      var bridgedSeg = -1;
      while (probe >= 1 && pauseEndTime != null && times[probe] != null) {
        if (pauseEndTime.difference(times[probe]!) > _kMaxTrafficPauseGap) {
          break;
        }
        if (smoothSpeed[probe] > speedThresholdMps) {
          // Require >= 15s of fast driving immediately preceding the pause.
          var fastStart = probe;
          while (fastStart > 1 && smoothSpeed[fastStart - 1] > speedThresholdMps) {
            fastStart--;
          }
          final tFastEnd = times[probe];
          final tFastStart = times[fastStart - 1];
          if (tFastEnd != null &&
              tFastStart != null &&
              tFastEnd.difference(tFastStart) >= const Duration(seconds: 15)) {
            bridgedSeg = fastStart;
          }
          break;
        }
        probe--;
      }

      if (bridgedSeg != -1) {
        tailStartSeg = bridgedSeg;
        idx = bridgedSeg - 1;
      } else {
        break;
      }
    }

    // Refine boundary forward across any leading slow segment pulled up by the
    // 3-point window so suggestedEndIndex lands right at the vehicle transition.
    while (tailStartSeg < tailEndSeg &&
        rawSpeed[tailStartSeg] <= speedThresholdMps) {
      tailStartSeg++;
    }

    final suggestedEndIndex = tailStartSeg - 1;
    // Must leave at least 2 hike points [0 .. suggestedEndIndex].
    if (suggestedEndIndex < 1) return null;

    final transitionTime = times[suggestedEndIndex];
    if (transitionTime == null) return null;

    final sustainedDriveDuration = tailEndTime.difference(transitionTime);
    if (sustainedDriveDuration < minSustainedDuration) {
      return null;
    }

    // Verify overall average speed across the sustained drive block exceeds threshold.
    var driveDistM = 0.0;
    var maxSpeedMps = 0.0;
    for (var i = tailStartSeg; i <= tailEndSeg; i++) {
      driveDistM += segDist[i];
      if (smoothSpeed[i] > maxSpeedMps) maxSpeedMps = smoothSpeed[i];
      if (rawSpeed[i] > maxSpeedMps) maxSpeedMps = rawSpeed[i];
    }
    final driveSeconds = sustainedDriveDuration.inMilliseconds / 1000.0;
    if (driveSeconds <= 0 || (driveDistM / driveSeconds) <= speedThresholdMps) {
      return null;
    }

    final totalTailDuration = lastTime.difference(transitionTime);
    if (totalTailDuration < minSustainedDuration) {
      return null;
    }

    return VehicleTailSuggestion(
      suggestedEndIndex: suggestedEndIndex,
      vehicleDuration: totalTailDuration,
      maxDetectedSpeedMps: maxSpeedMps,
    );
  }

  /// Computes preview metrics (`distanceM`, `elevationGainM` with 2 m
  /// hysteresis, and `duration`) for `[startIndex .. endIndex]` inclusive.
  ///
  /// Throws [ArgumentError] if [points] has fewer than 2 points; clamps
  /// [startIndex] and [endIndex] so at least 2 points always remain.
  static TrackCropPreview preview(
    List<NavTrackPoint> points,
    int startIndex,
    int endIndex, {
    List<DateTime?>? timestamps,
  }) {
    final n = points.length;
    if (n < 2) {
      throw ArgumentError.value(
        n,
        'points.length',
        'Track must contain at least 2 points to preview crop.',
      );
    }

    final clampedStart = startIndex.clamp(0, n - 2);
    final clampedEnd = endIndex.clamp(clampedStart + 1, n - 1);

    var distanceM = 0.0;
    var elevationGainM = 0.0;
    var elevationLossM = 0.0;
    double? lastCommittedEle;

    DateTime? firstTime;
    DateTime? lastTime;

    for (var i = clampedStart; i <= clampedEnd; i++) {
      final p = points[i];
      if (i > clampedStart) {
        final prev = points[i - 1];
        final hop = haversineMeters(
          Wpt(lat: prev.lat, lon: prev.lon),
          Wpt(lat: p.lat, lon: p.lon),
        );
        if (hop.isFinite) {
          distanceM += hop;
        }
      }

      final hasEle = p is TimedNavTrackPoint ? p.hasElevation : p.ele.isFinite;
      if (hasEle && p.ele.isFinite) {
        if (lastCommittedEle == null) {
          lastCommittedEle = p.ele;
        } else {
          final delta = p.ele - lastCommittedEle;
          if (delta.abs() >= kElevationHysteresisM) {
            if (delta > 0) {
              elevationGainM += delta;
            } else {
              elevationLossM += -delta;
            }
            lastCommittedEle = p.ele;
          }
        }
      }

      final t = _resolveTime(p, timestamps, i);
      if (t != null) {
        firstTime ??= t;
        lastTime = t;
      }
    }

    var duration = Duration.zero;
    if (firstTime != null && lastTime != null) {
      final diff = lastTime.difference(firstTime);
      if (!diff.isNegative) {
        duration = diff;
      }
    }

    return TrackCropPreview(
      startIndex: clampedStart,
      endIndex: clampedEnd,
      distanceM: distanceM,
      elevationGainM: elevationGainM,
      elevationLossM: elevationLossM,
      duration: duration,
    );
  }

  /// Clones [source] and replaces its track segments with the cropped slice
  /// `[startIndex .. endIndex]` inclusive, preserving GPX 1.1 `<metadata>`,
  /// `<wpt>`, `<name>`, `<ele>`, and `<time>`.
  ///
  /// Throws [ArgumentError] if fewer than 2 points would remain.
  static Gpx cropGpx(Gpx source, int startIndex, int endIndex) {
    final usable = _usableTrackpoints(source);
    if (usable.length < 2) {
      throw ArgumentError.value(
        usable.length,
        'source',
        'Cannot crop GPX track with fewer than 2 usable points.',
      );
    }
    if (startIndex < 0 ||
        endIndex >= usable.length ||
        endIndex - startIndex < 1) {
      throw ArgumentError(
        'Invalid crop range [$startIndex..$endIndex] for ${usable.length} '
        'points: cropped track must retain at least 2 points.',
      );
    }

    final slicedWpts = [
      for (var i = startIndex; i <= endIndex; i++) _cloneWpt(usable[i]),
    ];

    final firstTrk = source.trks.isNotEmpty ? source.trks.first : null;
    final croppedTrk = Trk(
      name: firstTrk?.name,
      cmt: firstTrk?.cmt,
      desc: firstTrk?.desc,
      src: firstTrk?.src,
      links: firstTrk != null ? List<Link>.of(firstTrk.links) : <Link>[],
      number: firstTrk?.number,
      type: firstTrk?.type,
      extensions: firstTrk != null
          ? Map<String, Object>.of(firstTrk.extensions)
          : <String, Object>{},
      trksegs: [Trkseg(trkpts: slicedWpts)],
    );

    final cloned = Gpx()
      ..version = source.version.isNotEmpty ? source.version : '1.1'
      ..creator = source.creator
      ..metadata = _cloneMetadata(source.metadata, slicedWpts)
      ..wpts = [for (final w in source.wpts) _cloneWpt(w)]
      ..rtes = [for (final r in source.rtes) _cloneRte(r)]
      ..trks = [croppedTrk]
      ..extensions = Map<String, Object>.of(source.extensions);

    return cloned;
  }

  static List<Wpt> _usableTrackpoints(Gpx gpx) {
    return gpx.trks
        .expand((track) => track.trksegs)
        .expand((seg) => seg.trkpts)
        .where(hasUsablePosition)
        .toList(growable: false);
  }

  static DateTime? _resolveTime(
    NavTrackPoint p,
    List<DateTime?>? timestamps,
    int index,
  ) {
    if (timestamps != null && index >= 0 && index < timestamps.length) {
      final explicit = timestamps[index];
      if (explicit != null) return explicit;
    }
    if (p is TimedNavTrackPoint) {
      return p.time;
    }
    return null;
  }

  static double _median3(double a, double b, double c) {
    if ((a >= b && a <= c) || (a <= b && a >= c)) return a;
    if ((b >= a && b <= c) || (b <= a && b >= c)) return b;
    return c;
  }

  static Wpt _cloneWpt(Wpt p) => Wpt(
    lat: p.lat,
    lon: p.lon,
    ele: p.ele,
    time: p.time,
    magvar: p.magvar,
    geoidheight: p.geoidheight,
    name: p.name,
    cmt: p.cmt,
    desc: p.desc,
    src: p.src,
    links: List<Link>.of(p.links),
    sym: p.sym,
    type: p.type,
    fix: p.fix,
    sat: p.sat,
    hdop: p.hdop,
    vdop: p.vdop,
    pdop: p.pdop,
    ageofdgpsdata: p.ageofdgpsdata,
    dgpsid: p.dgpsid,
    extensions: Map<String, Object>.of(p.extensions),
  );

  static Rte _cloneRte(Rte r) => Rte(
    name: r.name,
    cmt: r.cmt,
    desc: r.desc,
    src: r.src,
    links: List<Link>.of(r.links),
    number: r.number,
    type: r.type,
    extensions: Map<String, Object>.of(r.extensions),
    rtepts: [for (final p in r.rtepts) _cloneWpt(p)],
  );

  static Metadata? _cloneMetadata(Metadata? m, List<Wpt> slicedWpts) {
    if (m == null) return null;

    Bounds? updatedBounds;
    if (m.bounds != null && slicedWpts.isNotEmpty) {
      var minLat = double.infinity;
      var maxLat = double.negativeInfinity;
      var minLon = double.infinity;
      var maxLon = double.negativeInfinity;
      for (final p in slicedWpts) {
        if (p.lat != null && p.lon != null) {
          minLat = math.min(minLat, p.lat!);
          maxLat = math.max(maxLat, p.lat!);
          minLon = math.min(minLon, p.lon!);
          maxLon = math.max(maxLon, p.lon!);
        }
      }
      if (minLat.isFinite && maxLat.isFinite) {
        updatedBounds = Bounds(
          minlat: minLat,
          minlon: minLon,
          maxlat: maxLat,
          maxlon: maxLon,
        );
      }
    }

    return Metadata(
      name: m.name,
      desc: m.desc,
      author: m.author,
      copyright: m.copyright,
      links: List<Link>.of(m.links),
      time: m.time,
      keywords: m.keywords,
      bounds: updatedBounds,
      extensions: Map<String, Object>.of(m.extensions),
    );
  }
}
