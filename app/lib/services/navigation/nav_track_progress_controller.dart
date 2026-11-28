import 'dart:async';
import 'dart:math' show max, min;

import 'package:dio/dio.dart' show CancelToken, Dio;
import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, visibleForTesting;
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/components/trail/elevation_profile.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/services/navigation/nav_session_persistence.dart';
import 'package:hiiko/services/navigation/nav_terrain_worker_isolate.dart';
import 'package:hiiko/util/crash_log.dart';
import 'package:hiiko/util/navigation/alternate_route_detector.dart';
import 'package:hiiko/util/navigation/backtrack_route.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/nav_fix.dart';
import 'package:hiiko/util/navigation/move_or_elapsed_gate.dart';
import 'package:hiiko/util/navigation/off_trail_alert_gate.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/off_trail_side.dart';
import 'package:hiiko/util/navigation/path_change_state.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/wrong_direction_detector.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

/// Contract C-8.
enum RouteReplaceReason { alternatePath, switchTrail, restore }

/// Contract C-8: where the dot is drawn.
class DisplayPosition {
  const DisplayPosition({
    required this.lat,
    required this.lon,
    required this.accuracyM,
    required this.snapped,
  });
  final double lat;
  final double lon;
  final double accuracyM;
  final bool snapped; // true = projected on the trail
}

/// DF-8 hysteresis: snap the dot to the trail after 3 consistent matches
/// within max(15 m, accuracy); leave after 2 fixes beyond
/// max(25 m, 1.5 × accuracy), or at once when the matcher says off-trail.
class DisplaySnapper {
  static const int confirmFixes = 3;
  static const double snapMinM = 15.0;
  static const double leaveMinM = 25.0;
  static const double leaveAccFactor = 1.5;
  static const int leaveAfterFixes = 2;
  static const double jumpSlackM = 10.0;
  static const double defaultAccuracyM = 15.0;

  int _consistent = 0;
  int _beyond = 0;
  bool _snapped = false;
  double? _lastAlong;
  ml.Geographic? _lastFix;

  bool get isSnapped => _snapped;

  void reset() {
    _consistent = 0;
    _beyond = 0;
    _snapped = false;
    _lastAlong = null;
    _lastFix = null;
  }

  DisplayPosition update({
    required TrackMatchDetail detail,
    required ml.Geographic fix,
    required double accuracyM,
  }) {
    final acc = (accuracyM.isFinite && accuracyM > 0)
        ? accuracyM
        : defaultAccuracyM;
    final mp = detail.matchedPoint;
    final matchUsable =
        mp.lat.isFinite && mp.lon.isFinite && detail.alongTrackMeters.isFinite;
    final distToMatch = matchUsable
        ? ml.SphericalGreatCircle(fix).distanceTo(mp)
        : double.infinity;

    final prevFix = _lastFix;
    final prevAlong = _lastAlong;
    final stepM = prevFix == null
        ? 0.0
        : ml.SphericalGreatCircle(prevFix).distanceTo(fix);
    final alongJump = (prevAlong == null || !matchUsable)
        ? 0.0
        : (detail.alongTrackMeters - prevAlong).abs();
    final consistent =
        matchUsable &&
        !detail.isOffTrail &&
        detail.consecutiveOffTrailFixes == 0 &&
        alongJump <= stepM + 2.0 * acc + jumpSlackM;
    _lastFix = fix;
    _lastAlong = matchUsable ? detail.alongTrackMeters : null;
    _consistent = consistent ? _consistent + 1 : 0;

    if (_snapped) {
      final leaveM = max(leaveMinM, leaveAccFactor * acc);
      if (!matchUsable || detail.isOffTrail) {
        _leave();
      } else if (distToMatch > leaveM) {
        _beyond++;
        if (_beyond >= leaveAfterFixes) _leave();
      } else {
        _beyond = 0;
      }
    } else if (_consistent >= confirmFixes &&
        distToMatch <= max(snapMinM, acc)) {
      _snapped = true;
      _beyond = 0;
    }

    return _snapped
        ? DisplayPosition(
            lat: mp.lat,
            lon: mp.lon,
            accuracyM: acc,
            snapped: true,
          )
        : DisplayPosition(
            lat: fix.lat,
            lon: fix.lon,
            accuracyM: acc,
            snapped: false,
          );
  }

  void _leave() {
    _snapped = false;
    _beyond = 0;
    _consistent = 0;
  }
}

/// Owns along-track GPX matching, ETA & ridge-sunset calculation, cooperative
/// GPS fusion & 1 Hz Tobler pace coasting, off-trail alert gating, and terrain
/// worker / Valhalla off-trail rerouting.
class NavTrackProgressController {
  NavTrackProgressController({
    required this.isRecording,
    required this.demGrid,
    required this._isActive,
    required this._isFrozen,
    required this._isOnline,
    required this._isLiveConfigured,
    required this._localeCode,
    required this._userAltitudeM,
    required this._currentGeoFix,
    required this._lastInterpolatedPosition,
    required this._onAnimateMarkerTo,
    required this._onPushOffTrailSource,
    required this._onPushOffTrailGeoJson,
    required this._onOffTrailAlert,
    this._onOffTrailAlertWithSide,
    this._onPushOffTrailCandidates,
    this._resolveBreadcrumb,
    this._resolveBatteryPercent,
    this._latestRawSelfFix,
    this._resolvePeerObservations,
    this._resolveSupportDirPath,
    this._resolveDeviceToken,
    this._resolveApiBaseUrl,
    this._resolveDio,
    this._resolveDocumentsDirPath,
    this._resolvePreferredPaths,
    this._recentSteps,
    this._isUserStill,
    this._resolveInitialPaceFactor,
    WrongDirectionDetector? wrongDirectionDetector,
    DateTime Function()? clock,
  }) : _wrongDirectionDetector =
           wrongDirectionDetector ?? WrongDirectionDetector(),
       _clock = clock ?? DateTime.now;

  final bool isRecording;
  final DemTileGrid demGrid;
  final bool Function() _isActive;
  final bool Function() _isFrozen;
  final bool Function() _isOnline;
  final bool Function() _isLiveConfigured;
  final String Function() _localeCode;
  final double? Function() _userAltitudeM;
  final ml.Geographic? Function() _currentGeoFix;
  final ml.Geographic? Function() _lastInterpolatedPosition;
  final void Function(double lat, double lon, double accuracy)
  _onAnimateMarkerTo;
  final void Function(OffTrailRerouteResult? reroute) _onPushOffTrailSource;
  final void Function(String geoJsonString) _onPushOffTrailGeoJson;
  final void Function(OffTrailAlert alert, double crossTrackMeters)
  _onOffTrailAlert;
  final void Function(
    OffTrailAlert alert,
    double crossTrackMeters,
    OffTrailSide side,
  )?
  _onOffTrailAlertWithSide;
  final void Function({
    required bool sheetOpen,
    required OffTrailReturnChoice selectedChoice,
    BacktrackRoute? backtrack,
    OffTrailRerouteResult? shortest,
    OffTrailRerouteResult? minClimb,
  })?
  _onPushOffTrailCandidates;
  final List<Wpt> Function()? _resolveBreadcrumb;
  final int? Function()? _resolveBatteryPercent;
  final SelfGpsObservation? Function()? _latestRawSelfFix;
  final List<PeerGpsObservation> Function(int nowMs)? _resolvePeerObservations;
  final Future<String> Function()? _resolveSupportDirPath;
  final Future<String> Function()? _resolveDeviceToken;
  final String? Function()? _resolveApiBaseUrl;
  final Dio Function()? _resolveDio;
  final Future<String> Function()? _resolveDocumentsDirPath;
  final List<List<ml.Geographic>> Function(ml.Geographic around)?
  _resolvePreferredPaths;
  final int? Function(Duration window)? _recentSteps;
  final bool Function()? _isUserStill;
  final double Function()? _resolveInitialPaceFactor;
  final WrongDirectionDetector _wrongDirectionDetector;
  final DateTime Function() _clock;

  /// Window for „steps in the last N seconds” (T9).
  static const Duration motionWindow = Duration(seconds: 15);
  static const int tetherMinOwnFixAgeMs = 30000;
  static const double tetherCoLocatedM = 30.0;
  static const int tetherCoLocatedWindowMs = 30000;
  static const double tetherDriftBaseM = 30.0;
  static const double tetherDriftMps = 1.5;
  static const double metersPerStep = 0.9;
  static const int reportFixMaxAgeMs = 60000;

  SelfGpsObservation? _lastOwnFix;
  Set<String> _peersNearLastOwnFix = <String>{};
  double? _alongAtLastOwnFix;

  TrackPositionMatcher? _trackMatcher;
  EtaCalculator? _etaCalculator;
  List<NavTrackPoint> _navTrackPoints = const <NavTrackPoint>[];
  GpsPaceCoaster? _paceCoaster;
  Timer? _coasterTimer;
  NavTerrainWorkerIsolate? _terrainWorker;

  // Wave F E3: once a worker was requested, reroutes never fall back to A*
  // on the UI isolate; a failed spawn is retried at most every 30 s.
  bool _terrainWorkerRequested = false;
  DateTime? _terrainWorkerFailedAt;
  void Function()? _retryTerrainWorkerSpawn;
  static const Duration _kWorkerRetryInterval = Duration(seconds: 30);

  // Wave F B4: the group, standing together, can veto a jump of my own fix.
  final GroupConsensusGuard _consensus = GroupConsensusGuard();

  final ValueNotifier<double?> _liveTrackMeters = ValueNotifier<double?>(null);
  final ValueNotifier<EtaSnapshot?> _etaNotifier = ValueNotifier<EtaSnapshot?>(
    null,
  );
  final ValueNotifier<int> _progressTick = ValueNotifier<int>(0);
  int _progressBatchDepth = 0;
  bool _progressDirty = false;
  final ValueNotifier<OffTrailRerouteResult?> _offTrailNotifier =
      ValueNotifier<OffTrailRerouteResult?>(null);
  final ValueNotifier<List<FlSpot>?> _offTrailChartSpots =
      ValueNotifier<List<FlSpot>?>(null);
  final ValueNotifier<TrailSolarForecast?> _solarForecastNotifier =
      ValueNotifier<TrailSolarForecast?>(null);
  final ValueNotifier<GpsSignalState> _gpsSignalState =
      ValueNotifier<GpsSignalState>(GpsSignalState.good);
  final ValueNotifier<double> _effectiveGpsAccuracy = ValueNotifier<double>(
    15.0,
  );
  final ValueNotifier<double?> _farPreviewDistanceM = ValueNotifier<double?>(
    null,
  );
  final ValueNotifier<bool> _accessRouteLoading = ValueNotifier<bool>(false);
  final ValueNotifier<bool> _showingAccessRoute = ValueNotifier<bool>(false);
  final ValueNotifier<OffTrailOptionsSnapshot> _offTrailOptionsNotifier =
      ValueNotifier<OffTrailOptionsSnapshot>(const OffTrailOptionsSnapshot());

  OffTrailAlertGate _offTrailAlertGate = OffTrailAlertGate();
  final MoveOrElapsedGate _rerouteGate = MoveOrElapsedGate(
    minDistanceMeters: 20.0,
    minElapsed: const Duration(seconds: 10),
  );

  OffTrailMode _offTrailMode = OffTrailMode.minClimb;
  OffTrailMode? _lastRerouteCalcMode;
  OffTrailReturnChoice _selectedReturnChoice = OffTrailReturnChoice.backtrack;
  bool _hasUserSelectedChoice = false;
  bool _offTrailSheetOpen = false;
  BacktrackRoute? _latestBacktrack;
  OffTrailRerouteResult? _latestShortest;
  OffTrailRerouteResult? _latestMinClimb;
  double _lastCrossTrackM = 0.0;
  bool _isConfirmedOffTrail = false;
  OffTrailSide _lastSide = OffTrailSide.unknown;
  double? _lastMatchedAlongTrackM;
  bool _demFallbackPrefetchStarted = false;
  int _rerouteGeneration = 0;
  CancelToken? _valhallaRerouteCancelToken;
  Set<String> _lastCoLocatedPeerIds = <String>{};
  int _matchFixSeq = 0;
  int _latestAppliedMatchSeq = 0;
  bool _isCyclingNav = false;
  List<String> _localDemArchives = const <String>[];
  bool _spawnWorkerEnabled = true;
  bool _routeReplaced = false;
  bool _trailSwitched = false;
  RouteReplaceReason? _lastReplaceReason;
  int _routeGeneration = 0;
  int _workerSpawnGeneration = 0;
  String? _trailId;
  String? _trailName;
  Future<void>? _restoreFuture;
  final ValueNotifier<List<NavTrackPoint>?> _activeRouteOverride =
      ValueNotifier<List<NavTrackPoint>?>(null);

  bool get activeRouteReplaced => _routeReplaced;
  RouteReplaceReason? get lastReplaceReason => _lastReplaceReason;
  ValueListenable<List<NavTrackPoint>?> get activeRouteOverride =>
      _activeRouteOverride;
  String? get activeTrailId => _trailId;
  String? get activeTrailName => _trailName;
  @visibleForTesting
  Future<void>? get pendingRestore => _restoreFuture;

  static const Duration routeSwitchOfferTtl = Duration(minutes: 10);
  static const Duration offlineAlertMute = Duration(minutes: 30);

  late final AlternateRouteDetector _alternateDetector = AlternateRouteDetector(
    clock: _clock,
  );
  final ValueNotifier<RouteSwitchOffer?> _routeSwitchOffer =
      ValueNotifier<RouteSwitchOffer?>(null);
  final ValueNotifier<RouteSwitchOfflineOffer?> _routeSwitchOfflineOffer =
      ValueNotifier<RouteSwitchOfflineOffer?>(null);
  DateTime? _offerShownAt;
  DateTime? _offTrailMutedUntil;
  int _altRequestSeq = 0;
  CancelToken? _altCancelToken;
  Future<void>? _alternateFetch;

  ValueListenable<RouteSwitchOffer?> get routeSwitchOffer => _routeSwitchOffer;
  ValueListenable<RouteSwitchOfflineOffer?> get routeSwitchOfflineOffer =>
      _routeSwitchOfflineOffer;
  final ValueNotifier<WrongDirectionSnapshot?> _wrongDirectionPrompt =
      ValueNotifier<WrongDirectionSnapshot?>(null);
  ValueListenable<WrongDirectionSnapshot?> get wrongDirectionPrompt =>
      _wrongDirectionPrompt;
  late final PathChangeStateMachine _pathChangeStateMachine =
      PathChangeStateMachine(clock: _clock);
  final ValueNotifier<PathChangeSnapshot> _pathChangeState =
      ValueNotifier<PathChangeSnapshot>(const PathChangeSnapshot.onRoute());
  ValueListenable<PathChangeSnapshot> get pathChangeState => _pathChangeState;
  @visibleForTesting
  Future<void>? get pendingAlternateFetch => _alternateFetch;

  final DisplaySnapper _displaySnapper = DisplaySnapper();
  final ValueNotifier<DisplayPosition?> _displayPosition =
      ValueNotifier<DisplayPosition?>(null);

  /// Contract C-8: where the dot is drawn. Null before the first fix.
  ValueListenable<DisplayPosition?> get displayPosition => _displayPosition;

  void _publishDisplay(
    double lat,
    double lon,
    double accuracyM, {
    required bool snapped,
  }) {
    if (!lat.isFinite ||
        !lon.isFinite ||
        lat.abs() > 85.05 ||
        lon.abs() > 180.0) {
      return;
    }
    final acc = accuracyM.isFinite && accuracyM > 0
        ? accuracyM
        : DisplaySnapper.defaultAccuracyM;
    _displayPosition.value = DisplayPosition(
      lat: lat,
      lon: lon,
      accuracyM: acc,
      snapped: snapped,
    );
  }

  /// Contract C-8 feed, called by the per-fix handler (G1) with every
  /// FilteredFix. When navigating with a matcher the match path publishes
  /// the (possibly snapped) dot; recordings and the time before the trail
  /// loads get the visually smoothed display coordinate when available.
  void onFilteredFix(FilteredFix fix) {
    if (!isRecording && _trackMatcher != null) return;
    _publishDisplay(
      fix.displayLat ?? fix.lat,
      fix.displayLon ?? fix.lon,
      fix.accuracyM,
      snapped: false,
    );
  }

  ValueNotifier<double?> get liveTrackMeters => _liveTrackMeters;
  ValueListenable<EtaSnapshot?> get etaListenable => _etaNotifier;

  /// Coalesced revision counter ticked once per navigation progress update
  /// (after both along-track distance and ETA have been updated), avoiding
  /// duplicate listener execution (`NAV-01`).
  ValueListenable<int> get progressListenable => _progressTick;

  void _runProgressUpdate(void Function() fn) {
    _progressBatchDepth++;
    try {
      fn();
    } finally {
      _progressBatchDepth--;
      if (_progressBatchDepth == 0 && _progressDirty) {
        _progressDirty = false;
        _progressTick.value++;
      }
    }
  }

  void _markProgressUpdated() {
    if (_progressBatchDepth > 0) {
      _progressDirty = true;
    } else {
      _progressTick.value++;
    }
  }
  ValueListenable<OffTrailRerouteResult?> get offTrailListenable =>
      _offTrailNotifier;
  ValueListenable<OffTrailOptionsSnapshot> get offTrailOptions =>
      _offTrailOptionsNotifier;
  ValueListenable<List<FlSpot>?> get offTrailChartSpots => _offTrailChartSpots;
  ValueListenable<TrailSolarForecast?> get solarForecastListenable =>
      _solarForecastNotifier;
  ValueListenable<GpsSignalState> get gpsSignalState => _gpsSignalState;
  ValueListenable<double> get effectiveGpsAccuracy => _effectiveGpsAccuracy;
  ValueListenable<double?> get farPreviewDistanceM => _farPreviewDistanceM;
  ValueListenable<bool> get accessRouteLoading => _accessRouteLoading;
  ValueListenable<bool> get showingAccessRouteListenable => _showingAccessRoute;

  TrackPositionMatcher? get trackMatcher => _trackMatcher;
  EtaCalculator? get etaCalculator => _etaCalculator;
  List<NavTrackPoint> get navTrackPoints => _navTrackPoints;
  OffTrailMode get offTrailMode => _offTrailMode;
  OffTrailReturnChoice get selectedOffTrailChoice => _effectiveReturnChoice();
  bool get isOffTrailSheetOpen => _offTrailSheetOpen;
  bool get isOffTrailAlerting => _offTrailAlertGate.isAlerting;
  double get lastCrossTrackMeters => _lastCrossTrackM;
  OffTrailSide get lastOffTrailSide => _lastSide;
  double? get lastMatchedAlongTrackM => _lastMatchedAlongTrackM;
  bool get showingAccessRoute => _showingAccessRoute.value;
  bool get isCycling => _etaCalculator?.isCycling ?? false;

  /// Builds [_trackMatcher] from the navigated trail's [gpx] once, using
  /// [buildRawTrackPoints] so switchbacks are not chord-cut.
  void initTrackMatcher(Gpx? gpx) {
    if (gpx == null || _trackMatcher != null) return;
    final raw = buildRawTrackPoints(gpx);
    if (raw.length < 2) return;
    _trackMatcher = TrackPositionMatcher(
      shape: raw.map((p) => p.lonlat).toList(growable: false),
      cumulativeMeters: raw.map((p) => p.distanceM).toList(growable: false),
    );
  }

  void initTrailNavigation(
    Trail trail, {
    required bool isCycling,
    required List<String> localDemArchives,
    bool spawnWorker = true,
    double? initialPaceFactor,
  }) {
    _isCyclingNav = isCycling;
    _localDemArchives = List<String>.from(localDemArchives);
    _spawnWorkerEnabled = spawnWorker;
    _trailId ??= trail.id;
    _trailName ??= trail.name;
    if (_routeReplaced) return;

    final gpx = trail.expand?.gpx;
    if (gpx == null) return;
    initTrackMatcher(gpx);
    if (_etaCalculator != null) return;

    final navPoints = extractNavTrackPoints(gpx);
    if (navPoints.length < 2) return;
    _navTrackPoints = navPoints;

    _trackMatcher ??= TrackPositionMatcher(
      shape: navPoints.map((p) => p.geographic).toList(growable: false),
      cumulativeMeters: navPoints
          .map((p) => p.distanceM)
          .toList(growable: false),
    );

    final calc = EtaCalculator.fromPoints(
      navPoints,
      isCycling: isCycling,
      initialPaceFactor:
          initialPaceFactor ?? _resolveInitialPaceFactor?.call() ?? 1.0,
    );
    _etaCalculator = calc;
    _paceCoaster = GpsPaceCoaster(navPoints, isCycling: isCycling);
    _etaNotifier.value = calc.compute(0.0);
    _markProgressUpdated();
    updateSolarForecast();

    demGrid.setDemArchivePaths(localDemArchives);
    _restoreFuture = _restoreOverrideThenSpawn(navPoints);
  }

  /// Resumed session with a saved replacement → restore it; otherwise spawn
  /// the worker on the GPX route exactly as before.
  Future<void> _restoreOverrideThenSpawn(List<NavTrackPoint> gpxPoints) async {
    ActiveRouteOverride? saved;
    try {
      saved = await (await _overrideStore())?.load();
    } catch (_) {
      saved = null;
    }
    if (!_isActive() || _routeReplaced) return;
    if (saved != null) {
      final hasSwitchedTrail =
          saved.trailId != null && saved.trailId!.isNotEmpty;
      final restoredReason =
          saved.reason == RouteReplaceReason.switchTrail.name
          ? RouteReplaceReason.switchTrail
          : RouteReplaceReason.alternatePath;
      await replaceActiveRoute(
        saved.points,
        reason: RouteReplaceReason.restore,
        newTrailId: hasSwitchedTrail ? saved.trailId : null,
        newTrailName: hasSwitchedTrail ? saved.trailName : null,
        restoredReason: restoredReason,
      );
      return;
    }
    if (_spawnWorkerEnabled) _spawnWorker(gpxPoints);
  }

  Future<ActiveRouteOverrideStore?> _overrideStore() async {
    try {
      final path = _resolveDocumentsDirPath != null
          ? await _resolveDocumentsDirPath()
          : (await getApplicationDocumentsDirectory()).path;
      return ActiveRouteOverrideStore(directoryPath: path);
    } catch (_) {
      return null;
    }
  }

  /// The worker spawn, extracted unchanged from the old initTrailNavigation,
  /// plus a generation guard so a replaced route never gets an old worker.
  void _spawnWorker(List<NavTrackPoint> navPoints) {
    final myGen = ++_workerSpawnGeneration;
    final corridorGeos = navPoints
        .map((p) => p.geographic)
        .toList(growable: false);

    // Wave F E3 (G5 I-7): once a worker was requested, reroutes never fall
    // back to A* on the UI isolate; a failed spawn is retried at most every
    // 30 s from recomputeOffTrailReroute.
    _terrainWorkerRequested = true;
    _terrainWorkerFailedAt = null;
    _retryTerrainWorkerSpawn = () => _spawnWorker(navPoints);

    unawaited(() async {
      try {
        final supportDirPath = _resolveSupportDirPath != null
            ? await _resolveSupportDirPath()
            : (await getApplicationSupportDirectory()).path;
        final token = _resolveDeviceToken != null
            ? await _resolveDeviceToken()
            : '';
        if (!_isActive() || myGen != _workerSpawnGeneration) return;
        final apiUrl = _resolveApiBaseUrl?.call();
        final worker = await NavTerrainWorkerIsolate.spawn(
          trailPoints: navPoints,
          isCycling: _isCyclingNav,
          localeCode: _localeCode(),
          demTileUrlTemplate: demGrid.tileUrlTemplate,
          cacheRootPath: supportDirPath,
          demArchivePaths: _localDemArchives,
          apiBaseUrl: (apiUrl == null || apiUrl.contains('unconfigured'))
              ? null
              : apiUrl,
          deviceToken: token,
          onHybridRerouteReady: (hybrid) {
            if (!_isActive() ||
                hybrid.generation != _rerouteGeneration ||
                _farPreviewDistanceM.value != null) {
              return;
            }
            applyWorkerRerouteResponse(hybrid);
          },
        );
        if (!_isActive() || myGen != _workerSpawnGeneration) {
          await worker.dispose();
          return;
        }
        _terrainWorker = worker;
        _terrainWorkerFailedAt = null;
        await worker.prefetchCorridor(corridorGeos);
        if (_isActive()) {
          updateSolarForecast();
        }
      } catch (e) {
        if (myGen != _workerSpawnGeneration) return;
        _terrainWorkerFailedAt = _clock();
        CrashLog.instance.record(
          'note',
          'terrain worker spawn failed',
          data: <String, Object?>{'error': '$e'},
        );
      }
    }());
  }

  void _commitRouteGeometry(
    List<NavTrackPoint> clean, {
    required bool preserveCurrentAlong,
  }) {
    clearOffTrailState();
    _alternateDetector.reset();
    _pathChangeStateMachine.reset();
    _pathChangeState.value = _pathChangeStateMachine.snapshot;
    _wrongDirectionDetector.reset();
    _wrongDirectionPrompt.value = null;
    _altRequestSeq++;
    _altCancelToken?.cancel('route replaced');
    _altCancelToken = null;
    _routeSwitchOffer.value = null;
    _routeSwitchOfflineOffer.value = null;
    _offerShownAt = null;
    _offTrailMutedUntil = null;

    final oldWorker = _terrainWorker;
    _terrainWorker = null;
    _workerSpawnGeneration++;
    if (oldWorker != null) unawaited(oldWorker.dispose());
    _latestAppliedMatchSeq = ++_matchFixSeq;

    _navTrackPoints = List<NavTrackPoint>.unmodifiable(clean);
    _trackMatcher = TrackPositionMatcher(
      shape: clean.map((p) => p.geographic).toList(growable: false),
      cumulativeMeters: clean.map((p) => p.distanceM).toList(growable: false),
    );
    final previousPaceFactor =
        _etaCalculator?.paceFactor ?? _resolveInitialPaceFactor?.call() ?? 1.0;
    final calc = EtaCalculator.fromPoints(
      clean,
      isCycling: _isCyclingNav,
      initialPaceFactor: previousPaceFactor,
    );
    _etaCalculator = calc;
    _paceCoaster = GpsPaceCoaster(clean, isCycling: _isCyclingNav);
    _offTrailAlertGate = OffTrailAlertGate();
    _displaySnapper.reset();
    _routeReplaced = true;
    _routeGeneration++;

    _lastCrossTrackM = 0.0;
    _isConfirmedOffTrail = false;
    _lastSide = OffTrailSide.unknown;
    _alongAtLastOwnFix = null;
    final pos = _currentGeoFix() ?? _lastInterpolatedPosition();
    final along = (preserveCurrentAlong && pos != null)
        ? _nearestAlongTrackM(pos)
        : 0.0;
    _runProgressUpdate(() {
      _lastMatchedAlongTrackM = along;
      _publishAlong(along);
      _farPreviewDistanceM.value = null;
      _showingAccessRoute.value = false;
      _etaNotifier.value = calc.compute(along, now: _clock());
      _markProgressUpdated();
    });
    updateSolarForecast();
    _activeRouteOverride.value = _navTrackPoints;
  }

  /// Contract C-8. Keeps breadcrumb, stats, recording and group.
  Future<void> replaceActiveRoute(
    List<NavTrackPoint> route, {
    required RouteReplaceReason reason,
    String? newTrailId,
    String? newTrailName,
    RouteReplaceReason? restoredReason,
  }) async {
    if (!_isActive()) return;
    final clean = NavSessionValidator.sanitizeRoute(route);
    if (clean.length < 2) {
      navSessionIssueSink(
        'bad_session',
        'replaceActiveRoute: unusable route',
        <String, Object?>{'reason': reason.name, 'points': route.length},
      );
      return;
    }

    _lastReplaceReason = reason == RouteReplaceReason.restore
        ? (restoredReason ??
              ((newTrailId != null && newTrailId.isNotEmpty)
                  ? RouteReplaceReason.switchTrail
                  : RouteReplaceReason.alternatePath))
        : reason;
    if (reason == RouteReplaceReason.switchTrail ||
        (reason == RouteReplaceReason.restore &&
            newTrailId != null &&
            newTrailId.isNotEmpty)) {
      _trailSwitched = true;
      _trailId = newTrailId ?? _trailId;
      _trailName = newTrailName ?? _trailName;
    }

    _commitRouteGeometry(
      clean,
      preserveCurrentAlong: reason == RouteReplaceReason.restore,
    );

    if (reason != RouteReplaceReason.restore) {
      final store = await _overrideStore();
      await store?.save(
        ActiveRouteOverride(
          reason: reason.name,
          points: _navTrackPoints,
          trailId: _trailSwitched ? _trailId : null,
          trailName: _trailSwitched ? _trailName : null,
        ),
      );
    }
    if (_spawnWorkerEnabled && _isActive()) _spawnWorker(_navTrackPoints);
  }

  /// Applies a 1-tap reversed version of the active trail (`DJ-5`, `J1-4`),
  /// rebuilding matcher/ETA/coaster/worker while preserving `rawBreadcrumb`.
  Future<bool> applyReversedTrack(List<NavTrackPoint> reversedRoute) async {
    if (!_isActive()) return false;
    final clean = NavSessionValidator.sanitizeRoute(reversedRoute);
    if (clean.length < 2) return false;

    _lastReplaceReason = _trailSwitched ? RouteReplaceReason.switchTrail : null;
    _commitRouteGeometry(clean, preserveCurrentAlong: true);

    if (_spawnWorkerEnabled && _isActive()) _spawnWorker(_navTrackPoints);
    return true;
  }

  /// Silences wrong-direction alerts for the rest of the session (`Keep`).
  void suppressWrongDirectionForSession() {
    _wrongDirectionDetector.suppressForSession();
    _wrongDirectionPrompt.value = null;
  }

  /// Fuses [selfFix] with co-located group peers (when navigating) and updates
  /// [effectiveGpsAccuracy].
  FusedGpsResult? fuseIncomingFix(
    SelfGpsObservation selfFix, {
    required double rawAccuracy,
    required int nowMs,
  }) {
    final peers =
        _resolvePeerObservations?.call(nowMs) ?? const <PeerGpsObservation>[];
    if (selfFix.lat.isFinite && selfFix.lon.isFinite) {
      _lastOwnFix = selfFix;
      final selfGeo = ml.Geographic(lat: selfFix.lat, lon: selfFix.lon);
      _peersNearLastOwnFix = <String>{
        for (final p in peers)
          if (p.lat.isFinite &&
              p.lon.isFinite &&
              (selfFix.timestampMs - p.updatedAtMs).abs() <=
                  tetherCoLocatedWindowMs &&
              ml.SphericalGreatCircle(selfGeo)
                      .distanceTo(ml.Geographic(lat: p.lat, lon: p.lon)) <=
                  tetherCoLocatedM)
            p.memberId,
      };
    }
    final fused = CooperativeGpsFusion.fuse(
      selfFix: selfFix,
      peers: peers,
      lastCoLocatedPeerIds: _lastCoLocatedPeerIds,
      nowMs: nowMs,
      consensus: _consensus,
      recentSteps: _recentSteps,
    );
    if (fused != null) {
      _lastCoLocatedPeerIds = fused.coLocatedPeerIds;
      _effectiveGpsAccuracy.value = fused.accuracy;
    } else {
      _effectiveGpsAccuracy.value = rawAccuracy;
    }
    return fused;
  }

  void clearCoLocatedPeers() {
    _lastCoLocatedPeerIds = <String>{};
    _consensus.reset();
  }

  void syncCoasterTimer({
    required bool uiVisible,
    required bool isStationarySleep,
  }) {
    if (isRecording) return;
    final shouldTick = uiVisible && !_isFrozen() && !isStationarySleep;
    if (shouldTick && _coasterTimer == null) {
      _coasterTimer = Timer.periodic(
        const Duration(seconds: 1),
        (_) => onCoasterTick(),
      );
    } else if (!shouldTick && _coasterTimer != null) {
      _coasterTimer?.cancel();
      _coasterTimer = null;
    }
  }

  void onCoasterTick() {
    if (!_isActive() || isRecording || _paceCoaster == null) return;
    final nowMs = _clock().millisecondsSinceEpoch;
    final rawSelf = _latestRawSelfFix?.call();

    // Own fix still fresh (≤ 6 s): nothing to bridge.
    if (rawSelf != null &&
        (nowMs - rawSelf.timestampMs) <= CooperativeGpsFusion.maxOwnFixAgeMs) {
      return;
    }

    // T9: a missing fix while standing still is not a weak signal — the
    // last position is still right. Do nothing.
    if (!_userIsMoving()) return;

    if (rawSelf != null &&
        nowMs - rawSelf.timestampMs >= tetherMinOwnFixAgeMs) {
      final tethered = _tetherToCoLocatedPeer(rawSelf, nowMs);
      if (tethered != null) {
        _lastCoLocatedPeerIds = tethered.coLocatedPeerIds;
        _effectiveGpsAccuracy.value = tethered.accuracy;
        _gpsSignalState.value = GpsSignalState.cooperative;
        _onAnimateMarkerTo(tethered.lat, tethered.lon, tethered.accuracy);
        _publishDisplay(
          tethered.lat,
          tethered.lon,
          tethered.accuracy,
          snapped: false,
        );
        final matcher = _trackMatcher;
        if (matcher != null) {
          final detail = matcher.matchDetailed(
            tethered.geographic,
            accuracy: tethered.accuracy,
          );
          if (detail != null) {
            _runProgressUpdate(() {
              _isConfirmedOffTrail = detail.isOffTrail;
              _lastMatchedAlongTrackM = detail.alongTrackMeters;
              _publishAlong(detail.alongTrackMeters);
              _etaNotifier.value = _etaCalculator?.compute(
                detail.alongTrackMeters,
              );
              _markProgressUpdated();
            });
          }
        }
        return;
      }
    }

    if (_isConfirmedOffTrail) return;

    final coast = _paceCoaster!.tickCoasting(
      nowMs,
      _etaCalculator?.paceFactor ?? 1.0,
      _isFrozen(),
      _isConfirmedOffTrail,
    );
    if (coast == null) return;

    var alongM = coast.effectiveAlongM;
    var lat = coast.lat;
    var lon = coast.lon;
    final cap = _coastCapAlongM(nowMs);
    if (cap != null && alongM > cap) {
      alongM = cap;
      final p = _paceCoaster!.interpolateAt(cap);
      lat = p.lat;
      lon = p.lon;
    }

    _runProgressUpdate(() {
      _gpsSignalState.value = GpsSignalState.coasting;
      _effectiveGpsAccuracy.value = coast.effectiveAccuracyM;
      _lastMatchedAlongTrackM = alongM;
      _publishAlong(alongM);
      _etaNotifier.value = _etaCalculator?.compute(alongM);
      _markProgressUpdated();
    });
    _onAnimateMarkerTo(lat, lon, coast.effectiveAccuracyM);
    _publishDisplay(lat, lon, coast.effectiveAccuracyM, snapped: true);
  }

  /// Steps in the last 15 s when a counter exists; else the hardware
  /// still/moving flag; else (old wiring, tests) assume moving as before.
  bool _userIsMoving() {
    final steps = _recentSteps?.call(motionWindow);
    if (steps != null) return steps > 0;
    final still = _isUserStill?.call();
    if (still != null) return !still;
    return true;
  }

  /// Only peers that were within 30 m of me at my last own fix, and that are
  /// still within the distance two people walking together can drift apart.
  FusedGpsResult? _tetherToCoLocatedPeer(SelfGpsObservation self, int nowMs) {
    if (_peersNearLastOwnFix.isEmpty) return null;
    final ageS = (nowMs - self.timestampMs) / 1000.0;
    final maxDriftM = tetherDriftBaseM + tetherDriftMps * ageS;
    final selfGeo = ml.Geographic(lat: self.lat, lon: self.lon);
    final all =
        _resolvePeerObservations?.call(nowMs) ?? const <PeerGpsObservation>[];
    final candidates = <PeerGpsObservation>[
      for (final p in all)
        if (_peersNearLastOwnFix.contains(p.memberId) &&
            p.lat.isFinite &&
            p.lon.isFinite &&
            ml.SphericalGreatCircle(selfGeo)
                    .distanceTo(ml.Geographic(lat: p.lat, lon: p.lon)) <=
                maxDriftM)
          p,
    ];
    if (candidates.isEmpty) return null;
    final fused = CooperativeGpsFusion.fuse(
      selfFix: self,
      peers: candidates,
      lastCoLocatedPeerIds: _peersNearLastOwnFix,
      nowMs: nowMs,
    );
    return (fused != null && fused.source == FusedGpsSource.groupTether)
        ? fused
        : null;
  }

  /// Along-track ceiling for coasting: where the last own fix was matched
  /// plus the steps walked since × 0.9 m. Null without a step counter.
  double? _coastCapAlongM(int nowMs) {
    final anchor = _alongAtLastOwnFix;
    final own = _lastOwnFix;
    if (anchor == null || own == null) return null;
    final steps = _recentSteps?.call(
      Duration(milliseconds: max(0, nowMs - own.timestampMs)),
    );
    if (steps == null) return null;
    return anchor + max(0, steps) * metersPerStep;
  }

  /// Contract for reports, photos and SOS (C6): the last raw own fix with
  /// its accuracy when ≤ 60 s old; null → the caller keeps its fallback.
  SelfGpsObservation? positionForReports({int? nowMs}) {
    final f = _lastOwnFix;
    if (f == null) return null;
    final now = nowMs ?? _clock().millisecondsSinceEpoch;
    if (now - f.timestampMs > reportFixMaxAgeMs) return null;
    return f;
  }

  /// Every write of the chart marker goes through here: after a replace the
  /// chart's x-axis (the GPX) no longer matches, so the marker stays off.
  void _publishAlong(double alongM) {
    _liveTrackMeters.value = _routeReplaced ? null : alongM;
    _markProgressUpdated();
  }

  void handleNavMatchFix(
    geo.Position pos,
    ml.Geographic fix, {
    ml.Geographic? displayFix,
    TrackPositionMatcher? matcher,
    required double effectiveAccuracy,
    FusedGpsSource fusedSource = FusedGpsSource.self,
    required int nowMs,
  }) {
    final activeMatcher = matcher ?? _trackMatcher;
    if (activeMatcher == null) return;

    final seq = ++_matchFixSeq;
    final worker = _terrainWorker;
    if (worker != null && !worker.isDisposed) {
      unawaited(
        worker
            .matchFix(
              lat: fix.lat,
              lon: fix.lon,
              heading: pos.heading,
              headingAccuracy: pos.headingAccuracy,
              speed: pos.speed,
              accuracy: effectiveAccuracy,
              recordProgress: !_isFrozen(),
              nowMs: nowMs,
              activeOffTrail: _offTrailNotifier.value,
            )
            .then((resp) {
              if (!_isActive() ||
                  resp == null ||
                  seq < _latestAppliedMatchSeq) {
                return;
              }
              _latestAppliedMatchSeq = seq;
              applyNavMatchDetail(
                resp.detail,
                fix: fix,
                displayFix: displayFix,
                effectiveAccuracy: effectiveAccuracy,
                fusedSource: fusedSource,
                nowMs: nowMs,
                workerEta: resp.eta,
              );
            }),
      );
      return;
    }

    final detail = activeMatcher.matchDetailed(
      fix,
      heading: pos.heading,
      headingAccuracy: pos.headingAccuracy,
      speed: pos.speed,
      accuracy: effectiveAccuracy,
    );
    if (detail == null) return;
    _latestAppliedMatchSeq = seq;
    applyNavMatchDetail(
      detail,
      fix: fix,
      displayFix: displayFix,
      effectiveAccuracy: effectiveAccuracy,
      fusedSource: fusedSource,
      nowMs: nowMs,
    );
  }

  void applyNavMatchDetail(
    TrackMatchDetail detail, {
    required ml.Geographic fix,
    ml.Geographic? displayFix,
    required double effectiveAccuracy,
    required FusedGpsSource fusedSource,
    required int nowMs,
    EtaSnapshot? workerEta,
  }) => _runProgressUpdate(() => _applyNavMatchDetailInner(
    detail,
    fix: fix,
    displayFix: displayFix,
    effectiveAccuracy: effectiveAccuracy,
    fusedSource: fusedSource,
    nowMs: nowMs,
    workerEta: workerEta,
  ));

  void _applyNavMatchDetailInner(
    TrackMatchDetail detail, {
    required ml.Geographic fix,
    ml.Geographic? displayFix,
    required double effectiveAccuracy,
    required FusedGpsSource fusedSource,
    required int nowMs,
    EtaSnapshot? workerEta,
  }) {
    if (fusedSource != FusedGpsSource.groupTether &&
        detail.alongTrackMeters.isFinite) {
      _alongAtLastOwnFix = detail.alongTrackMeters;
    }
    final shownFix = displayFix ?? fix;
    if (shownFix.lat.isFinite && shownFix.lon.isFinite) {
      final shown = _displaySnapper.update(
        detail: detail,
        fix: shownFix,
        accuracyM: effectiveAccuracy,
      );
      _publishDisplay(
        shown.lat,
        shown.lon,
        shown.accuracyM,
        snapped: shown.snapped,
      );
    }
    final coastSnap = _paceCoaster?.ingestFix(
      lat: fix.lat,
      lon: fix.lon,
      accuracy: effectiveAccuracy,
      matchedAlongM: detail.alongTrackMeters,
      crossTrackM: detail.crossTrackMeters,
      isPaused: _isFrozen(),
      paceFactor: workerEta?.paceFactor ?? _etaCalculator?.paceFactor ?? 1.0,
      nowMs: nowMs,
      fusedSource: fusedSource,
    );

    if (coastSnap != null) {
      _gpsSignalState.value = coastSnap.signalState;
    }

    final effectiveAlongM =
        coastSnap?.effectiveAlongM ?? detail.alongTrackMeters;
    final suppressOffTrail = coastSnap?.suppressOffTrail ?? false;
    final effectiveOffTrail = detail.isOffTrail && !suppressOffTrail;
    _isConfirmedOffTrail = effectiveOffTrail;

    _lastCrossTrackM = detail.crossTrackMeters;
    if (_navTrackPoints.length >= 2) {
      final segIdx = detail.segmentIndex.clamp(0, _navTrackPoints.length - 2);
      _lastSide = sideOfTrail(
        user: fix,
        segStart: _navTrackPoints[segIdx].geographic,
        segEnd: _navTrackPoints[segIdx + 1].geographic,
      );
    } else {
      _lastSide = OffTrailSide.unknown;
    }

    handleOffTrailAlert(
      effectiveOffTrail: effectiveOffTrail,
      crossTrackMeters: detail.crossTrackMeters,
    );
    _feedAlternateDetector(
      fix: fix,
      offTrailConfirmed: effectiveOffTrail && _offTrailAlertGate.isAlerting,
      crossTrackM: detail.crossTrackMeters,
    );

    _lastMatchedAlongTrackM = effectiveAlongM;
    _publishAlong(effectiveAlongM);
    _evaluateWrongDirection(
      alongTrackM: detail.alongTrackMeters,
      crossTrackM: detail.crossTrackMeters,
      isOffTrail: effectiveOffTrail,
      fix: fix,
      now: _clock(),
    );

    // > 3000 m Calm Preview Mode: never draw automatic cross-country line.
    if (detail.crossTrackMeters > OffTrailRouter.farPreviewThresholdMeters) {
      _farPreviewDistanceM.value = detail.crossTrackMeters;
      if (!_showingAccessRoute.value && _offTrailNotifier.value != null) {
        clearOffTrailState();
      }
      _etaNotifier.value =
          workerEta ?? _etaCalculator?.compute(effectiveAlongM);
      return;
    }

    if (_farPreviewDistanceM.value != null) {
      _farPreviewDistanceM.value = null;
      if (_showingAccessRoute.value) {
        _showingAccessRoute.value = false;
        clearOffTrailState();
      }
    }

    final now = _clock();
    if (!effectiveOffTrail) {
      if (_offTrailNotifier.value != null) {
        clearOffTrailState();
      }
      if (workerEta == null) {
        _etaCalculator?.recordProgress(effectiveAlongM, now);
      }
      _etaNotifier.value =
          workerEta ?? _etaCalculator?.compute(effectiveAlongM, now: now);
      return;
    }

    if (_terrainWorker == null &&
        !_demFallbackPrefetchStarted &&
        _isOnline() &&
        demGrid.sampleElevation(fix.lat, fix.lon) == null) {
      _demFallbackPrefetchStarted = true;
      unawaited(
        demGrid.prefetchCorridor([fix, detail.matchedPoint]).then((_) {
          if (!_isActive() || _offTrailNotifier.value == null) return;
          final curPos = _rerouteGate.lastPosition;
          final curAlong = _lastMatchedAlongTrackM;
          if (curPos != null && curAlong != null) {
            recomputeOffTrailReroute(curPos, curAlong);
          }
        }),
      );
    }

    final shouldRecompute =
        _offTrailNotifier.value == null ||
        _lastRerouteCalcMode != _offTrailMode ||
        _rerouteGate.shouldFire(fix, now);

    if (shouldRecompute) {
      recomputeOffTrailReroute(fix, effectiveAlongM);
    } else {
      final active = _offTrailNotifier.value;
      _etaNotifier.value =
          workerEta ??
          _etaCalculator?.compute(
            effectiveAlongM,
            now: now,
            offTrailDistanceM: active?.distanceM,
            offTrailDurationSec: active?.estimatedSeconds,
            offTrailAscentM: active?.ascentM,
            rejoinAlongTrackM: active?.rejoinAlongTrackM,
          );
    }
  }

  bool _isUrgentConditions(DateTime now) {
    final bat = _resolveBatteryPercent?.call();
    if (bat != null && bat < 20) return true;
    final forecast = _solarForecastNotifier.value;
    final sunset =
        forecast?.finishRidgeSunset.ridgeSunset ??
        forecast?.finishRidgeSunset.astroSunset;
    if (sunset != null && !now.isBefore(sunset)) return true;
    return false;
  }

  void handleOffTrailAlert({
    required bool effectiveOffTrail,
    required double crossTrackMeters,
  }) {
    // Calm far-preview (> 3 km from the trail) never escalates or auto-opens
    // the off-trail sheet / check-in.
    if (crossTrackMeters > OffTrailRouter.farPreviewThresholdMeters) return;
    final mutedUntil = _offTrailMutedUntil;
    if (mutedUntil != null) {
      if (!effectiveOffTrail || !_clock().isBefore(mutedUntil)) {
        _offTrailMutedUntil = null; // back on the trail, or the 30 min are over
      } else {
        return;
      }
    }
    final now = _clock();
    final boundedCrossM =
        crossTrackMeters <= OffTrailRouter.farPreviewThresholdMeters
        ? crossTrackMeters
        : 0.0;
    final alert = _offTrailAlertGate.update(
      isOffTrail: effectiveOffTrail,
      now: now,
      crossTrackM: boundedCrossM,
      urgent: _isUrgentConditions(now),
    );
    if (alert != OffTrailAlert.none) {
      if (alert == OffTrailAlert.leftTrail) {
        _refreshBacktrackCandidate();
        _publishOffTrailOptions();
      }
      _onOffTrailAlert(alert, crossTrackMeters);
      _onOffTrailAlertWithSide?.call(alert, crossTrackMeters, _lastSide);
    }
  }

  void snoozeOffTrail() {
    _offTrailAlertGate.snooze(_clock());
  }

  void _evaluateWrongDirection({
    required double alongTrackM,
    required double crossTrackM,
    required bool isOffTrail,
    required ml.Geographic fix,
    required DateTime now,
  }) {
    if (isRecording ||
        !alongTrackM.isFinite ||
        crossTrackM > OffTrailRouter.farPreviewThresholdMeters) {
      return;
    }
    final snap = _wrongDirectionDetector.evaluate(
      alongTrackM: alongTrackM,
      crossTrackM: crossTrackM,
      isOffTrail: isOffTrail,
      userLat: fix.lat,
      userLon: fix.lon,
      timestamp: now,
    );
    if (snap.isWrongDirection) {
      _wrongDirectionDetector.markPrompted(now);
      _wrongDirectionPrompt.value = snap;
    } else if (_wrongDirectionPrompt.value != null) {
      if (snap.consecutiveReverseFixes == 0 && !isOffTrail) {
        _wrongDirectionPrompt.value = null;
      } else if (snap.consecutiveReverseFixes > 0) {
        _wrongDirectionPrompt.value = WrongDirectionSnapshot(
          isWrongDirection: true,
          consecutiveReverseFixes: snap.consecutiveReverseFixes,
          cumulativeReverseMeters: snap.cumulativeReverseMeters,
        );
      }
    }
  }

  void _feedAlternateDetector({
    required ml.Geographic fix,
    required bool offTrailConfirmed,
    required double crossTrackM,
  }) {
    if (isRecording || _navTrackPoints.length < 2) return;
    _expireRouteSwitchOffers();
    if (!offTrailConfirmed) {
      _routeSwitchOffer.value = null;
      _routeSwitchOfflineOffer.value = null;
    }
    if (_routeSwitchOffer.value != null ||
        _routeSwitchOfflineOffer.value != null) {
      return;
    }
    final fire = _alternateDetector.observe(
      user: fix,
      offTrailConfirmed: offTrailConfirmed,
      crossTrackM: crossTrackM,
      destination: _navTrackPoints.last.geographic,
    );
    if (fire) _alternateFetch = _fetchAlternate(fix);
  }

  void _expireRouteSwitchOffers() {
    final shownAt = _offerShownAt;
    if (shownAt == null) return;
    if (_clock().difference(shownAt) < routeSwitchOfferTtl) return;
    _offerShownAt = null;
    if (_routeSwitchOffer.value != null ||
        _routeSwitchOfflineOffer.value != null) {
      _routeSwitchOffer.value = null;
      _routeSwitchOfflineOffer.value = null;
      _alternateDetector.declined();
    }
  }

  Future<void> _fetchAlternate(ml.Geographic user) async {
    final seq = ++_altRequestSeq;
    final routeGen = _routeGeneration;
    final dest = _navTrackPoints.last;
    final destinationName = destinationNameFromTrailName(_trailName ?? '');

    ValhallaRouteToPoint res;
    if (!_isOnline() || !_isLiveConfigured()) {
      res = const ValhallaRouteToPoint(ValhallaRouteStatus.offline);
    } else {
      final worker = _terrainWorker;
      if (worker != null && !worker.isDisposed) {
        res = await worker.computeAltRoute(
          userPos: user,
          userEleM: _userAltitudeM(),
          destination: dest.geographic,
          destinationEleM: dest.ele,
          localeCode: _localeCode(),
        );
      } else {
        _altCancelToken?.cancel('superseded');
        final token = CancelToken();
        _altCancelToken = token;
        res = await OffTrailRouter.computeValhallaRouteToPoint(
          dio: _resolveDio?.call(),
          userPos: user,
          userEleM: _userAltitudeM(),
          target: dest.geographic,
          targetEleM: dest.ele,
          sampler: demGrid.sampleElevation,
          localeCode: _localeCode(),
          isCycling: isCycling,
          cancelToken: token,
          prefetchElevation: demGrid.prefetchCorridor,
        );
      }
    }

    if (!_isActive() || seq != _altRequestSeq || routeGen != _routeGeneration) {
      return;
    }
    if (!_offTrailAlertGate.isAlerting) {
      _alternateDetector.candidateUnavailable();
      return;
    }
    switch (res.status) {
      case ValhallaRouteStatus.offline:
        _alternateDetector.candidateUnavailable();
        _routeSwitchOfflineOffer.value = RouteSwitchOfflineOffer(
          destinationName: destinationName,
        );
        _offerShownAt = _clock();
      case ValhallaRouteStatus.none:
        _alternateDetector.candidateUnavailable();
      case ValhallaRouteStatus.ok:
        final calc = _etaCalculator;
        if (calc == null) {
          _alternateDetector.candidateUnavailable();
          return;
        }
        final total = calc.totalDistanceM;
        final along = (_lastMatchedAlongTrackM ?? 0.0).clamp(0.0, total);
        final offer = _alternateDetector.evaluateCandidate(
          candidate: res.points,
          remainingPlannedM: total - along,
          remainingPlannedBaseSec:
              calc.baseSecondsAt(total) - calc.baseSecondsAt(along),
          paceFactor: calc.paceFactor,
          destinationName: destinationName,
          isCycling: isCycling,
        );
        if (offer != null) {
          _routeSwitchOffer.value = offer;
          _offerShownAt = _clock();
        }
    }
  }

  /// „Schimbă ruta”.
  Future<void> acceptRouteSwitch() async {
    final offer = _routeSwitchOffer.value;
    if (offer == null) return;
    _routeSwitchOffer.value = null;
    _offerShownAt = null;
    await replaceActiveRoute(
      offer.route,
      reason: RouteReplaceReason.alternatePath,
    );
    _alternateDetector.accepted();
  }

  /// „Rămân pe traseu”.
  void declineRouteSwitch() {
    if (_routeSwitchOffer.value == null) return;
    _routeSwitchOffer.value = null;
    _offerShownAt = null;
    _alternateDetector.declined();
  }

  /// Offline „Da”: stop off-trail alerts for 30 min (or until back on a trail).
  void acceptOfflineAlternate() {
    _routeSwitchOfflineOffer.value = null;
    _offerShownAt = null;
    _offTrailMutedUntil = _clock().add(offlineAlertMute);
    _alternateDetector.snoozeFor(offlineAlertMute);
  }

  /// Offline „Nu”.
  void declineOfflineAlternate() {
    if (_routeSwitchOfflineOffer.value == null) return;
    _routeSwitchOfflineOffer.value = null;
    _offerShownAt = null;
    _alternateDetector.declined();
  }

  /// Evaluates whether the hiker has moved onto another downloaded catalog
  /// trail (`RD4-4` / D4) and publishes the updated [pathChangeState].
  void observeCatalogPathChange({
    required ml.Geographic position,
    required List<Trail> catalogTrails,
    double? crossTrackToActiveM,
    double? remainingPlannedSec,
  }) {
    if (isRecording) return;
    final effectiveCrossTrackM =
        crossTrackToActiveM ??
        (_trackMatcher?.nearestProjection(position)?.crossTrackMeters ??
            _lastCrossTrackM);
    final effectiveRemainingPlannedSec =
        remainingPlannedSec ?? _etaNotifier.value?.remainingSeconds.toDouble();
    _pathChangeState.value = _pathChangeStateMachine.observe(
      position: position,
      crossTrackToActiveM: effectiveCrossTrackM,
      activeTrailId: _trailId ?? '',
      catalogTrails: catalogTrails,
      paceFactor:
          _etaCalculator?.paceFactor ?? _resolveInitialPaceFactor?.call() ?? 1.0,
      isCycling: _isCyclingNav,
      remainingPlannedSec: effectiveRemainingPlannedSec,
      now: _clock(),
    );
  }

  /// Marks the active catalog path-change prompt accepted (`RD4-4`).
  void acceptCatalogPathChange() {
    _pathChangeStateMachine.acceptSwitch();
    _pathChangeState.value = _pathChangeStateMachine.snapshot;
  }

  /// Declines and snoozes catalog path-change prompts for [trailId] (`RD4-4`).
  void declineCatalogPathChange(String trailId) {
    _pathChangeStateMachine.declineAndSnooze(trailId, now: _clock());
    _pathChangeState.value = _pathChangeStateMachine.snapshot;
  }

  OffTrailReturnChoice _effectiveReturnChoice() {
    if (!_hasUserSelectedChoice) {
      return _latestBacktrack != null
          ? OffTrailReturnChoice.backtrack
          : OffTrailReturnChoice.shortest;
    }
    if (_selectedReturnChoice == OffTrailReturnChoice.backtrack &&
        _latestBacktrack == null) {
      return OffTrailReturnChoice.shortest;
    }
    return _selectedReturnChoice;
  }

  double _crossTrackToTrailM(double lat, double lon) {
    final matcher = _trackMatcher;
    if (matcher != null) {
      final proj = matcher.nearestProjection(
        ml.Geographic(lat: lat, lon: lon),
      );
      if (proj != null) return proj.crossTrackMeters;
    }
    return double.infinity;
  }

  double _nearestAlongTrackM(ml.Geographic pt) {
    final matcher = _trackMatcher;
    if (matcher != null) {
      final along = matcher.projectAlongTrack(pt);
      if (along != null) return along;
    }
    return _lastMatchedAlongTrackM ?? 0.0;
  }

  void _refreshBacktrackCandidate() {
    final crumb = _resolveBreadcrumb?.call();
    if (crumb == null || crumb.length < 2 || _navTrackPoints.length < 2) {
      _latestBacktrack = null;
      return;
    }
    _latestBacktrack = computeBacktrackRoute(
      breadcrumb: crumb,
      crossTrackM: _crossTrackToTrailM,
      sampler: demGrid.sampleElevation,
    );
  }

  void _publishOffTrailOptions() {
    _offTrailOptionsNotifier.value = OffTrailOptionsSnapshot(
      backtrack: _latestBacktrack,
      shortest: _latestShortest,
      minClimb: _latestMinClimb,
      crossTrackMeters: _lastCrossTrackM,
      side: _lastSide,
    );
  }

  OffTrailRerouteResult? _resolveActiveRerouteForUi() {
    final choice = _effectiveReturnChoice();
    switch (choice) {
      case OffTrailReturnChoice.backtrack:
        final bt = _latestBacktrack;
        if (bt != null) {
          return bt.toRerouteResult(
            rejoinAlongTrackM: _nearestAlongTrackM(bt.rejoinPoint),
          );
        }
        return _latestShortest ?? _latestMinClimb;
      case OffTrailReturnChoice.shortest:
        return _latestShortest ??
            _latestMinClimb ??
            _latestBacktrack?.toRerouteResult(
              rejoinAlongTrackM: _nearestAlongTrackM(
                _latestBacktrack!.rejoinPoint,
              ),
            );
      case OffTrailReturnChoice.minClimb:
        return _latestMinClimb ??
            _latestShortest ??
            _latestBacktrack?.toRerouteResult(
              rejoinAlongTrackM: _nearestAlongTrackM(
                _latestBacktrack!.rejoinPoint,
              ),
            );
    }
  }

  void _syncChosenVisualsAndEta({String? workerSingleGeoJson}) {
    final alongM = _lastMatchedAlongTrackM ?? 0.0;
    final active = _resolveActiveRerouteForUi();
    _offTrailNotifier.value = active;
    _offTrailChartSpots.value = active == null
        ? null
        : buildOffTrailChartSpots(alongM, active);
    _etaNotifier.value = _etaCalculator?.compute(
      alongM,
      now: _clock(),
      offTrailDistanceM: active?.distanceM,
      offTrailDurationSec: active?.estimatedSeconds,
      offTrailAscentM: active?.ascentM,
      rejoinAlongTrackM: active?.rejoinAlongTrackM,
    );
    _markProgressUpdated();

    final pushCandidates = _onPushOffTrailCandidates;
    if (pushCandidates != null) {
      pushCandidates(
        sheetOpen: _offTrailSheetOpen,
        selectedChoice: _effectiveReturnChoice(),
        backtrack: _latestBacktrack,
        shortest: _latestShortest,
        minClimb: _latestMinClimb,
      );
    } else if (workerSingleGeoJson != null) {
      _onPushOffTrailGeoJson(workerSingleGeoJson);
    } else {
      _onPushOffTrailSource(active);
    }
  }

  void clearOffTrailState() {
    _valhallaRerouteCancelToken?.cancel('cleared');
    _valhallaRerouteCancelToken = null;
    final nextGen = ++_rerouteGeneration;
    _terrainWorker?.cancelActiveReroutes(nextGen);
    _latestBacktrack = null;
    _latestShortest = null;
    _latestMinClimb = null;
    _hasUserSelectedChoice = false;
    _offTrailNotifier.value = null;
    _offTrailChartSpots.value = null;
    _publishOffTrailOptions();
    _rerouteGate.reset();
    _lastRerouteCalcMode = null;
    _demFallbackPrefetchStarted = false;
    _onPushOffTrailSource(null);
    _onPushOffTrailCandidates?.call(
      sheetOpen: false,
      selectedChoice: _selectedReturnChoice,
    );
  }

  void applyWorkerRerouteResponse(WorkerRerouteResponse resp) {
    _runProgressUpdate(() {
      _lastRerouteCalcMode = resp.result.mode;
      _rerouteGate.recordTimestampOnly(_clock());
      if (resp.result.mode == OffTrailMode.shortestSafe) {
        _latestShortest = resp.result;
      } else {
        _latestMinClimb = resp.result;
      }
      _publishOffTrailOptions();
      _syncChosenVisualsAndEta(workerSingleGeoJson: resp.geoJsonString);
      if (resp.eta != null &&
          _effectiveReturnChoice() != OffTrailReturnChoice.backtrack) {
        _etaNotifier.value = resp.eta;
        _markProgressUpdated();
      }
    });
  }

  void applyRerouteResult(
    OffTrailRerouteResult? reroute,
    ml.Geographic userPos,
    double alongTrackM,
  ) {
    final now = _clock();
    _rerouteGate.record(userPos, now);
    _lastRerouteCalcMode = _offTrailMode;
    if (reroute != null) {
      if (reroute.mode == OffTrailMode.shortestSafe) {
        _latestShortest = reroute;
      } else {
        _latestMinClimb = reroute;
      }
    }
    _publishOffTrailOptions();
    _syncChosenVisualsAndEta();
  }

  void recomputeOffTrailReroute(ml.Geographic userPos, double alongTrackM) {
    if (_navTrackPoints.length < 2) return;
    _valhallaRerouteCancelToken?.cancel('superseded');
    _valhallaRerouteCancelToken = null;
    final myGen = ++_rerouteGeneration;
    _rerouteGate.record(userPos, _clock());
    _lastRerouteCalcMode = _offTrailMode;

    _refreshBacktrackCandidate();

    final worker = _terrainWorker;
    final tryValhalla = _isOnline() && _isLiveConfigured();
    final preferredPaths = tryValhalla
        ? const <List<ml.Geographic>>[]
        : (_resolvePreferredPaths?.call(userPos) ??
              const <List<ml.Geographic>>[]);

    // DD-3.9: While the Abatere sheet is open, compute BOTH terrain modes so
    // all 3 candidate routes (backtrack + shortest + minClimb) render & compare.
    final modesToCompute = _offTrailSheetOpen
        ? const <OffTrailMode>[OffTrailMode.shortestSafe, OffTrailMode.minClimb]
        : <OffTrailMode>[_offTrailMode];

    if (worker != null && !worker.isDisposed) {
      _publishOffTrailOptions();
      if (_latestBacktrack != null) {
        _syncChosenVisualsAndEta();
      }
      for (final mode in modesToCompute) {
        unawaited(
          worker
              .computeReroute(
                generation: myGen,
                userPos: userPos,
                userEleM: _userAltitudeM(),
                alongTrackM: alongTrackM,
                mode: mode,
                localeCode: _localeCode(),
                tryValhalla: tryValhalla,
                preferredPaths: preferredPaths,
              )
              .then((resp) {
                if (!_isActive() ||
                    resp == null ||
                    myGen != _rerouteGeneration ||
                    _farPreviewDistanceM.value != null) {
                  return;
                }
                applyWorkerRerouteResponse(resp);
              }),
        );
      }
      return;
    }

    // Wave F E3 (G5 I-7): a worker was requested but is not (yet) up — never
    // run A* on the UI isolate; retry a failed spawn at most every 30 s. The
    // backtrack candidate above is still published.
    if (_terrainWorkerRequested) {
      final failedAt = _terrainWorkerFailedAt;
      if (failedAt != null &&
          _clock().difference(failedAt) >= _kWorkerRetryInterval) {
        _terrainWorkerFailedAt = null;
        _retryTerrainWorkerSpawn?.call();
      }
      _publishOffTrailOptions();
      if (_latestBacktrack != null) {
        _syncChosenVisualsAndEta();
      }
      return;
    }

    // Synchronous fallback when no worker was requested (unit tests,
    // spawnWorker: false). Keeps C5's preferredPaths (G3 note 9).
    OffTrailRerouteResult? primaryLocal;
    for (final mode in modesToCompute) {
      final res = OffTrailRouter.compute(
        userPos: userPos,
        userEleM: _userAltitudeM(),
        trailPoints: _navTrackPoints,
        lastAlongTrackM: alongTrackM,
        sampler: demGrid.sampleElevation,
        mode: mode,
        localeCode: _localeCode(),
        isCycling: isCycling,
        precomputedEta: _etaCalculator,
        preferredPaths: preferredPaths,
      );
      if (mode == OffTrailMode.shortestSafe) {
        _latestShortest = res;
      } else {
        _latestMinClimb = res;
      }
      if (mode == _offTrailMode) {
        primaryLocal = res;
      }
    }
    applyRerouteResult(primaryLocal, userPos, alongTrackM);
  }

  /// Marks the 3-option Abatere sheet open/closed; opening triggers computation
  /// of backtrack + both terrain modes (`shortestSafe` and `minClimb`), while
  /// closing narrows the map overlay to the single chosen route (DD-3.9).
  void setOffTrailSheetOpen(bool open) {
    if (_offTrailSheetOpen == open) return;
    _offTrailSheetOpen = open;
    if (open) {
      _refreshBacktrackCandidate();
      final pos =
          _rerouteGate.lastPosition ??
          _currentGeoFix() ??
          _lastInterpolatedPosition();
      final along = _lastMatchedAlongTrackM;
      if (pos != null && along != null && _navTrackPoints.length >= 2) {
        recomputeOffTrailReroute(pos, along);
        return;
      }
      _publishOffTrailOptions();
    }
    _syncChosenVisualsAndEta();
  }

  /// Previews or commits the user's chosen return option from `OffTrailSheet`.
  void selectOffTrailReturnChoice(
    OffTrailReturnChoice choice, {
    bool recomputeIfMissing = true,
  }) {
    _hasUserSelectedChoice = true;
    _selectedReturnChoice = choice;
    if (choice == OffTrailReturnChoice.shortest) {
      _offTrailMode = OffTrailMode.shortestSafe;
    } else if (choice == OffTrailReturnChoice.minClimb) {
      _offTrailMode = OffTrailMode.minClimb;
    }

    final needsTerrain =
        (choice == OffTrailReturnChoice.shortest && _latestShortest == null) ||
        (choice == OffTrailReturnChoice.minClimb && _latestMinClimb == null);
    if (recomputeIfMissing && needsTerrain) {
      final pos =
          _rerouteGate.lastPosition ??
          _currentGeoFix() ??
          _lastInterpolatedPosition();
      final along = _lastMatchedAlongTrackM;
      if (pos != null && along != null) {
        recomputeOffTrailReroute(pos, along);
        return;
      }
    }
    _syncChosenVisualsAndEta();
  }

  Future<void> toggleFarPreviewAccessRoute() async {
    if (_showingAccessRoute.value) {
      _showingAccessRoute.value = false;
      _offTrailNotifier.value = null;
      _onPushOffTrailSource(null);
      return;
    }

    final pos = _currentGeoFix();
    final dio = _resolveDio?.call();
    if (pos == null ||
        dio == null ||
        _navTrackPoints.isEmpty ||
        !_isLiveConfigured()) {
      return;
    }

    _accessRouteLoading.value = true;
    try {
      final route = await OffTrailRouter.computeValhallaAccessRoute(
        dio: dio,
        userPos: pos,
        userEleM: _userAltitudeM(),
        trailPoints: _navTrackPoints,
        sampler: demGrid.sampleElevation,
        localeCode: _localeCode(),
        isCycling: isCycling,
      );
      if (!_isActive() || route == null) return;
      _showingAccessRoute.value = true;
      _offTrailNotifier.value = route;
      _onPushOffTrailSource(route);
    } finally {
      if (_isActive()) _accessRouteLoading.value = false;
    }
  }

  List<FlSpot>? buildOffTrailChartSpots(
    double alongTrackM,
    OffTrailRerouteResult reroute,
  ) {
    if (_navTrackPoints.length < 2 || reroute.points.length < 2) return null;
    final maxDist = _navTrackPoints.last.distanceM;
    if (maxDist <= 0) return null;

    final rejoinX = reroute.rejoinAlongTrackM.clamp(0.0, maxDist);
    var startX = alongTrackM.clamp(0.0, maxDist);
    var endX = rejoinX;
    if ((endX - startX).abs() < 8.0) {
      final span = min(maxDist * 0.15, max(20.0, reroute.distanceM));
      if (rejoinX >= span) {
        startX = rejoinX - span;
      } else {
        startX = 0.0;
        endX = min(maxDist, span);
      }
    }

    final totalOffDist = reroute.distanceM > 0 ? reroute.distanceM : 1.0;
    final spots = <FlSpot>[
      for (final pt in reroute.points)
        FlSpot(
          startX +
              (endX - startX) * (pt.distanceM / totalOffDist).clamp(0.0, 1.0),
          pt.ele,
        ),
    ];
    if (spots.length >= 2 && spots.first.x > spots.last.x) {
      return spots.reversed.toList(growable: false);
    }
    return spots;
  }

  void selectOffTrailMode(OffTrailMode mode) {
    _hasUserSelectedChoice = true;
    _selectedReturnChoice = mode == OffTrailMode.shortestSafe
        ? OffTrailReturnChoice.shortest
        : OffTrailReturnChoice.minClimb;
    if (_offTrailMode == mode &&
        ((mode == OffTrailMode.shortestSafe && _latestShortest != null) ||
            (mode == OffTrailMode.minClimb && _latestMinClimb != null))) {
      _syncChosenVisualsAndEta();
      return;
    }
    _offTrailMode = mode;
    final pos = _rerouteGate.lastPosition ?? _lastInterpolatedPosition();
    final along = _lastMatchedAlongTrackM;
    if (pos != null && along != null) {
      recomputeOffTrailReroute(pos, along);
    }
  }

  void updateSolarForecast() {
    if (isRecording || _navTrackPoints.isEmpty) return;
    final calc = _etaCalculator;
    if (calc == null) return;
    _solarForecastNotifier.value = computeTrailSolarForecast(
      points: _navTrackPoints,
      etaCalc: calc,
      dem: demGrid,
      alongTrackM: _lastMatchedAlongTrackM ?? 0.0,
      now: _clock(),
      offTrailDurationSec: _offTrailNotifier.value?.estimatedSeconds,
      rejoinAlongTrackM: _offTrailNotifier.value?.rejoinAlongTrackM,
    );
  }

  /// Runs the 720-ray Peak Finder horizon computation off the UI isolate
  /// (`NAV-07`), preferring the persistent terrain worker isolate when active
  /// and falling back to [computeHorizonPanoramaInBackground].
  Future<HorizonPanorama> computePeakPanorama({
    required OfflinePeakFinder finder,
    required double lat,
    required double lon,
    double? observerGroundEleM,
    required String localeCode,
    double maxRadiusM = 35000.0,
  }) async {
    final terrain = demGrid.terrainSnapshotAround(lat, lon);
    final peaks = finder.queryWithinRadius(lat, lon, maxRadiusM: maxRadiusM);
    final worker = _terrainWorker;
    if (worker != null && !worker.isDisposed) {
      final fromWorker = await worker.computePeakPanorama(
        terrain: terrain,
        peaks: peaks,
        lat: lat,
        lon: lon,
        observerGroundEleM: observerGroundEleM,
        localeCode: localeCode,
        maxRadiusM: maxRadiusM,
      );
      if (fromWorker != null) return fromWorker;
    }
    return computeHorizonPanoramaInBackground(
      terrain: terrain,
      peaks: peaks,
      lat: lat,
      lon: lon,
      observerGroundEleM: observerGroundEleM,
      localeCode: localeCode,
      maxRadiusM: maxRadiusM,
    );
  }

  void dispose() {
    _coasterTimer?.cancel();
    _coasterTimer = null;
    _valhallaRerouteCancelToken?.cancel('dispose');
    _valhallaRerouteCancelToken = null;
    _workerSpawnGeneration++;
    unawaited(_terrainWorker?.dispose());
    _terrainWorker = null;
    _altCancelToken?.cancel('dispose');
    _routeSwitchOffer.dispose();
    _routeSwitchOfflineOffer.dispose();
    _pathChangeState.dispose();
    _wrongDirectionPrompt.dispose();
    _displayPosition.dispose();
    _activeRouteOverride.dispose();
    _liveTrackMeters.dispose();
    _etaNotifier.dispose();
    _progressTick.dispose();
    _offTrailNotifier.dispose();
    _offTrailOptionsNotifier.dispose();
    _offTrailChartSpots.dispose();
    _solarForecastNotifier.dispose();
    _gpsSignalState.dispose();
    _effectiveGpsAccuracy.dispose();
    _farPreviewDistanceM.dispose();
    _accessRouteLoading.dispose();
    _showingAccessRoute.dispose();
  }
}
