import 'dart:math' as math;

import 'package:gpx/gpx.dart' hide GpxReader;
import 'package:hiiko/util/gpx/activity_segment_classifier.dart';
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, haversineMeters;
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show GpsTrackCropper, TimedNavTrackPoint;

/// Non-destructive edit operation applied over a classified timeline (`CK-3`, `DK-3`).
enum TimelineOverrideAction { split, reclassify, exclude }

/// Single user override targeting a segment ID (`CK-3`).
class TimelineSegmentOverride {
  const TimelineSegmentOverride({
    required this.targetSegmentId,
    required this.action,
    this.splitAtPointIndex,
    this.newKind,
  });

  final String targetSegmentId;
  final TimelineOverrideAction action;
  final int? splitAtPointIndex;
  final ActivitySegmentKind? newKind;

  TimelineSegmentOverride copyWith({
    String? targetSegmentId,
    TimelineOverrideAction? action,
    int? splitAtPointIndex,
    ActivitySegmentKind? newKind,
  }) {
    return TimelineSegmentOverride(
      targetSegmentId: targetSegmentId ?? this.targetSegmentId,
      action: action ?? this.action,
      splitAtPointIndex: splitAtPointIndex ?? this.splitAtPointIndex,
      newKind: newKind ?? this.newKind,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TimelineSegmentOverride &&
        other.targetSegmentId == targetSegmentId &&
        other.action == action &&
        other.splitAtPointIndex == splitAtPointIndex &&
        other.newKind == newKind;
  }

  @override
  int get hashCode =>
      Object.hash(targetSegmentId, action, splitAtPointIndex, newKind);
}

/// Editable timeline entry wrapping a [ClassifiedActivitySegment] with an
/// exclusion flag (`CK-3`, `DK-3`).
class EditableTimelineSegment {
  const EditableTimelineSegment({
    required this.segment,
    this.isExcluded = false,
  });

  final ClassifiedActivitySegment segment;
  final bool isExcluded;

  String get id => segment.id;
  ActivitySegmentKind get kind => segment.kind;
  int get startIndex => segment.startIndex;
  int get endIndex => segment.endIndex;
  double get distanceM => segment.distanceM;
  double get elevationGainM => segment.elevationGainM;
  double get elevationLossM => segment.elevationLossM;
  Duration get duration => segment.duration;
  double get avgSpeedMps => segment.avgSpeedMps;
  double get maxSpeedMps => segment.maxSpeedMps;

  EditableTimelineSegment copyWith({
    ClassifiedActivitySegment? segment,
    bool? isExcluded,
  }) {
    return EditableTimelineSegment(
      segment: segment ?? this.segment,
      isExcluded: isExcluded ?? this.isExcluded,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is EditableTimelineSegment &&
        other.segment == segment &&
        other.isExcluded == isExcluded;
  }

  @override
  int get hashCode => Object.hash(segment, isExcluded);
}

/// Recalculated track totals and segment summary after timeline editing (`CK-3`).
class TrackTimelineMetrics {
  const TrackTimelineMetrics({
    required this.distanceM,
    required this.elevationGainM,
    required this.elevationLossM,
    required this.duration,
    required this.summary,
  });

  final double distanceM;
  final double elevationGainM;
  final double elevationLossM;
  final Duration duration;
  final ActivitySegmentSummary summary;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is TrackTimelineMetrics &&
        other.distanceM == distanceM &&
        other.elevationGainM == elevationGainM &&
        other.elevationLossM == elevationLossM &&
        other.duration == duration &&
        other.summary == summary;
  }

  @override
  int get hashCode => Object.hash(
    distanceM,
    elevationGainM,
    elevationLossM,
    duration,
    summary,
  );
}

/// Output of [TrackTimelineEditorEngine.buildEditedGpx] pairing the clean
/// exportable [Gpx] with recalculated [TrackTimelineMetrics].
class TrackTimelineBuildResult {
  const TrackTimelineBuildResult({
    required this.gpx,
    required this.metrics,
  });

  final Gpx gpx;
  final TrackTimelineMetrics metrics;
}

/// Non-destructive GPX timeline editor applying split, reclassify, and exclude
/// overrides without mutating the underlying base classification (`CK-3`, `DK-3`).
class TrackTimelineEditorEngine {
  const TrackTimelineEditorEngine._();

  /// Applies [overrides] sequentially over [base] segments using [points] for
  /// metric recalculation on split boundaries.
  static List<EditableTimelineSegment> applyOverrides(
    List<ClassifiedActivitySegment> base,
    List<TimedNavTrackPoint> points,
    List<TimelineSegmentOverride> overrides,
  ) {
    final editable = <EditableTimelineSegment>[
      for (final seg in base) EditableTimelineSegment(segment: seg),
    ];
    if (editable.isEmpty || overrides.isEmpty) {
      return List<EditableTimelineSegment>.unmodifiable(editable);
    }

    final edgeData = points.length >= 2 ? _EdgeData.compute(points) : null;

    for (final override in overrides) {
      final idx = editable.indexWhere(
        (e) => e.segment.id == override.targetSegmentId,
      );
      if (idx == -1) continue;

      final target = editable[idx];
      switch (override.action) {
        case TimelineOverrideAction.split:
          final splitIdx = override.splitAtPointIndex;
          if (splitIdx == null || edgeData == null) continue;
          final seg = target.segment;
          if (splitIdx <= seg.startIndex ||
              splitIdx >= seg.endIndex ||
              seg.startIndex < 0 ||
              seg.endIndex >= points.length) {
            continue;
          }
          final firstHalf = _recomputeSegment(
            id: '${seg.id}_a',
            kind: seg.kind,
            startIndex: seg.startIndex,
            endIndex: splitIdx,
            points: points,
            edgeData: edgeData,
          );
          final secondHalf = _recomputeSegment(
            id: '${seg.id}_b',
            kind: seg.kind,
            startIndex: splitIdx,
            endIndex: seg.endIndex,
            points: points,
            edgeData: edgeData,
          );
          editable.replaceRange(idx, idx + 1, <EditableTimelineSegment>[
            EditableTimelineSegment(
              segment: firstHalf,
              isExcluded: target.isExcluded,
            ),
            EditableTimelineSegment(
              segment: secondHalf,
              isExcluded: target.isExcluded,
            ),
          ]);
        case TimelineOverrideAction.reclassify:
          final newKind = override.newKind;
          if (newKind == null || newKind == target.segment.kind) continue;
          editable[idx] = target.copyWith(
            segment: target.segment.copyWith(kind: newKind),
          );
        case TimelineOverrideAction.exclude:
          if (!target.isExcluded) {
            editable[idx] = target.copyWith(isExcluded: true);
          }
      }
    }

    return List<EditableTimelineSegment>.unmodifiable(editable);
  }

  /// Summarizes all non-excluded segments in [segments].
  static ActivitySegmentSummary summarizeEditable(
    List<EditableTimelineSegment> segments, {
    bool hasValidSpeeds = true,
  }) {
    final kept = <ClassifiedActivitySegment>[
      for (final item in segments)
        if (!item.isExcluded) item.segment,
    ];
    if (kept.isEmpty) return ActivitySegmentSummary.empty;
    return ActivitySegmentClassifier.summarizeSegments(
      kept,
      hasValidSpeeds: hasValidSpeeds,
    );
  }

  /// Builds a clean exportable [Gpx] from [source] keeping all contiguous
  /// non-excluded [segments], splitting into separate `<trkseg>` blocks only
  /// when an excluded middle gap creates a discontinuity, and recalculating
  /// [TrackTimelineMetrics].
  ///
  /// Throws [ArgumentError] if no kept segments remain or fewer than 2 points
  /// would be exported.
  static TrackTimelineBuildResult buildEditedGpx(
    Gpx source,
    List<EditableTimelineSegment> segments,
    List<TimedNavTrackPoint> points,
  ) {
    if (points.length < 2) {
      throw ArgumentError.value(
        points.length,
        'points.length',
        'Track must contain at least 2 points.',
      );
    }

    final kept = <EditableTimelineSegment>[
      for (final item in segments)
        if (!item.isExcluded) item,
    ];
    if (kept.isEmpty) {
      throw ArgumentError('Cannot build GPX with all segments excluded.');
    }

    final usableSourceWpts = _usableTrackpoints(source);
    final useSourceWpts = usableSourceWpts.length == points.length;
    final edgeData = _EdgeData.compute(points);

    // Group contiguous kept segments into <trkseg> index ranges [start .. end].
    final trksegRanges = <({int startIndex, int endIndex})>[];
    var runStart = kept.first.startIndex.clamp(0, points.length - 1);
    var runEnd = kept.first.endIndex.clamp(0, points.length - 1);

    for (var i = 1; i < kept.length; i++) {
      final nextStart = kept[i].startIndex.clamp(0, points.length - 1);
      final nextEnd = kept[i].endIndex.clamp(0, points.length - 1);
      if (nextStart == runEnd) {
        runEnd = math.max(runEnd, nextEnd);
      } else {
        if (runEnd > runStart) {
          trksegRanges.add((startIndex: runStart, endIndex: runEnd));
        }
        runStart = nextStart;
        runEnd = nextEnd;
      }
    }
    if (runEnd > runStart) {
      trksegRanges.add((startIndex: runStart, endIndex: runEnd));
    }

    if (trksegRanges.isEmpty) {
      throw ArgumentError('Edited track must retain at least 2 points.');
    }

    var totalDistanceM = 0.0;
    var totalGainM = 0.0;
    var totalLossM = 0.0;
    var totalDurationMs = 0;

    final builtTrksegs = <Trkseg>[];
    final allKeptWpts = <Wpt>[];

    for (final range in trksegRanges) {
      final segWpts = <Wpt>[];
      for (var i = range.startIndex; i <= range.endIndex; i++) {
        final w = useSourceWpts
            ? _cloneWpt(usableSourceWpts[i])
            : _wptFromPoint(points[i]);
        segWpts.add(w);
        allKeptWpts.add(w);
      }
      builtTrksegs.add(Trkseg(trkpts: segWpts));

      final spanMetrics = _computeSpanTotals(
        range.startIndex,
        range.endIndex,
        points,
        edgeData,
      );
      totalDistanceM += spanMetrics.distanceM;
      totalGainM += spanMetrics.elevationGainM;
      totalLossM += spanMetrics.elevationLossM;
      totalDurationMs += spanMetrics.durationMs;
    }

    final firstTrk = source.trks.isNotEmpty ? source.trks.first : null;
    final editedTrk = Trk(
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
      trksegs: builtTrksegs,
    );

    final editedGpx = Gpx()
      ..version = source.version.isNotEmpty ? source.version : '1.1'
      ..creator = source.creator
      ..metadata = _cloneMetadata(source.metadata, allKeptWpts)
      ..wpts = [for (final w in source.wpts) _cloneWpt(w)]
      ..rtes = [for (final r in source.rtes) _cloneRte(r)]
      ..trks = [editedTrk]
      ..extensions = Map<String, Object>.of(source.extensions);

    final summary = summarizeEditable(
      kept,
      hasValidSpeeds: edgeData.hasValidTimestamps,
    );
    final metrics = TrackTimelineMetrics(
      distanceM: totalDistanceM,
      elevationGainM: totalGainM,
      elevationLossM: totalLossM,
      duration: Duration(milliseconds: totalDurationMs),
      summary: summary,
    );

    return TrackTimelineBuildResult(gpx: editedGpx, metrics: metrics);
  }

  static ClassifiedActivitySegment _recomputeSegment({
    required String id,
    required ActivitySegmentKind kind,
    required int startIndex,
    required int endIndex,
    required List<TimedNavTrackPoint> points,
    required _EdgeData edgeData,
  }) {
    final firstEdge = startIndex + 1;
    final lastEdge = endIndex;
    final span = _computeSpanTotals(startIndex, endIndex, points, edgeData);
    final duration = Duration(milliseconds: span.durationMs);
    final durationSec = span.durationMs / 1000.0;
    final avgSpeedMps =
        edgeData.hasValidTimestamps && durationSec > 0
            ? span.distanceM / durationSec
            : 0.0;

    var maxSpeedMps = 0.0;
    if (edgeData.hasValidTimestamps) {
      for (var e = firstEdge; e <= lastEdge; e++) {
        final s = edgeData.smoothedEdgeSpeed(
          e,
          minEdge: firstEdge,
          maxEdge: lastEdge,
        );
        if (s > maxSpeedMps &&
            s <= ActivitySegmentClassifier.kMaxPlausibleSpeedMps) {
          maxSpeedMps = s;
        }
      }
    }

    return ClassifiedActivitySegment(
      id: id,
      kind: kind,
      startIndex: startIndex,
      endIndex: endIndex,
      startDistanceM: edgeData.cumDistM[startIndex],
      endDistanceM: edgeData.cumDistM[endIndex],
      elevationGainM: span.elevationGainM,
      elevationLossM: span.elevationLossM,
      duration: duration,
      avgSpeedMps: avgSpeedMps,
      maxSpeedMps: maxSpeedMps,
    );
  }

  static ({
    double distanceM,
    double elevationGainM,
    double elevationLossM,
    int durationMs,
  })
  _computeSpanTotals(
    int startIndex,
    int endIndex,
    List<TimedNavTrackPoint> points,
    _EdgeData edgeData,
  ) {
    final distanceM = math.max(
      0.0,
      edgeData.cumDistM[endIndex] - edgeData.cumDistM[startIndex],
    );

    var gainM = 0.0;
    var lossM = 0.0;
    double? lastCommittedEle;
    for (var i = startIndex; i <= endIndex; i++) {
      final p = points[i];
      if (p.hasElevation && p.ele.isFinite) {
        if (lastCommittedEle == null) {
          lastCommittedEle = p.ele;
        } else {
          final delta = p.ele - lastCommittedEle;
          if (delta.abs() >= GpsTrackCropper.kElevationHysteresisM) {
            if (delta > 0) {
              gainM += delta;
            } else {
              lossM += -delta;
            }
            lastCommittedEle = p.ele;
          }
        }
      }
    }

    var durationMs = 0;
    if (edgeData.hasValidTimestamps) {
      for (var e = startIndex + 1; e <= endIndex; e++) {
        durationMs += edgeData.edgeDtMs[e];
      }
    }

    return (
      distanceM: distanceM,
      elevationGainM: gainM,
      elevationLossM: lossM,
      durationMs: durationMs,
    );
  }

  static List<Wpt> _usableTrackpoints(Gpx gpx) {
    return gpx.trks
        .expand((track) => track.trksegs)
        .expand((seg) => seg.trkpts)
        .where(hasUsablePosition)
        .toList(growable: false);
  }

  static Wpt _wptFromPoint(TimedNavTrackPoint p) => Wpt(
    lat: p.lat,
    lon: p.lon,
    ele: p.hasElevation && p.ele.isFinite ? p.ele : null,
    time: p.time,
  );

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

  static Metadata? _cloneMetadata(Metadata? m, List<Wpt> keptWpts) {
    if (m == null) return null;

    Bounds? updatedBounds;
    if (m.bounds != null && keptWpts.isNotEmpty) {
      var minLat = double.infinity;
      var maxLat = double.negativeInfinity;
      var minLon = double.infinity;
      var maxLon = double.negativeInfinity;
      for (final p in keptWpts) {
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

class _EdgeData {
  const _EdgeData({
    required this.hasValidTimestamps,
    required this.cumDistM,
    required this.edgeDistM,
    required this.edgeDtMs,
    required this.edgeDtSec,
    required this.rawSpeed,
  });

  final bool hasValidTimestamps;
  final List<double> cumDistM;
  final List<double> edgeDistM;
  final List<int> edgeDtMs;
  final List<double> edgeDtSec;
  final List<double> rawSpeed;

  static _EdgeData compute(List<TimedNavTrackPoint> points) {
    final n = points.length;
    final cumDistM = List<double>.filled(n, 0.0);
    final edgeDistM = List<double>.filled(n, 0.0);
    final edgeDtMs = List<int>.filled(n, 0);
    final edgeDtSec = List<double>.filled(n, 0.0);
    final rawSpeed = List<double>.filled(n, 0.0);

    cumDistM[0] = points[0].distanceM.isFinite ? points[0].distanceM : 0.0;
    var validTimedEdges = 0;

    for (var i = 1; i < n; i++) {
      final prev = points[i - 1];
      final curr = points[i];
      var d = haversineMeters(
        Wpt(lat: prev.lat, lon: prev.lon),
        Wpt(lat: curr.lat, lon: curr.lon),
      );
      if (!d.isFinite) {
        final fallback = curr.distanceM - prev.distanceM;
        d = fallback.isFinite && fallback > 0 ? fallback : 0.0;
      }
      edgeDistM[i] = d;
      cumDistM[i] = cumDistM[i - 1] + d;

      final tPrev = prev.time;
      final tCurr = curr.time;
      if (tPrev != null && tCurr != null) {
        final dtMs = tCurr.difference(tPrev).inMilliseconds;
        if (dtMs > 0) {
          edgeDtMs[i] = dtMs;
          final dt = dtMs / 1000.0;
          edgeDtSec[i] = dt;
          rawSpeed[i] = d / dt;
          validTimedEdges++;
        }
      }
    }

    return _EdgeData(
      hasValidTimestamps: validTimedEdges >= 2,
      cumDistM: cumDistM,
      edgeDistM: edgeDistM,
      edgeDtMs: edgeDtMs,
      edgeDtSec: edgeDtSec,
      rawSpeed: rawSpeed,
    );
  }

  double smoothedEdgeSpeed(int index, {required int minEdge, required int maxEdge}) {
    final lo = math.max(minEdge, index - 1);
    final hi = math.min(maxEdge, index + 1);
    var winDist = 0.0;
    var winDt = 0.0;
    for (var k = lo; k <= hi; k++) {
      winDist += edgeDistM[k];
      winDt += edgeDtSec[k];
    }
    final meanSpeed = winDt > 0 ? winDist / winDt : 0.0;
    if (index > minEdge && index < maxEdge) {
      final a = rawSpeed[index - 1];
      final b = rawSpeed[index];
      final c = rawSpeed[index + 1];
      final med = _median3(a, b, c);
      final max3 = math.max(a, math.max(b, c));
      return max3 > 2.5 * math.max(med, 1.0) ? med : meanSpeed;
    }
    return meanSpeed;
  }

  static double _median3(double a, double b, double c) {
    if ((a >= b && a <= c) || (a <= b && a >= c)) return a;
    if ((b >= a && b <= c) || (b <= a && b >= c)) return b;
    return c;
  }
}
