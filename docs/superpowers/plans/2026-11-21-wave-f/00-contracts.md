# Wave F — Shared contracts between streams

> Part of [Wave F](../2026-11-21-wave-f-field-test-fixes.md). Every stream file in this folder uses **exactly** these names, types and file paths. A stream that produces a contract implements it as written; a stream that consumes one codes against it and, if the producer's file is not its own, leaves `// TODO(wave-f-integration): …` at the call site. Nothing here may be renamed by a stream. All Dart paths are under `app/lib/`, package name `wanderer`.

## C-1 `NavFix` and `FilteredFix` — produced by G1, consumed by G2, G3, G6

File: `util/navigation/nav_fix.dart` (new, G1).

```dart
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
  });
  final double lat;
  final double lon;
  final double accuracyM;
  final DateTime time; // time of the fix, never DateTime.now()
  final double? speedMps;
  final double? courseDeg;
  final double? altitudeM;

  /// False when any of lat/lon/accuracy is NaN, infinite or out of range
  /// (|lat| > 90, |lon| > 180, accuracy <= 0).
  bool get isValid;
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
  });
  final double lat;
  final double lon;
  final double accuracyM; // 1-sigma from the filter covariance, >= 3 m
  final DateTime time;
  final double speedMps; // 0 when stationary
  final bool stationary; // zero-velocity state
  final double? courseDeg; // direction of travel, null when speed < 0.5 m/s
  final double? altitudeM; // barometer (A8) when present, else DEM, else null
}
```

## C-2 Plausibility gate — produced by G1 (A1)

File: `util/navigation/fix_plausibility_gate.dart` (new).

```dart
enum FixRejectReason { invalid, poorAccuracy, afterTierChange, tooFast, moreThanSteps }

class GateVerdict {
  const GateVerdict.accept({this.reanchored = false}) : reason = null;
  const GateVerdict.reject(FixRejectReason this.reason) : reanchored = false;
  final FixRejectReason? reason; // null = accepted
  final bool reanchored; // accepted through the 3-agreeing-fixes rule
  bool get accepted => reason == null;
}

class FixPlausibilityGate {
  FixPlausibilityGate({
    this.maxAccuracyM = 50.0, // 35.0 while recording
    this.maxSpeedMps = 3.5, // 15.0 for cycling
  });
  final double maxAccuracyM;
  final double maxSpeedMps;

  void markTierChange();
  void reset();

  /// [stepsSinceLastAccepted] is null when the phone has no step counter.
  GateVerdict evaluate(NavFix fix, {int? stepsSinceLastAccepted});
}
```

## C-3 Steps — produced by G1 (A4), consumed by G2 (B4), G3 (C6)

Native event on the existing `MountainMotionPlugin` event channel (same map shape the channel already parses, new `kind` values):

| `kind` | Extra keys | Meaning |
|---|---|---|
| `steps` | `total` (int, steps since the stream started), `t` (int, ms since epoch) | step counter sample |
| `baro` | `relM` (double, metres relative to stream start), `t` | barometer sample (A8) |
| `rot` | `m` (list of 9 doubles, row-major rotation matrix device→world, world = X east, Y true north, Z up), `accuracyDeg` (double, −1 = unknown), `t` | attitude sample (A6) |

Dart, on `MountainPowerEngine` (`services/power/mountain_power_engine.dart`):

```dart
/// Steps counted in the last [window]; null when the phone has no usable
/// step counter (sensor missing or permission refused).
int? recentSteps(Duration window);

/// Smoothed cadence over the last 30 s; null without a step counter.
double? get stepsPerSecond;

/// True when a step counter is delivering events.
bool get hasStepCounter;
```

## C-4 Kalman filter — produced by G1 (A7)

File: `util/navigation/step_kalman_filter.dart` (new).

```dart
enum MotionMode { still, walking, vehicle }

class StepKalmanFilter {
  StepKalmanFilter({double strideM = 0.72});

  double get strideM; // learned, 0.45–1.0

  /// Advances the state to [now] without a measurement (1 s tick).
  /// Returns null before the first accepted fix.
  FilteredFix? predict(DateTime now, {required MotionMode mode, double? stepsPerSecond});

  /// Folds in a fix that already passed the gate. Returns null when the fix
  /// is rejected by the innovation test (d² > 9.21).
  FilteredFix? update(NavFix fix, {required MotionMode mode, double? stepsPerSecond, bool afterTierChange = false});

  void reset();
}
```

## C-5 Compass — produced by G1 (A6), consumed by G1 (A10) and the map cone

File: `util/map/heading_math.dart` (existing, G1 adds):

```dart
class MatrixHeading {
  const MatrixHeading(this.deg, {required this.upright});
  final double deg; // 0..360, clockwise from true north
  final bool upright; // true = direction of the back camera was used
}

/// [m] is the 9-value row-major device→world matrix of contract C-3.
/// [wasUpright] is the previous result's `upright` (hysteresis: switch to
/// upright above 50° of tilt, back to flat below 40°).
MatrixHeading? headingFromRotationMatrix(List<double> m, {bool wasUpright = false});
```

`CompassHeadingReading` (`provider/compass_heading_stream_provider.dart`) keeps its two fields `heading` and `accuracy`; `accuracy` now carries the real value in degrees (`null` = unknown).

## C-6 Field trace — produced by G1 (A5), consumed by G2, G3, G4

File: `util/navigation/nav_trace.dart` (new).

```dart
enum DotSource { raw, filtered, snapped, fused, tether, coast, frozen }

class NavTrace {
  static NavTrace instance; // replaceable in tests

  Future<void> start(); // called when navigation/recording starts
  Future<void> stop();

  void fix(NavFix fix, GateVerdict verdict);
  void dot(DotSource source, double lat, double lon);
  void event(String type, [Map<String, Object?> data = const {}]);

  /// Paths of the current and the previous trace file (0–2 entries).
  Future<List<String>> files();
}
```

Event `type` values in use: `tier` (`from`, `to`), `steps` (`total`), `group` (`action`: `create|join|restore|leave|expired|offline_fallback`, `code`), `sos` (`action`, `id`), `route` (`action`: `offer|accept|decline|switch_trail`).

## C-7 Crash log and safe camera — produced by G5, consumed by everyone

File: `util/crash_log.dart` (new).

```dart
class CrashLog {
  static CrashLog instance; // replaceable in tests

  /// Appends one JSON line; never throws. [kind] is one of
  /// 'flutter_error', 'dart_error', 'isolate_error', 'lifecycle', 'start',
  /// 'bad_camera', 'bad_session', 'note'.
  void record(String kind, String message, {Map<String, Object?> data = const {}});

  Future<String> filePath();
}

Future<void> installCrashLogging(); // first line of main()
```

File: `util/map/safe_camera.dart` (new).

```dart
bool isValidLatLon(double lat, double lon); // finite, |lat| <= 85.05, |lon| <= 180

extension SafeCamera on ml.MapController {
  /// Same parameters as moveCamera / animateCamera / fitBounds of maplibre
  /// 0.3.7 plus [tag]; skips the native call (and logs 'bad_camera' with
  /// [tag], at most once a minute per tag) when a value is not usable.
  Future<void> safeMoveCamera({ml.Geographic? center, double? zoom, double? bearing, double? pitch, required String tag});
  Future<void> safeAnimateCamera({ml.Geographic? center, double? zoom, double? bearing, double? pitch, Duration nativeDuration, required String tag});
  Future<void> safeFitBounds({required ml.LngLatBounds bounds, EdgeInsets padding, required String tag});
}
```

File: `util/crash_loop_guard.dart` (new).

```dart
class CrashLoopGuard {
  static CrashLoopGuard instance;

  /// Call once at start, before runApp. Records the launch and decides.
  Future<void> onLaunch();

  /// True when the two previous launches both died before 30 s.
  bool get isSafeStart;

  /// Number of launches in a row that died before 30 s (0, 1, 2…).
  int get consecutiveShortLaunches;

  /// Clears the saved navigation session on the user's "Nu" (C7).
  Future<void> markSessionCleared();
}
```

## C-8 Route replacement and display position — produced by G3, consumed by G1, G6

On `NavTrackProgressController` (`services/navigation/nav_track_progress_controller.dart`):

```dart
enum RouteReplaceReason { alternatePath, switchTrail, restore }

/// Replaces the active route. Keeps breadcrumb, stats, recording and group.
/// Rebuilds matcher, ETA, coaster and the worker corridor, clears the
/// off-trail state and persists the new geometry (active_route_override.json).
Future<void> replaceActiveRoute(
  List<NavTrackPoint> route, {
  required RouteReplaceReason reason,
  String? newTrailId, // set for switchTrail
  String? newTrailName,
});

class DisplayPosition {
  const DisplayPosition({required this.lat, required this.lon, required this.accuracyM, required this.snapped});
  final double lat;
  final double lon;
  final double accuracyM;
  final bool snapped; // true = projected on the trail
}

/// Where the dot is drawn. Null before the first filtered fix.
ValueListenable<DisplayPosition?> get displayPosition;

/// Feed for C8/C6; called by the per-fix handler (G1) with every FilteredFix.
void onFilteredFix(FilteredFix fix);
```

File: `util/navigation/alternate_route_detector.dart` (new, G3):

```dart
class RouteSwitchOffer {
  const RouteSwitchOffer({required this.route, required this.extraM, required this.extraMin, required this.destinationName});
  final List<NavTrackPoint> route;
  final double extraM; // negative = shorter than the planned remainder
  final int extraMin;
  final String destinationName;
}
```

## C-9 Group — produced by G2, consumed by G3 (C6), G6

File: `services/group_session_store.dart` (new).

```dart
class StoredGroupSession {
  const StoredGroupSession({
    required this.code,
    required this.selfMemberId,
    required this.trailId,
    required this.isOfflineBleGroup,
    required this.displayName,
    required this.expiresAt,
    required this.savedAt,
  });
  // + toJson / fromJson (fromJson returns null for a file that fails validation)
}

class GroupSessionStore {
  Future<StoredGroupSession?> load();
  Future<void> save(StoredGroupSession session);
  Future<void> clear();
}
```

Peer for fusion (`util/navigation/cooperative_gps_fusion.dart`) gains two fields: `DateTime? fixTime` (the peer's own fix time; `null` = stale) and `bool stale` (the peer said its fix is older than 60 s). A group ping (server and BLE) carries `fix_age_s` (int) and `stale` (bool).

## C-10 Incoming SOS — produced by G4, consumed by navigation and G6

File: `services/sos/incoming_sos_bus.dart` (new).

```dart
enum IncomingSosSource { server, sse, ble }

class IncomingSos {
  const IncomingSos({required this.id, required this.name, required this.lat, required this.lon, required this.source, this.reason, this.distanceM, this.trailId});
  final String id;
  final String name;
  final double lat;
  final double lon;
  final IncomingSosSource source;
  final String? reason;
  final double? distanceM;
  final String? trailId;
}

class IncomingSosBus {
  Stream<IncomingSos> get events; // broadcast, deduped by id
  IncomingSos? get current; // the one on screen, if any
  void add(IncomingSos sos); // ignored when the id was already seen
  void dismiss(String id);
}

final incomingSosBusProvider = Provider<IncomingSosBus>(…);
```

Route: `/sos/incoming` (query `id`), screen `routes/incoming_sos_screen.dart`.

## C-11 Navigation host — produced by G6 (Phase 2)

File: `services/navigation/active_navigation_host.dart` (new).

```dart
enum NavHostState { none, visible, minimised }

class ActiveNavSession {
  const ActiveNavSession({required this.trailId, required this.trailName, required this.isRecordingOnly});
  final String? trailId; // null for a free recording
  final String trailName;
  final bool isRecordingOnly;
}

class ActiveNavigationHostController extends Notifier<NavHostState> {
  ActiveNavSession? get session;
  void start(ActiveNavSession session, WidgetBuilder screenBuilder);
  void minimise();
  void show();
  void end();
  /// G6.4: Valhalla/terrain approach + new trail → replaceActiveRoute (C-8).
  Future<bool> switchTrail({required String trailId, required String trailName, required List<NavTrackPoint> trailPoints});
}

final activeNavigationHostProvider = NotifierProvider<ActiveNavigationHostController, NavHostState>(…);
```

## Files that persist state (all JSON, app documents directory, atomic write = write `<name>.tmp` then rename)

| File | Owner | Content |
|---|---|---|
| `group_session.json` | G2 | `StoredGroupSession` |
| `group_session_last.json` | G2 | `StoredGroupSession` of the last group the user left (for „Reintră în grupul …”) |
| `nav_stride.json` | G1 | `{"strideM": 0.74, "savedAt": "<ISO-8601 UTC>"}` |
| `active_route_override.json` | G3 | `{reason, trailId?, trailName?, points: [[lat, lon, ele], …]}` |
| `nav_trace.jsonl`, `nav_trace.1.jsonl` | G1 | one JSON object per line |
| `crash_log.jsonl` | G5 | one JSON object per line, last 200 |
| `launches.json` | G5 | `{launches: [{at, aliveS, bg}], safeStart}` |

Every reader validates numbers with `isFinite` and ranges, and treats a file that fails to parse as absent (and deletes it).

> Additions the stream files make to these contracts (extra optional parameters, extra members, never a rename) are listed under "Contract notes" at the top of each stream file. Conflicts between stream files are settled in [02-amendments.md](02-amendments.md).
