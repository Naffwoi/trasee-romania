import 'dart:async';

import 'package:flutter/material.dart';
import 'package:gpx/gpx.dart' show Wpt;
import 'package:hiiko/components/navigation/nav_button_row.dart';
import 'package:hiiko/components/navigation/nav_sheet_metrics.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart'
    show NavTrackProgressController, RouteReplaceReason;
import 'package:hiiko/util/format.dart';
import 'package:hiiko/util/gpx/activity_segment_classifier.dart'
    show
        ActivitySegmentClassifier,
        ActivitySegmentKind,
        ActivitySegmentSummary;
import 'package:hiiko/util/gpx/conversion.dart'
    show hasUsablePosition, haversineMeters, parseGpxElevation;
import 'package:hiiko/util/gpx/gps_track_cropper.dart'
    show TimedNavTrackPoint;
import 'package:hiiko/util/navigation/climb_segment_detector.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/navigation/turn_screen_wake_controller.dart';

class NavClimbsAndMotionHelper {
  NavClimbsAndMotionHelper({
    required this._isMounted,
    required this._isRecording,
    required this._trackProgress,
    required this._sheetElevationToggle,
    required this._sheetController,
    required this._outdoorPrefs,
    required this._activeResponse,
    required this._isSwitchedResponse,
    required this._switchedManeuverStartM,
    required this._baseManeuverStarts,
    required this._hasSynthesizedAlternateManeuvers,
    required this._activeManeuverIndex,
    required this._latestProviderManeuverIndex,
    required this._activeWaypointsOverride,
    required this._cachedL10n,
    required this._cachedUnit,
  });

  final bool Function() _isMounted;
  final bool _isRecording;
  final NavTrackProgressController _trackProgress;
  final NavSheetElevationToggleController _sheetElevationToggle;
  final DraggableScrollableController _sheetController;
  final SmartOutdoorPrefs Function() _outdoorPrefs;
  final NavigateResponse Function() _activeResponse;
  final bool Function() _isSwitchedResponse;
  final List<double> Function() _switchedManeuverStartM;
  final List<double> Function() _baseManeuverStarts;
  final bool Function() _hasSynthesizedAlternateManeuvers;
  final int Function(int providerIndex) _activeManeuverIndex;
  final int Function() _latestProviderManeuverIndex;
  final List<Waypoint>? Function() _activeWaypointsOverride;
  final AppLocalizations? Function() _cachedL10n;
  final String Function() _cachedUnit;

  late final TurnScreenWakeController turnWakeController;

  List<DetectedClimbSegment> _detectedClimbs = const <DetectedClimbSegment>[];
  List<Waypoint> _climbWaypoints = const <Waypoint>[];
  final ValueNotifier<ActiveClimbProgress?> activeClimbProgressNotifier =
      ValueNotifier<ActiveClimbProgress?>(null);
  final ValueNotifier<List<UpcomingWaypoint>> upcomingWaypointsNotifier =
      ValueNotifier<List<UpcomingWaypoint>>(const <UpcomingWaypoint>[]);
  final Set<int> _autoSwitchedClimbIndices = <int>{};
  final Set<int> _dismissedClimbIndices = <int>{};
  NavSheetSnaps? latestNavSnaps;
  bool _elevationSheetWasExpanded = false;
  int _programmaticClimbExpandDepth = 0;

  final ValueNotifier<ActivitySegmentSummary> winterSummaryNotifier =
      ValueNotifier<ActivitySegmentSummary>(ActivitySegmentSummary.empty);
  final ValueNotifier<bool> onLiftNotifier = ValueNotifier<bool>(false);
  int _lastWinterSummaryPointCount = 0;
  DateTime? _lastWinterSummaryAt;

  void evaluateTurnWake() {
    if (!_isMounted()) return;
    final alongM =
        _trackProgress.lastMatchedAlongTrackM ??
        _trackProgress.liveTrackMeters.value;
    final isOff = _trackProgress.isOffTrailAlerting;
    final isWrongDir =
        _trackProgress.wrongDirectionPrompt.value?.isWrongDirection == true;
    final maneuvers = _activeResponse().maneuvers;
    final starts = _isSwitchedResponse()
        ? _switchedManeuverStartM()
        : _baseManeuverStarts();

    if (_isRecording ||
        alongM == null ||
        (_trackProgress.lastReplaceReason == RouteReplaceReason.alternatePath &&
            !_hasSynthesizedAlternateManeuvers()) ||
        maneuvers.isEmpty ||
        starts.length != maneuvers.length) {
      unawaited(
        turnWakeController.evaluate(
          distToNextManeuverM: null,
          maneuverIndex: null,
          alongTrackM: alongM,
          isOffTrail: isOff,
          isWrongDirection: isWrongDir,
        ),
      );
      return;
    }

    var idx = _activeManeuverIndex(
      _latestProviderManeuverIndex(),
    ).clamp(0, maneuvers.length - 1);
    if (idx == 0 && starts.length > 1 && starts[0] <= 5.0) {
      idx = 1;
    }
    while (idx < maneuvers.length - 1 &&
        alongM >
            starts[idx] +
                TurnScreenWakeController.defaultPassedReleaseMeters +
                5.0) {
      idx++;
    }
    final distM = starts[idx] - alongM;
    final maneuver = maneuvers[idx];
    final l10n = _cachedL10n();
    final body = (l10n != null && distM.isFinite)
        ? formatDistance(distM > 0.0 ? distM : 0.0, unit: _cachedUnit())
        : null;
    unawaited(
      turnWakeController.evaluate(
        distToNextManeuverM: distM,
        maneuverIndex: idx,
        alongTrackM: alongM,
        isOffTrail: isOff,
        isWrongDirection: isWrongDir,
        cueTitle: maneuver.instruction,
        cueBody: body,
      ),
    );
  }

  void refreshClimbsContext(Trail? trail) {
    final wps =
        _activeWaypointsOverride() ??
        trail?.expand?.waypointsViaTrail ??
        const <Waypoint>[];
    refreshClimbsFromActiveTrack(waypoints: wps);
  }

  void refreshClimbsFromActiveTrack({List<Waypoint>? waypoints}) {
    if (!_isMounted() || _isRecording) return;
    if (waypoints != null) {
      _climbWaypoints = waypoints;
    }
    final points = _trackProgress.navTrackPoints;
    _detectedClimbs = points.length >= 2
        ? ClimbSegmentDetector.detect(points, includeDescents: true)
        : const <DetectedClimbSegment>[];
    _autoSwitchedClimbIndices.clear();
    _dismissedClimbIndices.clear();
    evaluateClimbsAndWaypoints();
  }

  void evaluateClimbsAndWaypoints() {
    if (!_isMounted() || _isRecording) return;
    final alongM =
        _trackProgress.lastMatchedAlongTrackM ??
        _trackProgress.liveTrackMeters.value;
    if (alongM == null || !alongM.isFinite) {
      if (activeClimbProgressNotifier.value != null) {
        activeClimbProgressNotifier.value = null;
      }
      upcomingWaypointsNotifier.value =
          ClimbSegmentDetector.upcomingWaypointsAhead(_climbWaypoints, 0.0);
      return;
    }

    final result = ClimbSegmentDetector.evaluateAutoSwitch(
      _outdoorPrefs().climbsAutoSwitchMode,
      _detectedClimbs,
      alongM,
      _autoSwitchedClimbIndices,
    );
    if (activeClimbProgressNotifier.value != result.activeClimb) {
      activeClimbProgressNotifier.value = result.activeClimb;
    }
    upcomingWaypointsNotifier.value =
        ClimbSegmentDetector.upcomingWaypointsAhead(_climbWaypoints, alongM);

    final triggered = result.triggeredSegment;
    if (result.shouldOpenClimbView &&
        triggered != null &&
        !_dismissedClimbIndices.contains(triggered.index)) {
      _autoSwitchedClimbIndices.add(triggered.index);
      expandSheetForClimb();
    }
  }

  void expandSheetForClimb() {
    final snaps = latestNavSnaps;
    final elevationSnap = snaps?.elevation ?? 0.55;
    final statsSnap = snaps?.stats ?? 0.38;
    _programmaticClimbExpandDepth++;
    if (!_sheetElevationToggle.showingElevation) {
      _sheetElevationToggle.toggle(
        sheetController: _sheetController,
        elevationSheetSize: elevationSnap,
        statsSnapSize: statsSnap,
      );
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_programmaticClimbExpandDepth > 0) {
          _programmaticClimbExpandDepth--;
        }
      });
      return;
    }
    if (_sheetController.isAttached &&
        _sheetController.size < elevationSnap - 0.04) {
      unawaited(
        _sheetController
            .animateTo(
              elevationSnap,
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOut,
            )
            .whenComplete(() {
              if (_programmaticClimbExpandDepth > 0) {
                _programmaticClimbExpandDepth--;
              }
            }),
      );
      return;
    }
    if (_programmaticClimbExpandDepth > 0) {
      _programmaticClimbExpandDepth--;
    }
  }

  void dismissActiveClimb() {
    final active = activeClimbProgressNotifier.value;
    if (active != null) {
      _dismissedClimbIndices.add(active.segment.index);
    }
  }

  void onSheetExtentChanged() {
    if (!_sheetController.isAttached) return;
    final snaps = latestNavSnaps;
    if (snaps == null) return;
    final size = _sheetController.size;
    if (_sheetElevationToggle.showingElevation &&
        size >= snaps.elevation - 0.04) {
      _elevationSheetWasExpanded = true;
    } else if (_elevationSheetWasExpanded &&
        _programmaticClimbExpandDepth == 0 &&
        size <= snaps.stats + 0.02) {
      _elevationSheetWasExpanded = false;
      dismissActiveClimb();
    }
  }

  void resetWinterSummary() {
    _lastWinterSummaryPointCount = 0;
    _lastWinterSummaryAt = null;
    winterSummaryNotifier.value = ActivitySegmentSummary.empty;
    onLiftNotifier.value = false;
  }

  void refreshWinterSummary(List<Wpt> breadcrumb, {bool force = false}) {
    if (!_isMounted()) return;
    final sportMode = _outdoorPrefs().preferredSportMode;
    if (!sportMode.isWinterSnow || breadcrumb.length < 2) {
      _lastWinterSummaryPointCount = breadcrumb.length;
      if (winterSummaryNotifier.value != ActivitySegmentSummary.empty) {
        winterSummaryNotifier.value = ActivitySegmentSummary.empty;
      }
      if (onLiftNotifier.value) {
        onLiftNotifier.value = false;
      }
      return;
    }

    final now = DateTime.now();
    final pointDelta = (breadcrumb.length - _lastWinterSummaryPointCount).abs();
    final timeElapsed =
        _lastWinterSummaryAt == null ||
        now.difference(_lastWinterSummaryAt!) >= const Duration(seconds: 5);
    if (!force && pointDelta < 5 && !timeElapsed) {
      return;
    }

    final points = timedTrackPointsFromBreadcrumb(breadcrumb);
    _lastWinterSummaryPointCount = breadcrumb.length;
    _lastWinterSummaryAt = now;
    if (points.length < 2) {
      if (winterSummaryNotifier.value != ActivitySegmentSummary.empty) {
        winterSummaryNotifier.value = ActivitySegmentSummary.empty;
      }
      if (onLiftNotifier.value) {
        onLiftNotifier.value = false;
      }
      return;
    }

    final summary = ActivitySegmentClassifier.classify(
      points,
      sportMode: sportMode,
    );
    final onLift =
        summary.segments.isNotEmpty &&
        summary.segments.last.kind == ActivitySegmentKind.lift;
    if (winterSummaryNotifier.value != summary) {
      winterSummaryNotifier.value = summary;
    }
    if (onLiftNotifier.value != onLift) {
      onLiftNotifier.value = onLift;
    }
  }

  static List<TimedNavTrackPoint> timedTrackPointsFromBreadcrumb(
    List<Wpt> breadcrumb,
  ) {
    final usable = breadcrumb.where(hasUsablePosition).toList(growable: false);
    if (usable.length < 2) return const <TimedNavTrackPoint>[];

    final n = usable.length;
    final dists = List<double>.filled(n, 0.0);
    final eles = List<double>.filled(n, 0.0);
    final hasEle = List<bool>.filled(n, false);

    var lastValidEle = 0.0;
    for (var i = 0; i < n; i++) {
      final w = usable[i];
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
        final hop = haversineMeters(usable[i - 1], w);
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
        lat: usable[i].lat!,
        lon: usable[i].lon!,
        ele: eles[i],
        distanceM: dists[i],
        gradePct: gradePct,
        time: usable[i].time,
        hasElevation: hasEle[i],
      );
    }, growable: false);
  }

  void dispose() {
    turnWakeController.resetManeuvers();
    unawaited(turnWakeController.dispose());
    activeClimbProgressNotifier.dispose();
    upcomingWaypointsNotifier.dispose();
    winterSummaryNotifier.dispose();
    onLiftNotifier.dispose();
  }
}
