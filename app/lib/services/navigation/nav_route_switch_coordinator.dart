import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart' show Gpx;
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/navigation/active_navigation_host.dart';
import 'package:hiiko/services/navigation/nav_junction_and_reverse_helper.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/tracelet_position_source.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/nav_fix_pipeline.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';
import 'package:hiiko/util/navigation/nav_turn_steps.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/trail_maneuver_synthesizer.dart';
import 'package:hiiko/util/navigation/trail_switch_route.dart';
import 'package:hiiko/util/route/valhalla.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:objectbox/objectbox.dart';

class NavRouteSwitchCoordinator {
  NavRouteSwitchCoordinator({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._baseTrailId,
    required this._baseResponse,
    required this._isRecording,
    required this._store,
    required this._demGrid,
    required this._positionSource,
    required this._fixPipeline,
    required this._trackProgress,
    required this._mapSources,
    required this._liveSync,
    required this._junctionHelper,
    required this._hostController,
    required this._localeCode,
    required this._cachedL10n,
    required this._uiVisible,
    required this._currentGeoFix,
    required void Function(void Function()) setStateFn,
    required this._onSyncLockScreenSnapshot,
    required this._onResetVoiceAndTurnWake,
    required this._onRefreshClimbsContext,
    required this._onRefreshClimbsFromActiveTrack,
    required this._onRefreshSummitTarget,
    required this._onEvaluateTurnWake,
    required this._onEvaluateSunsetAlert,
    required this._onResetEnvironmentAndRescueForSwitch,
    required this._onFetchTrailEnvironmentIfNeeded,
  }) : _context = contextGetter,
       _setState = setStateFn;

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final String _baseTrailId;
  final NavigateResponse _baseResponse;
  final bool _isRecording;
  final Store _store;
  final DemTileGrid _demGrid;
  final TraceletPositionSource Function() _positionSource;
  final NavFixPipeline Function() _fixPipeline;
  final NavTrackProgressController _trackProgress;
  final NavMapSourcesController _mapSources;
  final NavLiveSyncController _liveSync;
  final NavJunctionAndReverseHelper _junctionHelper;
  final ActiveNavigationHostController? Function() _hostController;
  final String Function() _localeCode;
  final AppLocalizations? Function() _cachedL10n;
  final bool Function() _uiVisible;
  final ml.Geographic? Function() _currentGeoFix;
  final void Function(void Function()) _setState;
  final VoidCallback _onSyncLockScreenSnapshot;
  final VoidCallback _onResetVoiceAndTurnWake;
  final void Function(Trail? trail) _onRefreshClimbsContext;
  final VoidCallback _onRefreshClimbsFromActiveTrack;
  final void Function(Trail? trail) _onRefreshSummitTarget;
  final VoidCallback _onEvaluateTurnWake;
  final VoidCallback _onEvaluateSunsetAlert;
  final VoidCallback _onResetEnvironmentAndRescueForSwitch;
  final VoidCallback _onFetchTrailEnvironmentIfNeeded;

  /// G6.4: set once the hike continues on another trail.
  String? switchedTrailId;
  NavigateResponse? switchedResponse; // maneuvers only; shape is never read
  List<double> switchedManeuverStartM = const [];
  int switchedIndex = 0;
  bool _switching = false;

  /// RD4-1: true once alternatePath steps were synthesized from route geometry.
  bool hasSynthesizedAlternateManeuvers = false;

  /// J1-4: reversed active GPX/waypoints when user accepts 1-tap reversal.
  Gpx? activeGpxOverride;
  List<Waypoint>? activeWaypointsOverride;
  String? cachedTrailMarkingLabel;

  String get activeTrailId => switchedTrailId ?? _baseTrailId;
  NavigateResponse get activeResponse => switchedResponse ?? _baseResponse;
  int activeManeuverIndex(int providerIndex) =>
      switchedResponse == null ? providerIndex : switchedIndex;

  void applyReversedTrackState({
    required Gpx gpx,
    required List<Waypoint> waypoints,
    required List<NavigateManeuver> reversedManeuvers,
    required List<double> startM,
    required int switchedIdx,
  }) {
    activeGpxOverride = gpx;
    activeWaypointsOverride = waypoints;
    hasSynthesizedAlternateManeuvers = false;
    switchedResponse = NavigateResponse(
      maneuvers: reversedManeuvers,
      shape: const [],
    );
    switchedManeuverStartM = startM;
    switchedIndex = switchedIdx;
  }

  void initTrailNavigation(Trail trail) {
    final isCycling =
        costingForTrail(trail, subcategories: _ref.read(subcategoryProvider)) ==
        'bicycle';
    _fixPipeline().setCycling(isCycling);
    unawaited(_positionSource().setCycling(isCycling));
    final localDemArchives = <String>[
      for (final r in _store.box<RegionEntity>().getAll())
        if (r.demPackage.target?.localFilePath != null)
          r.demPackage.target!.localFilePath!,
    ];
    _trackProgress.initTrailNavigation(
      trail,
      isCycling: isCycling,
      localDemArchives: localDemArchives,
    );
    final markingCandidates = <String>[
      ...?trail.summaryTags,
      ...trail.tags,
    ].where((t) => t.trim().isNotEmpty).toList(growable: false);
    cachedTrailMarkingLabel = TrailManeuverSynthesizer.formatMarkingFromTags(
      markingCandidates,
      localeCode: _localeCode(),
    );
    syncPipelineTrailContext();
    _onRefreshClimbsContext(trail);
    _onRefreshSummitTarget(trail);
    _junctionHelper.refreshLocalCatalogTrails();
    _onEvaluateSunsetAlert();
  }

  void syncPipelineTrailContext() {
    final pts = _trackProgress.navTrackPoints;
    _fixPipeline().setTrailContext(
      pts.isEmpty
          ? null
          : <({double lat, double lon})>[
              for (final p in pts) (lat: p.lat, lon: p.lon),
            ],
    );
  }

  int? activeTrailSegmentHint() {
    final alongM = _trackProgress.lastMatchedAlongTrackM;
    final pts = _trackProgress.navTrackPoints;
    if (alongM == null || pts.length < 2) return null;
    var lo = 0;
    var hi = pts.length - 2;
    while (lo < hi) {
      final mid = (lo + hi + 1) >> 1;
      if (pts[mid].distanceM <= alongM) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return lo;
  }

  /// G3 C3 + RD4-1: a replaced route (switch / alternate / restore) goes on
  /// the map; alternatePath replacements synthesize turn-by-turn steps via
  /// `synthesizeRouteInstructionSteps` so consecutive turns are never dropped.
  void onActiveRouteOverrideChanged() {
    final routePoints = _trackProgress.activeRouteOverride.value;
    unawaited(_mapSources.setActiveRouteOverride(routePoints));
    if (_trackProgress.lastReplaceReason == RouteReplaceReason.alternatePath) {
      if (routePoints != null && routePoints.length >= 2) {
        final steps = synthesizeRouteInstructionSteps(
          routePoints,
          localeCode: _localeCode(),
        );
        if (steps.isNotEmpty) {
          final starts = startMetersForManeuvers(steps);
          final along = _trackProgress.lastMatchedAlongTrackM ?? 0.0;
          if (_isMounted()) {
            _setState(() {
              switchedResponse = NavigateResponse(
                maneuvers: steps,
                shape: const [],
              );
              switchedManeuverStartM = starts;
              switchedIndex = switchedManeuverIndex(starts, along, 0);
              hasSynthesizedAlternateManeuvers = true;
            });
          } else {
            hasSynthesizedAlternateManeuvers = true;
          }
          _onResetVoiceAndTurnWake();
        } else {
          hasSynthesizedAlternateManeuvers = false;
        }
      } else {
        hasSynthesizedAlternateManeuvers = false;
      }
    }
    _junctionHelper.selectJunctionAlternative(null);
    _junctionHelper.resetJunctionEval();
    syncPipelineTrailContext();
    _onSyncLockScreenSnapshot();
    _onRefreshClimbsFromActiveTrack();
    _onRefreshSummitTarget(_ref.read(trailProvider(activeTrailId)).value);
    _onEvaluateTurnWake();
    final curPos = _currentGeoFix();
    if (curPos != null) {
      _junctionHelper.evaluateJunctionAlternatives(
        position: curPos,
        force: true,
      );
    }
  }

  static List<double> startMetersForManeuvers(List<NavigateManeuver> maneuvers) {
    var along = 0.0;
    final starts = <double>[];
    for (final m in maneuvers) {
      starts.add(along);
      if (m.length.isFinite && m.length > 0) {
        along += m.length * 1000.0;
      }
    }
    return starts;
  }

  static List<double> maneuverStartMetersForResponse(NavigateResponse response) {
    final maneuvers = response.maneuvers;
    if (maneuvers.isEmpty) return const <double>[];
    if (response.shape.length >= 2) {
      final cumM = List<double>.filled(response.shape.length, 0.0);
      for (var i = 1; i < response.shape.length; i++) {
        final prev = response.shape[i - 1];
        final cur = response.shape[i];
        if (prev.length >= 2 && cur.length >= 2) {
          final d = ml.SphericalGreatCircle(
            ml.Geographic(lat: prev[0], lon: prev[1]),
          ).distanceTo(ml.Geographic(lat: cur[0], lon: cur[1]));
          cumM[i] = cumM[i - 1] + (d.isFinite ? d : 0.0);
        } else {
          cumM[i] = cumM[i - 1];
        }
      }
      return <double>[
        for (final m in maneuvers)
          cumM[m.beginShapeIndex.clamp(0, response.shape.length - 1).toInt()],
      ];
    }
    return startMetersForManeuvers(maneuvers);
  }

  Future<bool> switchToTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> trailPoints,
  }) async {
    if (_isRecording || _switching || !_isMounted()) return false;
    _switching = true;
    final ctx = _context();
    final l10n =
        _cachedL10n() ?? (_isMounted() ? AppLocalizations.of(ctx) : null);
    try {
      final user = _currentGeoFix();
      final localeCode = l10n?.localeName ?? _localeCode();
      final plan = await planTrailSwitch(
        userLat: user?.lat,
        userLon: user?.lon,
        userEle: user == null
            ? null
            : _demGrid.sampleElevation(user.lat, user.lon),
        trailPoints: trailPoints,
        online: _ref.read(onlineStatusProvider),
        valhallaApproach: (tail) async {
          final res = await OffTrailRouter.computeValhallaAccessRoute(
            dio: _ref.read(apiProvider),
            userPos: user!,
            trailPoints: tail,
            sampler: _demGrid.sampleElevation,
            localeCode: localeCode,
            isCycling: _trackProgress.isCycling,
          );
          return res?.points
              .map((p) => (lat: p.lat, lon: p.lon, ele: p.ele))
              .toList();
        },
        terrainApproach: (join) => _terrainSwitchApproach(
          user!,
          join,
          trailPoints,
          localeCode,
        ),
      );
      if (!_isMounted()) return false;
      final failure = plan.failure;
      if (failure != null) {
        _showSwitchFailure(failure, plan.distanceToTrailM, l10n);
        return false;
      }
      await _trackProgress.replaceActiveRoute(
        plan.route,
        reason: RouteReplaceReason.switchTrail,
        newTrailId: trailId,
        newTrailName: trailName,
      );
      if (!_isMounted()) return false;
      _adoptSwitchedTrail(
        trailId: trailId,
        trailName: trailName,
        route: plan.route,
        approachM: plan.approachM,
        l10n: l10n,
      );
      if (plan.approach == TrailSwitchApproach.straight && l10n != null) {
        switchToast(ToastType.warning, l10n.trail_switch_straight_line);
      }
      return true;
    } catch (e) {
      debugPrint('NavigationScreen: switchToTrail failed — $e');
      if (l10n != null) switchToast(ToastType.error, l10n.trail_switch_failed);
      return false;
    } finally {
      _switching = false;
    }
  }

  /// Offline (or Valhalla failed): the DEM-based router, only where the DEM
  /// covers both ends, so the line follows the slope instead of guessing.
  Future<List<SwitchPoint>?> _terrainSwitchApproach(
    ml.Geographic user,
    TrackProjection join,
    List<NavTrackPoint> referencePoints,
    String localeCode,
  ) async {
    try {
      await _demGrid
          .prefetchCorridor([
            user,
            ml.Geographic(lat: join.lat, lon: join.lon),
          ])
          .timeout(kTrailSwitchDemPrefetchTimeout);
    } catch (_) {
      // Use whatever tiles are already cached.
    }
    final userEle = _demGrid.sampleElevation(user.lat, user.lon);
    final joinEle = _demGrid.sampleElevation(join.lat, join.lon);
    if (userEle == null || joinEle == null) return null;
    final res = OffTrailRouter.computeDirectRescueRoute(
      userPos: user,
      userEleM: userEle,
      targetPos: ml.Geographic(lat: join.lat, lon: join.lon),
      targetEleM: joinEle,
      referencePoints: referencePoints,
      sampler: _demGrid.sampleElevation,
      mode: OffTrailMode.shortestSafe,
      localeCode: localeCode,
      isCycling: _trackProgress.isCycling,
    );
    return res?.points.map((p) => (lat: p.lat, lon: p.lon, ele: p.ele)).toList();
  }

  /// Everything that follows the trail id after a switch (or its restore).
  void _adoptSwitchedTrail({
    required String trailId,
    required String trailName,
    required List<NavTrackPoint> route,
    required double approachM,
    required AppLocalizations? l10n,
    bool withGuidance = true,
  }) {
    final guidance = withGuidance
        ? buildSwitchedGuidance(
            route: route,
            approachM: approachM,
            approachInstruction: l10n?.trail_switch_approach ?? '',
            localeCode: l10n?.localeName ?? _localeCode(),
          )
        : const SwitchedGuidance(maneuvers: [], startM: []);
    final normalizedManeuvers = buildNavInstructionSteps(guidance.maneuvers);
    final normalizedStarts = normalizedManeuvers.length == guidance.startM.length
        ? guidance.startM
        : startMetersForManeuvers(normalizedManeuvers);
    _setState(() {
      switchedTrailId = trailId;
      activeGpxOverride = null;
      activeWaypointsOverride = null;
      hasSynthesizedAlternateManeuvers = false;
      switchedResponse = NavigateResponse(
        maneuvers: normalizedManeuvers,
        shape: const [],
      );
      switchedManeuverStartM = normalizedStarts;
      switchedIndex = 0;
    });
    _onResetEnvironmentAndRescueForSwitch();
    _liveSync.retargetTrail(trailId);
    _onFetchTrailEnvironmentIfNeeded();
    final pos = _currentGeoFix();
    if (_uiVisible() && pos != null) {
      _liveSync.disconnectLiveSse();
      _liveSync.connectLiveSse(pos);
    }
    if (l10n != null && trailName.isNotEmpty) {
      unawaited(
        _positionSource().setNotificationText(
          l10n.location_tracking_notification_text_navigating(trailName),
        ),
      );
    }
    _onSyncLockScreenSnapshot();
    syncSwitchedManeuverIndex();
    _onResetVoiceAndTurnWake();
    final switchedTrail = _ref.read(trailProvider(trailId)).value;
    _onRefreshClimbsContext(switchedTrail);
    _onRefreshSummitTarget(switchedTrail);
    _junctionHelper.refreshLocalCatalogTrails();
    if (switchedTrail != null) {
      final markingCandidates = <String>[
        ...?switchedTrail.summaryTags,
        ...switchedTrail.tags,
      ].where((t) => t.trim().isNotEmpty).toList(growable: false);
      cachedTrailMarkingLabel = TrailManeuverSynthesizer.formatMarkingFromTags(
        markingCandidates,
        localeCode: _localeCode(),
      );
    } else {
      cachedTrailMarkingLabel = null;
    }
    NavTrace.instance.event('route', {
      'action': 'switch_trail',
      'trailId': trailId,
    });
  }

  void syncSwitchedManeuverIndex() {
    if (switchedResponse == null ||
        !_isMounted() ||
        (_trackProgress.lastReplaceReason == RouteReplaceReason.alternatePath &&
            !hasSynthesizedAlternateManeuvers)) {
      return;
    }
    final along =
        _trackProgress.lastMatchedAlongTrackM ??
        _trackProgress.liveTrackMeters.value;
    if (along == null || !along.isFinite) return;
    final next = switchedManeuverIndex(
      switchedManeuverStartM,
      along,
      switchedIndex,
    );
    if (next == switchedIndex) return;
    _setState(() => switchedIndex = next);
    _onSyncLockScreenSnapshot();
  }

  /// After a restart: G3 already re-applied the saved route (reason
  /// restore); this re-applies the trail id and the guidance.
  Future<void> restoreSwitchedTrail() async {
    final saved = await readSwitchedTrailOverride();
    if (!_isMounted() || saved == null) return;
    final ctx = _context();
    if (!ctx.mounted) return;
    final l10n = _cachedL10n() ?? AppLocalizations.of(ctx);
    _adoptSwitchedTrail(
      trailId: saved.trailId,
      trailName: saved.trailName,
      route: saved.points,
      approachM: 0,
      l10n: l10n,
      withGuidance: saved.hasTurnByTurnSteps,
    );
    _hostController()?.retargetSession(
      trailId: saved.trailId,
      trailName: saved.trailName,
    );
  }

  void _showSwitchFailure(
    TrailSwitchFailure failure,
    double? distanceM,
    AppLocalizations? l10n,
  ) {
    if (l10n == null) return;
    switch (failure) {
      case TrailSwitchFailure.noPosition:
        switchToast(ToastType.warning, l10n.trail_switch_no_position);
      case TrailSwitchFailure.tooFar:
        final km = NumberFormat(
          '0.0',
          l10n.localeName,
        ).format((distanceM ?? 0) / 1000);
        switchToast(ToastType.warning, l10n.trail_switch_too_far(km));
      case TrailSwitchFailure.badTrail:
        switchToast(ToastType.error, l10n.trail_switch_failed);
    }
  }

  void switchToast(ToastType type, String text) {
    _ref
        .read(toastProvider.notifier)
        .add(
          ToastMessage(
            type: type,
            icon: type == ToastType.error
                ? FontAwesomeIcons.circleExclamation
                : FontAwesomeIcons.triangleExclamation,
            text: text,
          ),
        );
  }
}
