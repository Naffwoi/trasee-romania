import 'package:hiiko/util/geo/geo_math.dart' show haversineMeters;

export 'package:hiiko/util/geo/geo_math.dart' show LocalFrame;

/// One GPS fix as it came from the position source, with the fix's OWN time.
class NavFix {
  const NavFix({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.time,
    this.speedMps,
    this.courseDeg,
    this.altitudeM,
    this.verticalAccuracyM,
  });

  final double lat;
  final double lon;
  final double accuracyM;
  final DateTime time; // time of the fix, never DateTime.now()
  final double? speedMps;
  final double? courseDeg;
  final double? altitudeM;
  final double? verticalAccuracyM;

  /// False when any of lat/lon/accuracy is NaN, infinite or out of range
  /// (|lat| > 90, |lon| > 180, accuracy <= 0).
  bool get isValid =>
      lat.isFinite &&
      lon.isFinite &&
      accuracyM.isFinite &&
      lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      accuracyM > 0;
}

/// Output of the step-aided Kalman filter (A7). This is "where the user is".
class FilteredFix {
  const FilteredFix({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.time,
    required this.speedMps,
    required this.stationary,
    this.courseDeg,
    this.altitudeM,
    this.verticalAccuracyM,
    this.isWarmup = false,
    this.displayLat,
    this.displayLon,
  });

  final double lat;
  final double lon;
  final double accuracyM; // 1-sigma from the filter covariance, >= 3 m
  final DateTime time;
  final double speedMps; // 0 when stationary
  final bool stationary; // zero-velocity state
  final double? courseDeg; // direction of travel, null when speed < 0.5 m/s
  final double? altitudeM; // barometer (A8) when present, else DEM, else null
  final double? verticalAccuracyM;
  final bool isWarmup; // true while ColdStartWarmupGate has not confirmed lock
  final double? displayLat; // visually smoothed lat (I1-3), null -> use lat
  final double? displayLon; // visually smoothed lon (I1-3), null -> use lon

  FilteredFix copyWith({
    double? altitudeM,
    double? verticalAccuracyM,
    bool? isWarmup,
    double? displayLat,
    double? displayLon,
  }) => FilteredFix(
    lat: lat,
    lon: lon,
    accuracyM: accuracyM,
    time: time,
    speedMps: speedMps,
    stationary: stationary,
    courseDeg: courseDeg,
    altitudeM: altitudeM ?? this.altitudeM,
    verticalAccuracyM: verticalAccuracyM ?? this.verticalAccuracyM,
    isWarmup: isWarmup ?? this.isWarmup,
    displayLat: displayLat ?? this.displayLat,
    displayLon: displayLon ?? this.displayLon,
  );
}

/// Great-circle distance in metres (haversine). Pure Dart so the gate, the
/// filter and the replay harness need no map package.
double navDistanceM(double lat1, double lon1, double lat2, double lon2) =>
    haversineMeters(lat1, lon1, lat2, lon2);
