import 'dart:math' as math;

import 'package:flutter/foundation.dart' show immutable;
import 'package:maplibre/maplibre.dart' show Geographic, SphericalGreatCircle;
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show SacHikingGrade;

export 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show SacHikingGrade;

/// Normalized ground/road surface classification along a route span.
enum RouteSurfaceKind {
  asphalt,
  paved,
  gravel,
  forestRoad,
  singletrack,
  alpinePath,
  screeRock,
  offGrid,
}

/// Normalized waytype classification along a route span.
enum RouteWayType {
  road,
  cycleway,
  forestTrack,
  footpath,
  hikingPath,
  mountainPath,
  alpinePath,
  offGrid,
}

/// Singletrack technical difficulty scale for MTB routes (`S0`..`S5`).
enum MtbSingletrackGrade {
  s0,
  s1,
  s2,
  s3,
  s4,
  s5;

  /// Uppercase short code (`S0`..`S5`).
  String get code => name.toUpperCase();
}

/// Physical effort classification derived from equivalent alpine distance
/// (`E = distanceKm + elevationGainM / 100`).
enum FitnessEffortLevel {
  f1,
  f2,
  f3;

  /// Uppercase short code (`F1`..`F3`).
  String get code => name.toUpperCase();
}

/// A contiguous route distance span sharing surface, waytype, and technical
/// grade metadata.
@immutable
class RouteTypedSpan {
  const RouteTypedSpan({
    required this.startDistanceM,
    required this.endDistanceM,
    required this.surface,
    required this.wayType,
    this.sacGrade,
    this.mtbGrade,
  });

  final double startDistanceM;
  final double endDistanceM;
  final RouteSurfaceKind surface;
  final RouteWayType wayType;
  final SacHikingGrade? sacGrade;
  final MtbSingletrackGrade? mtbGrade;

  double get lengthM =>
      (endDistanceM - startDistanceM).clamp(0.0, double.infinity);

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RouteTypedSpan &&
        other.startDistanceM == startDistanceM &&
        other.endDistanceM == endDistanceM &&
        other.surface == surface &&
        other.wayType == wayType &&
        other.sacGrade == sacGrade &&
        other.mtbGrade == mtbGrade;
  }

  @override
  int get hashCode => Object.hash(
    startDistanceM,
    endDistanceM,
    surface,
    wayType,
    sacGrade,
    mtbGrade,
  );

  @override
  String toString() =>
      'RouteTypedSpan($startDistanceM..$endDistanceM m, $surface, $wayType, '
      'sac=$sacGrade, mtb=$mtbGrade)';
}

/// Complementary dual route difficulty: physical effort (`F1`..`F3`) paired
/// with peak technical difficulty (`SAC T1..T6` for hiking, `MTB S0..S5` for
/// cycling).
@immutable
class DualRouteDifficulty {
  const DualRouteDifficulty({
    required this.fitnessLevel,
    this.maxSacGrade,
    this.maxMtbGrade,
  });

  final FitnessEffortLevel fitnessLevel;
  final SacHikingGrade? maxSacGrade;
  final MtbSingletrackGrade? maxMtbGrade;

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is DualRouteDifficulty &&
        other.fitnessLevel == fitnessLevel &&
        other.maxSacGrade == maxSacGrade &&
        other.maxMtbGrade == maxMtbGrade;
  }

  @override
  int get hashCode => Object.hash(fitnessLevel, maxSacGrade, maxMtbGrade);
}

/// Parses Valhalla `/trace_attributes` responses, infers deterministic offline
/// surface/waytype/SAC metadata from DEM geometry, and classifies dual
/// physical/technical route difficulty (`CJ-1`, `DJ-1`, `DJ-2`).
class RouteSurfaceWaytypeAnalyzer {
  const RouteSurfaceWaytypeAnalyzer._();

  /// Parses Valhalla `trace_attributes` JSON (`edges` array) into merged
  /// [RouteTypedSpan]s. Adjacent edges with identical `(surface, wayType,
  /// sacGrade, mtbGrade)` are coalesced into a single span.
  static List<RouteTypedSpan> parseValhallaEdges(
    Map<String, dynamic> json, {
    bool isCycling = false,
  }) {
    final rawEdges = json['edges'];
    if (rawEdges is! List || rawEdges.isEmpty) return const [];

    final spans = <RouteTypedSpan>[];
    var cumDistM = 0.0;

    for (final item in rawEdges) {
      if (item is! Map) continue;
      final rawLengthKm = (item['length'] as num?)?.toDouble();
      if (rawLengthKm == null || !rawLengthKm.isFinite || rawLengthKm <= 0) {
        continue;
      }

      final lengthM = rawLengthKm * 1000.0;
      final startM = cumDistM;
      final endM = cumDistM + lengthM;
      cumDistM = endM;

      final rawSurface = (item['surface'] as String?)?.trim().toLowerCase();
      final rawUse = (item['use'] as String?)?.trim().toLowerCase();
      final sacGrade = _parseSacScale(item['sac_scale']);
      final mtbGrade = _parseMtbScale(item['mtb_scale']);
      final bicycleNetwork = (item['bicycle_network'] as num?)?.toInt() ?? 0;

      final (surface, wayType) = _classifyValhallaEdge(
        rawSurface: rawSurface,
        rawUse: rawUse,
        sacGrade: sacGrade,
        mtbGrade: mtbGrade,
        bicycleNetwork: bicycleNetwork,
        isCycling: isCycling,
      );

      _appendOrMergeSpan(
        spans,
        startDistanceM: startM,
        endDistanceM: endM,
        surface: surface,
        wayType: wayType,
        sacGrade: sacGrade,
        mtbGrade: mtbGrade,
      );
    }

    return spans;
  }

  /// Deterministic offline fallback classifying route spans from coordinate
  /// geometry and optional DEM elevations when Valhalla `trace_attributes`
  /// is unavailable or the segment is explicitly off-grid.
  static List<RouteTypedSpan> inferFromGeometry(
    List<({double lat, double lon, double? ele})> points, {
    bool isOffGrid = false,
    bool isCycling = false,
  }) {
    if (points.length < 2) return const [];

    final spans = <RouteTypedSpan>[];
    var cumDistM = 0.0;

    for (var i = 1; i < points.length; i++) {
      final prev = points[i - 1];
      final cur = points[i];
      if (!prev.lat.isFinite ||
          !prev.lon.isFinite ||
          !cur.lat.isFinite ||
          !cur.lon.isFinite) {
        continue;
      }

      final segDist = SphericalGreatCircle(
        Geographic(lat: prev.lat, lon: prev.lon),
      ).distanceTo(Geographic(lat: cur.lat, lon: cur.lon));
      if (!segDist.isFinite || segDist <= 0.0) continue;

      final startM = cumDistM;
      final endM = cumDistM + segDist;
      cumDistM = endM;

      final hasEles =
          prev.ele != null &&
          cur.ele != null &&
          prev.ele!.isFinite &&
          cur.ele!.isFinite;
      final gradePct = hasEles
          ? ((cur.ele! - prev.ele!).abs() / segDist) * 100.0
          : 0.0;
      final refEleM = hasEles
          ? math.max(prev.ele!, cur.ele!)
          : (cur.ele != null && cur.ele!.isFinite
                ? cur.ele!
                : (prev.ele != null && prev.ele!.isFinite ? prev.ele! : null));

      final RouteSurfaceKind surface;
      final RouteWayType wayType;
      final SacHikingGrade? sacGrade;
      final MtbSingletrackGrade? mtbGrade;

      if (isOffGrid) {
        surface = RouteSurfaceKind.offGrid;
        wayType = RouteWayType.offGrid;
        sacGrade = null;
        mtbGrade = null;
      } else if (refEleM != null && refEleM >= 1950.0 && gradePct >= 22.0) {
        surface = RouteSurfaceKind.screeRock;
        wayType = RouteWayType.alpinePath;
        sacGrade = SacHikingGrade.t4;
        mtbGrade = isCycling ? MtbSingletrackGrade.s4 : null;
      } else if (refEleM != null && refEleM >= 1650.0 && gradePct >= 14.0) {
        surface = RouteSurfaceKind.alpinePath;
        wayType = RouteWayType.mountainPath;
        sacGrade = SacHikingGrade.t3;
        mtbGrade = isCycling ? MtbSingletrackGrade.s3 : null;
      } else if (refEleM != null &&
          hasEles &&
          gradePct < 6.0 &&
          refEleM < 1300.0) {
        surface = RouteSurfaceKind.forestRoad;
        wayType = RouteWayType.forestTrack;
        sacGrade = SacHikingGrade.t1;
        mtbGrade = isCycling ? MtbSingletrackGrade.s0 : null;
      } else {
        surface = RouteSurfaceKind.singletrack;
        wayType = RouteWayType.hikingPath;
        sacGrade = SacHikingGrade.t2;
        mtbGrade = isCycling ? MtbSingletrackGrade.s2 : null;
      }

      _appendOrMergeSpan(
        spans,
        startDistanceM: startM,
        endDistanceM: endM,
        surface: surface,
        wayType: wayType,
        sacGrade: sacGrade,
        mtbGrade: mtbGrade,
      );
    }

    return spans;
  }

  /// Classifies physical effort (`E = distanceKm + elevationGainM / 100`)
  /// alongside peak technical grade (`SAC T1..T6` or `MTB S0..S5`).
  static DualRouteDifficulty classifyDualDifficulty({
    required double distanceM,
    required double elevationGainM,
    required List<RouteTypedSpan> spans,
    bool isCycling = false,
  }) {
    final safeDistKm = distanceM.isFinite && distanceM > 0
        ? distanceM / 1000.0
        : 0.0;
    final safeGainM = elevationGainM.isFinite && elevationGainM > 0
        ? elevationGainM
        : 0.0;
    final effortIndex = safeDistKm + (safeGainM / 100.0);

    final FitnessEffortLevel fitnessLevel;
    if (effortIndex < 14.0) {
      fitnessLevel = FitnessEffortLevel.f1;
    } else if (effortIndex < 26.0) {
      fitnessLevel = FitnessEffortLevel.f2;
    } else {
      fitnessLevel = FitnessEffortLevel.f3;
    }

    if (isCycling) {
      MtbSingletrackGrade? maxMtb;
      for (final span in spans) {
        final grade = span.mtbGrade;
        if (grade != null && (maxMtb == null || grade.index > maxMtb.index)) {
          maxMtb = grade;
        }
      }
      return DualRouteDifficulty(
        fitnessLevel: fitnessLevel,
        maxMtbGrade: maxMtb,
      );
    }

    SacHikingGrade? maxSac;
    for (final span in spans) {
      final grade = span.sacGrade;
      if (grade != null && (maxSac == null || grade.index > maxSac.index)) {
        maxSac = grade;
      }
    }
    return DualRouteDifficulty(
      fitnessLevel: fitnessLevel,
      maxSacGrade: maxSac,
    );
  }

  static void _appendOrMergeSpan(
    List<RouteTypedSpan> spans, {
    required double startDistanceM,
    required double endDistanceM,
    required RouteSurfaceKind surface,
    required RouteWayType wayType,
    required SacHikingGrade? sacGrade,
    required MtbSingletrackGrade? mtbGrade,
  }) {
    if (spans.isNotEmpty) {
      final prev = spans.last;
      if (prev.surface == surface &&
          prev.wayType == wayType &&
          prev.sacGrade == sacGrade &&
          prev.mtbGrade == mtbGrade) {
        spans[spans.length - 1] = RouteTypedSpan(
          startDistanceM: prev.startDistanceM,
          endDistanceM: endDistanceM,
          surface: prev.surface,
          wayType: prev.wayType,
          sacGrade: prev.sacGrade,
          mtbGrade: prev.mtbGrade,
        );
        return;
      }
    }
    spans.add(
      RouteTypedSpan(
        startDistanceM: startDistanceM,
        endDistanceM: endDistanceM,
        surface: surface,
        wayType: wayType,
        sacGrade: sacGrade,
        mtbGrade: mtbGrade,
      ),
    );
  }

  static SacHikingGrade? _parseSacScale(Object? raw) {
    if (raw == null) return null;
    if (raw is int && raw >= 1 && raw <= 6) {
      return SacHikingGrade.values[raw - 1];
    }
    final normalized = raw.toString().trim().toLowerCase();
    return switch (normalized) {
      'hiking' || 't1' || '1' => SacHikingGrade.t1,
      'mountain_hiking' || 't2' || '2' => SacHikingGrade.t2,
      'demanding_mountain_hiking' || 't3' || '3' => SacHikingGrade.t3,
      'alpine_hiking' || 't4' || '4' => SacHikingGrade.t4,
      'demanding_alpine_hiking' || 't5' || '5' => SacHikingGrade.t5,
      'difficult_alpine_hiking' || 't6' || '6' => SacHikingGrade.t6,
      _ => null,
    };
  }

  static MtbSingletrackGrade? _parseMtbScale(Object? raw) {
    if (raw == null) return null;
    if (raw is num) {
      final idx = raw.toInt();
      if (idx >= 0 && idx < MtbSingletrackGrade.values.length) {
        return MtbSingletrackGrade.values[idx];
      }
      return null;
    }
    final normalized = raw.toString().trim().toLowerCase();
    return switch (normalized) {
      '0' || 's0' => MtbSingletrackGrade.s0,
      '1' || 's1' => MtbSingletrackGrade.s1,
      '2' || 's2' => MtbSingletrackGrade.s2,
      '3' || 's3' => MtbSingletrackGrade.s3,
      '4' || 's4' => MtbSingletrackGrade.s4,
      '5' || 's5' => MtbSingletrackGrade.s5,
      _ => null,
    };
  }

  static bool _isRoadUse(String? use) => switch (use) {
    'road' ||
    'ramp' ||
    'turn_channel' ||
    'living_street' ||
    'service_road' ||
    'driveway' ||
    'alley' ||
    'parking_aisle' ||
    'culdesac' ||
    'drive_through' ||
    'emergency_access' => true,
    _ => false,
  };

  static bool _isRockSurface(String? surface) => switch (surface) {
    'rock' ||
    'scree' ||
    'stone' ||
    'bare_rock' ||
    'pebblestone' => true,
    _ => false,
  };

  static (RouteSurfaceKind, RouteWayType) _classifyValhallaEdge({
    required String? rawSurface,
    required String? rawUse,
    required SacHikingGrade? sacGrade,
    required MtbSingletrackGrade? mtbGrade,
    required int bicycleNetwork,
    required bool isCycling,
  }) {
    final isTrack = rawUse == 'track';
    final isCyclewayUse = rawUse == 'cycleway';
    final isFootUse =
        rawUse == 'footway' ||
        rawUse == 'sidewalk' ||
        rawUse == 'pedestrian' ||
        rawUse == 'steps';
    final isTrailUse =
        rawUse == 'path' ||
        rawUse == 'hiking' ||
        rawUse == 'mountain_bike' ||
        rawUse == 'bridleway';

    final RouteWayType wayType;
    if (isCyclewayUse || (isCycling && bicycleNetwork > 0 && !isTrack)) {
      wayType = RouteWayType.cycleway;
    } else if (isTrack) {
      wayType = RouteWayType.forestTrack;
    } else if (sacGrade != null && sacGrade.index >= SacHikingGrade.t4.index) {
      wayType = RouteWayType.alpinePath;
    } else if (sacGrade == SacHikingGrade.t3) {
      wayType = RouteWayType.mountainPath;
    } else if (isTrailUse || sacGrade != null || mtbGrade != null) {
      wayType = RouteWayType.hikingPath;
    } else if (isFootUse) {
      wayType = RouteWayType.footpath;
    } else if (_isRoadUse(rawUse)) {
      wayType = RouteWayType.road;
    } else {
      wayType = RouteWayType.hikingPath;
    }

    final RouteSurfaceKind surface;
    if (rawSurface == 'asphalt' ||
        rawSurface == 'paved_smooth' ||
        (rawSurface == 'paved' && _isRoadUse(rawUse))) {
      surface = RouteSurfaceKind.asphalt;
    } else if (rawSurface == 'paved' ||
        rawSurface == 'paved_rough' ||
        rawSurface == 'concrete' ||
        rawSurface == 'paving_stones' ||
        rawSurface == 'cobblestone') {
      surface = RouteSurfaceKind.paved;
    } else if (_isRockSurface(rawSurface)) {
      surface = RouteSurfaceKind.screeRock;
    } else if (isTrack) {
      surface = RouteSurfaceKind.forestRoad;
    } else if (rawSurface == 'gravel' ||
        rawSurface == 'fine_gravel' ||
        rawSurface == 'compacted') {
      surface = RouteSurfaceKind.gravel;
    } else if (sacGrade != null && sacGrade.index >= SacHikingGrade.t3.index) {
      surface = RouteSurfaceKind.alpinePath;
    } else if (rawSurface == 'dirt' ||
        rawSurface == 'earth' ||
        rawSurface == 'grass' ||
        rawSurface == 'mud' ||
        rawSurface == 'sand' ||
        rawSurface == 'wood' ||
        isTrailUse ||
        mtbGrade != null) {
      surface = RouteSurfaceKind.singletrack;
    } else if (_isRoadUse(rawUse) || isCyclewayUse) {
      surface = RouteSurfaceKind.asphalt;
    } else if (isFootUse) {
      surface = RouteSurfaceKind.paved;
    } else {
      surface = RouteSurfaceKind.singletrack;
    }

    return (surface, wayType);
  }
}
