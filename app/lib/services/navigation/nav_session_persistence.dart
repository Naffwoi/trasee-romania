import 'dart:async';
import 'dart:collection' show ListBase;
import 'dart:convert';
import 'dart:io';

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:objectbox/objectbox.dart';
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/entities/active_navigation_entity.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/store/active_navigation_store.dart' as active_nav;
import 'package:hiiko/store/breadcrumb_slab_store.dart';
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/io/atomic_write.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';

typedef NavSessionIssueSink = void Function(
  String kind,
  String message,
  Map<String, Object?> data,
);

void _defaultIssueSink(String kind, String message, Map<String, Object?> data) {
  CrashLog.instance.record(kind, message, data: data);
}

/// Where restore/save problems are reported (contract C-7). Tests replace it.
NavSessionIssueSink navSessionIssueSink = _defaultIssueSink;

void _report(String message, Map<String, Object?> data) {
  try {
    navSessionIssueSink('bad_session', message, data);
  } catch (e) {
    debugPrint('nav session issue sink failed — $e');
  }
}

/// Plausibility rules for everything a navigation session saves (C7).
class NavSessionValidator {
  const NavSessionValidator._();

  static const double maxAbsLat = 85.05;
  static const double maxAbsLon = 180.0;
  static const double minEleM = -500.0;
  static const double maxEleM = 9000.0;
  static const double maxDistanceM = 2e6;
  static const double maxGainLossM = 2e5;
  static const int maxElapsedSeconds = 30 * 24 * 3600;
  static const int _maxDateMs = 8640000000000000;
  static final DateTime minTime = DateTime.utc(2020);

  static bool isValidLatLon(double? lat, double? lon) =>
      lat != null &&
      lon != null &&
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= maxAbsLat &&
      lon.abs() <= maxAbsLon;

  static double? validEle(double? e) =>
      (e != null && e.isFinite && e >= minEleM && e <= maxEleM) ? e : null;

  static DateTime? validTime(DateTime? t, DateTime now) {
    if (t == null) return null;
    if (t.isBefore(minTime) || t.isAfter(now.add(const Duration(days: 1)))) {
      return null;
    }
    return t;
  }

  static DateTime? validTimeMs(int? ms, DateTime now) {
    if (ms == null || ms.abs() > _maxDateMs) return null;
    return validTime(DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true), now);
  }

  static bool validMeters(double v, double max) =>
      v.isFinite && v >= 0.0 && v <= max;

  static bool validElapsedSeconds(int s) => s >= 0 && s <= maxElapsedSeconds;

  static int? validManeuverIndex(int? index, int maneuverCount) {
    if (index == null) return null;
    if (maneuverCount <= 0) return null;
    return (index < 0 || index >= maneuverCount) ? 0 : index;
  }

  /// Null when the position is unusable; otherwise a copy with bad
  /// elevation/time removed.
  static Wpt? sanitizeWpt(Wpt w, DateTime now) {
    if (!isValidLatLon(w.lat, w.lon)) return null;
    return Wpt(
      lat: w.lat,
      lon: w.lon,
      ele: validEle(w.ele),
      time: validTime(w.time, now),
    );
  }

  static List<Wpt> cleanWaypoints(List<Wpt> pts, DateTime now) => <Wpt>[
    for (final w in pts)
      ?sanitizeWpt(w, now),
  ];

  /// Drops invalid vertices, repairs elevation (neighbour interpolation),
  /// recomputes cumulative distance from 0 and grade. < 2 points → [].
  static List<NavTrackPoint> sanitizeRoute(List<NavTrackPoint> route) {
    final pts = <NavTrackPoint>[
      for (final p in route)
        if (isValidLatLon(p.lat, p.lon)) p,
    ];
    if (pts.length < 2) return const <NavTrackPoint>[];
    final eles = <double?>[for (final p in pts) validEle(p.ele)];
    final known = <int>[
      for (var i = 0; i < eles.length; i++)
        if (eles[i] != null) i,
    ];
    final cum = List<double>.filled(pts.length, 0.0);
    for (var i = 1; i < pts.length; i++) {
      cum[i] =
          cum[i - 1] +
          ml.SphericalGreatCircle(pts[i - 1].geographic)
              .distanceTo(pts[i].geographic);
    }
    double eleAt(int i) {
      final e = eles[i];
      if (e != null) return e;
      if (known.isEmpty) return 0.0;
      int? before;
      int? after;
      for (final k in known) {
        if (k < i) before = k;
        if (k > i) {
          after = k;
          break;
        }
      }
      if (before == null) return eles[after!]!;
      if (after == null) return eles[before]!;
      final span = cum[after] - cum[before];
      final t = span > 0 ? (cum[i] - cum[before]) / span : 0.0;
      return eles[before]! + (eles[after]! - eles[before]!) * t;
    }

    final out = <NavTrackPoint>[];
    for (var i = 0; i < pts.length; i++) {
      final ele = eleAt(i);
      final seg = i == 0 ? 0.0 : cum[i] - cum[i - 1];
      final grade = i == 0
          ? 0.0
          : ((ele - out[i - 1].ele) / (seg > 1.0 ? seg : 1.0) * 100.0).clamp(
              -100.0,
              100.0,
            );
      out.add(
        NavTrackPoint(
          lat: pts[i].lat,
          lon: pts[i].lon,
          ele: ele,
          distanceM: cum[i],
          gradePct: grade,
        ),
      );
    }
    return out;
  }

  /// Safe to open the navigation screen with (camera starts at shape.first).
  static bool isUsableRoute(NavigateResponse r) {
    if (r.shape.length < 2 || r.maneuvers.isEmpty) return false;
    for (final p in r.shape) {
      if (p.length < 2 || !isValidLatLon(p[0], p[1])) return false;
    }
    for (final m in r.maneuvers) {
      if (m.beginShapeIndex < 0 || m.beginShapeIndex >= r.shape.length) {
        return false;
      }
      if (!m.length.isFinite || m.length < 0) return false;
    }
    return true;
  }
}

/// Same length as [_source] (the slab's cursor counts positions), invalid
/// points replaced by a NaN point the slab already skips.
class _SanitizedWaypoints extends ListBase<Wpt> {
  _SanitizedWaypoints(this._source, this._now);
  final List<Wpt> _source;
  final DateTime _now;
  static final Wpt _skip = Wpt(lat: double.nan, lon: double.nan);

  @override
  int get length => _source.length;

  @override
  set length(int newLength) => throw UnsupportedError('read-only view');

  @override
  Wpt operator [](int index) =>
      NavSessionValidator.sanitizeWpt(_source[index], _now) ?? _skip;

  @override
  void operator []=(int index, Wpt value) =>
      throw UnsupportedError('read-only view');
}

/// Immutable resume seeds decoded once at session start from an optional
/// persisted [ActiveNavigationEntity] and [BreadcrumbSlabStore].
class NavResumeSeeds {
  const NavResumeSeeds({
    required this.sessionNavJson,
    required this.maneuverIndex,
    required this.breadcrumb,
    required this.statsSeed,
    required this.activeRowObxId,
    required this.recordingCosting,
    this.issues = const <String>[],
    this.droppedPoints = 0,
  });

  final String? sessionNavJson;
  final int? maneuverIndex;
  final List<Wpt>? breadcrumb;
  final NavigationStatsSeed? statsSeed;
  final int activeRowObxId;
  final String? recordingCosting;

  /// Names of the saved values that were invalid and replaced on restore.
  final List<String> issues;

  /// Breadcrumb points dropped because their position was unusable.
  final int droppedPoints;

  static NavResumeSeeds decode({
    required bool isRecording,
    required NavigateResponse response,
    ActiveNavigationEntity? resumeSession,
    String? freshRecordingCosting,
    BreadcrumbSlabStore? slab,
    DateTime Function()? clock,
  }) {
    final now = (clock ?? DateTime.now)().toUtc();
    final issues = <String>[];
    var dropped = 0;

    final sessionNavJson = isRecording
        ? null
        : (resumeSession?.navResponseJson ?? jsonEncode(response.toJson()));
    final rawManeuver = resumeSession?.currentManeuverIndex;
    final maneuverIndex = NavSessionValidator.validManeuverIndex(
      rawManeuver,
      response.maneuvers.length,
    );
    if (rawManeuver != null && maneuverIndex != rawManeuver) {
      issues.add('maneuver_index');
    }
    final activeRowObxId = resumeSession?.obxId ?? 0;
    final recordingCosting =
        resumeSession?.recordingCosting ?? freshRecordingCosting;

    final slabPts = resumeSession != null
        ? (slab?.readAllWaypoints() ?? const <Wpt>[])
        : const <Wpt>[];
    if (resumeSession == null) {
      slab?.clear();
    }

    List<Wpt>? breadcrumb;
    if (slabPts.isNotEmpty) {
      breadcrumb = NavSessionValidator.cleanWaypoints(slabPts, now);
      dropped += slabPts.length - breadcrumb.length;
      if (dropped > 0) {
        // The slab's append cursor counts records; rewrite it so the cursor
        // matches the cleaned breadcrumb (else new points would be skipped).
        slab?.clear();
        slab?.appendFromBreadcrumb(breadcrumb);
      }
    } else {
      final poly = resumeSession?.breadcrumbPolyline;
      List<ml.Geographic>? resumePos;
      if (poly != null && poly.isNotEmpty) {
        try {
          resumePos = PolylineUtil.decode(poly);
        } catch (_) {
          issues.add('breadcrumb_polyline_unreadable');
          resumePos = null;
        }
      }
      final resumeElevations = resumeSession?.elevations;
      final resumeTimestamps = resumeSession?.timestampsUtc;
      if (resumePos != null) {
        final raw = resumePos
            .mapIndexed(
              (i, pos) => Wpt(
                lat: pos.lat,
                lon: pos.lon,
                ele: (resumeElevations != null && i < resumeElevations.length)
                    ? NavSessionValidator.validEle(resumeElevations[i])
                    : null,
                time: (resumeTimestamps != null && i < resumeTimestamps.length)
                    ? NavSessionValidator.validTimeMs(resumeTimestamps[i], now)
                    : null,
              ),
            )
            .toList();
        breadcrumb = NavSessionValidator.cleanWaypoints(raw, now);
        dropped += raw.length - breadcrumb.length;
      }
    }

    NavigationStatsSeed? statsSeed;
    if (resumeSession != null) {
      double meters(double v, double max, String name) {
        if (NavSessionValidator.validMeters(v, max)) return v;
        issues.add(name);
        return 0.0;
      }

      final distance = meters(
        resumeSession.distanceMeters,
        NavSessionValidator.maxDistanceM,
        'distance',
      );
      final gain = meters(
        resumeSession.elevationGainMeters,
        NavSessionValidator.maxGainLossM,
        'gain',
      );
      final loss = meters(
        resumeSession.elevationLossMeters,
        NavSessionValidator.maxGainLossM,
        'loss',
      );
      var elapsed = resumeSession.currentElapsedSeconds;
      if (!NavSessionValidator.validElapsedSeconds(elapsed)) {
        issues.add('elapsed');
        elapsed = 0;
      }
      final paused = resumeSession.pausedAccumSeconds.clamp(0, elapsed);
      statsSeed = NavigationStatsSeed(
        distanceMeters: distance,
        elevationGainMeters: gain,
        elevationLossMeters: loss,
        elapsed: Duration(seconds: elapsed),
        pausedAccum: Duration(seconds: paused),
        isPaused: resumeSession.isPaused,
      );
    }

    if (issues.isNotEmpty || dropped > 0) {
      _report('restore dropped invalid values', <String, Object?>{
        'issues': List<String>.from(issues),
        'droppedPoints': dropped,
      });
    }

    return NavResumeSeeds(
      sessionNavJson: sessionNavJson,
      maneuverIndex: maneuverIndex,
      breadcrumb: breadcrumb,
      statsSeed: statsSeed,
      activeRowObxId: activeRowObxId,
      recordingCosting: recordingCosting,
      issues: List<String>.unmodifiable(issues),
      droppedPoints: dropped,
    );
  }
}

/// Snapshot of live session state passed into [NavSessionPersistence.persistNow].
class NavPersistSnapshot {
  const NavPersistSnapshot({
    required this.breadcrumb,
    required this.currentManeuverIndex,
    required this.distanceMeters,
    required this.elevationGainMeters,
    required this.elevationLossMeters,
    required this.elapsedSeconds,
    required this.pausedAccumSeconds,
    required this.isPaused,
  });

  final List<Wpt> breadcrumb;
  final int currentManeuverIndex;
  final double distanceMeters;
  final double elevationGainMeters;
  final double elevationLossMeters;
  final int elapsedSeconds;
  final int pausedAccumSeconds;
  final bool isPaused;
}

/// Manages periodic and event-driven persistence of the single active
/// navigation/recording session row, with dirty-checking so stationary rest
/// produces zero disk I/O.
class NavSessionPersistence {
  NavSessionPersistence({
    required this.isRecording,
    required this.trailId,
    required this.recordingCosting,
    required this.sessionNavJson,
    required this._saveSession,
    required this._clearSession,
    int initialObxId = 0,
    this._slab,
    DateTime Function()? clock,
    this._clearRouteOverride,
  }) : _activeRowObxId = initialObxId,
       _clock = clock ?? DateTime.now;

  factory NavSessionPersistence.forStore({
    required Store store,
    required bool isRecording,
    required String trailId,
    required String? recordingCosting,
    required String? sessionNavJson,
    int initialObxId = 0,
    BreadcrumbSlabStore? slab,
    DateTime Function()? clock,
  }) {
    return NavSessionPersistence(
      isRecording: isRecording,
      trailId: trailId,
      recordingCosting: recordingCosting,
      sessionNavJson: sessionNavJson,
      saveSession: (entity) => active_nav.save(store, entity),
      clearSession: () => active_nav.clear(store),
      initialObxId: initialObxId,
      slab: slab,
      clock: clock,
      clearRouteOverride: ActiveRouteOverrideStore.clearDocumentsInBackground,
    );
  }

  final bool isRecording;
  final String trailId;
  final String? recordingCosting;
  final String? sessionNavJson;
  final int Function(ActiveNavigationEntity entity) _saveSession;
  final void Function() _clearSession;
  final BreadcrumbSlabStore? _slab;
  final void Function()? _clearRouteOverride;
  final DateTime Function() _clock;

  int _activeRowObxId;
  int _lastPersistedPointCount = -1;
  int _lastPersistedElapsedSec = -1;
  bool _lastPersistedPaused = false;
  double _goodDistance = 0, _goodGain = 0, _goodLoss = 0;
  int _goodElapsed = 0;
  bool _reportedSaveIssue = false;
  Timer? _persistTimer;

  int get activeRowObxId => _activeRowObxId;
  bool get isTimerRunning => _persistTimer?.isActive ?? false;

  void startPeriodic(
    Duration interval,
    NavPersistSnapshot Function() snapshotProvider,
  ) {
    _persistTimer?.cancel();
    _persistTimer = Timer.periodic(
      interval,
      (_) => persistNow(snapshotProvider()),
    );
  }

  void stopTimer() {
    _persistTimer?.cancel();
    _persistTimer = null;
  }

  /// Persists [snapshot] when dirty (or [force] is true). Returns `true` if a
  /// write occurred and `false` if skipped by the dirty-check.
  bool persistNow(NavPersistSnapshot snapshot, {bool force = false}) {
    final count = snapshot.breadcrumb.length;
    final elapsedSec = snapshot.elapsedSeconds;

    if (!force &&
        count == _lastPersistedPointCount &&
        elapsedSec == _lastPersistedElapsedSec &&
        snapshot.isPaused == _lastPersistedPaused) {
      return false;
    }

    _lastPersistedPointCount = count;
    _lastPersistedElapsedSec = elapsedSec;
    _lastPersistedPaused = snapshot.isPaused;

    final now = _clock();
    final nowUtc = now.toUtc();
    var saveIssues = 0;

    final slab = _slab;
    final usedSlab = slab != null;
    if (usedSlab) {
      slab.appendFromBreadcrumb(_SanitizedWaypoints(snapshot.breadcrumb, now));
    }

    List<Wpt> validPts = const <Wpt>[];
    if (!usedSlab) {
      validPts = NavSessionValidator.cleanWaypoints(snapshot.breadcrumb, now);
      saveIssues += snapshot.breadcrumb.length - validPts.length;
    }

    double goodMeters(double v, double max, double last) {
      if (NavSessionValidator.validMeters(v, max)) return v;
      saveIssues++;
      return last;
    }

    _goodDistance = goodMeters(
      snapshot.distanceMeters,
      NavSessionValidator.maxDistanceM,
      _goodDistance,
    );
    _goodGain = goodMeters(
      snapshot.elevationGainMeters,
      NavSessionValidator.maxGainLossM,
      _goodGain,
    );
    _goodLoss = goodMeters(
      snapshot.elevationLossMeters,
      NavSessionValidator.maxGainLossM,
      _goodLoss,
    );
    if (NavSessionValidator.validElapsedSeconds(elapsedSec)) {
      _goodElapsed = elapsedSec;
    } else {
      saveIssues++;
    }
    final paused = snapshot.pausedAccumSeconds.clamp(0, _goodElapsed);

    if (saveIssues > 0 && !_reportedSaveIssue) {
      _reportedSaveIssue = true;
      _report('save skipped invalid values', <String, Object?>{
        'count': saveIssues,
      });
    }

    final entity = ActiveNavigationEntity(
      obxId: _activeRowObxId,
      sessionType: isRecording ? ActiveSessionType.rec : ActiveSessionType.nav,
      trailId: isRecording ? null : trailId,
      recordingCosting: isRecording ? recordingCosting : null,
      navResponseJson: sessionNavJson,
      currentManeuverIndex: snapshot.currentManeuverIndex,
      breadcrumbPolyline: usedSlab
          ? ''
          : PolylineUtil.encode(
              validPts
                  .map((wpt) => ml.Geographic(lon: wpt.lon!, lat: wpt.lat!))
                  .toList(),
            ),
      elevations: usedSlab
          ? null
          : validPts.map((wpt) => wpt.ele ?? 0.0).toList(),
      timestampsUtc: usedSlab
          ? null
          : validPts
                .map(
                  (wpt) => (wpt.time ?? nowUtc).toUtc().millisecondsSinceEpoch,
                )
                .toList(),
      distanceMeters: _goodDistance,
      elevationGainMeters: _goodGain,
      elevationLossMeters: _goodLoss,
      currentElapsedSeconds: _goodElapsed,
      pausedAccumSeconds: paused,
      isPaused: snapshot.isPaused,
      updatedAtUtc: nowUtc,
    );
    _activeRowObxId = _saveSession(entity);
    return true;
  }

  /// Clears both the persisted active-session row and the breadcrumb slab.
  void clear() {
    _clearSession();
    _slab?.clear();
    _clearRouteOverride?.call();
  }

  /// Cancels the periodic persist timer first, then clears the session row and
  /// breadcrumb slab — used inside `persistDraftThenClearSession.clearSession`.
  void clearAndStop() {
    stopTimer();
    clear();
  }

  void dispose() {
    stopTimer();
  }
}

/// Saved replacement route (contract C-8, `active_route_override.json`).
class ActiveRouteOverride {
  const ActiveRouteOverride({
    required this.reason,
    required this.points,
    this.trailId,
    this.trailName,
  });

  static const int maxPoints = 20000;
  static const double maxJumpM = 5000.0;

  /// `RouteReplaceReason.name` of the controller ('alternatePath' or 'switchTrail').
  final String reason;
  final List<NavTrackPoint> points;
  final String? trailId;
  final String? trailName;

  Map<String, Object?> toJson() => <String, Object?>{
    'reason': reason,
    if (trailId != null) 'trailId': trailId,
    if (trailName != null) 'trailName': trailName,
    'points': <List<double>>[
      for (final p in points) <double>[p.lat, p.lon, p.ele],
    ],
  };

  /// Null when anything is missing, of the wrong type, out of range or
  /// implausible. Distances and grades are recomputed.
  static ActiveRouteOverride? fromJson(Object? json) {
    if (json is! Map) return null;
    final reason = json['reason'];
    final rawPoints = json['points'];
    if (reason is! String || rawPoints is! List) return null;
    if (rawPoints.length < 2 || rawPoints.length > maxPoints) return null;
    final trailId = json['trailId'];
    final trailName = json['trailName'];
    final pts = <NavTrackPoint>[];
    for (final raw in rawPoints) {
      if (raw is! List || raw.length < 2) return null;
      final lat = raw[0];
      final lon = raw[1];
      final ele = raw.length > 2 ? raw[2] : null;
      if (lat is! num || lon is! num) return null;
      if (!NavSessionValidator.isValidLatLon(lat.toDouble(), lon.toDouble())) return null;
      pts.add(NavTrackPoint(
        lat: lat.toDouble(),
        lon: lon.toDouble(),
        ele: ele is num ? ele.toDouble() : double.nan,
        distanceM: 0.0,
        gradePct: 0.0,
      ));
    }
    for (var i = 1; i < pts.length; i++) {
      if (ml.SphericalGreatCircle(pts[i - 1].geographic).distanceTo(pts[i].geographic) > maxJumpM) {
        return null;
      }
    }
    final clean = NavSessionValidator.sanitizeRoute(pts);
    if (clean.length < 2) return null;
    return ActiveRouteOverride(
      reason: reason,
      points: clean,
      trailId: trailId is String ? trailId : null,
      trailName: trailName is String ? trailName : null,
    );
  }
}

/// Reads/writes [ActiveRouteOverride] next to the session (documents dir).
class ActiveRouteOverrideStore {
  ActiveRouteOverrideStore({required this.directoryPath});

  static const String fileName = 'active_route_override.json';

  /// Set by every clear (a fresh session starts with `NavSessionPersistence.clear()`),
  /// reset by the next save: a load in the same process never returns a
  /// route from a session that has since been cleared.
  static bool _clearedSinceLastSave = false;
  static Future<void>? _pendingDelete;

  final String directoryPath;

  File get _file => File('$directoryPath${Platform.pathSeparator}$fileName');

  @visibleForTesting
  static void debugResetProcessState() {
    _clearedSinceLastSave = false;
    _pendingDelete = null;
  }

  @visibleForTesting
  static Future<void>? get debugPendingDelete => _pendingDelete;

  Future<void> save(ActiveRouteOverride value) async {
    final pending = _pendingDelete;
    if (pending != null) await pending;
    _clearedSinceLastSave = false;
    try {
      await atomicWriteString(_file, jsonEncode(value.toJson()));
    } catch (e) {
      navSessionIssueSink('bad_session', 'route override save failed', <String, Object?>{'error': '$e'});
    }
  }

  Future<ActiveRouteOverride?> load() async {
    if (_clearedSinceLastSave) return null;
    try {
      if (!await _file.exists()) return null;
      final text = await _file.readAsString();
      final parsed = ActiveRouteOverride.fromJson(jsonDecode(text));
      if (parsed == null) {
        await _deleteQuietly();
        navSessionIssueSink('bad_session', 'route override invalid, deleted', <String, Object?>{'bytes': text.length});
      }
      return _clearedSinceLastSave ? null : parsed;
    } catch (e) {
      await _deleteQuietly();
      navSessionIssueSink('bad_session', 'route override unreadable, deleted', <String, Object?>{'error': '$e'});
      return null;
    }
  }

  Future<void> clear() {
    _clearedSinceLastSave = true;
    final f = _deleteQuietly();
    _pendingDelete = f;
    return f;
  }

  /// Sync entry point for [NavSessionPersistence.clear]: marks cleared now,
  /// deletes in the background.
  static void markClearedAndDelete(String directoryPath) {
    unawaited(ActiveRouteOverrideStore(directoryPath: directoryPath).clear());
  }

  /// Production [NavSessionPersistence.clearRouteOverride].
  static void clearDocumentsInBackground() {
    _clearedSinceLastSave = true;
    final f = () async {
      try {
        final dir = await getApplicationDocumentsDirectory();
        await ActiveRouteOverrideStore(directoryPath: dir.path)._deleteQuietly();
      } catch (_) {}
    }();
    _pendingDelete = f;
    unawaited(f);
  }

  Future<void> _deleteQuietly() async {
    for (final f in <File>[_file, File('${_file.path}.tmp')]) {
      try {
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
  }
}
