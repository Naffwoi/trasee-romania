import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show HapticFeedback;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg, Wpt;
import 'package:hiiko/actions/launch_navigation.dart'
    show switchActiveNavigationToTrail;
import 'package:hiiko/components/navigation/nav_junction_pills.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart'
    show fitnessPaceProvider;
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/junction_alternatives.dart';
import 'package:hiiko/util/navigation/nav_turn_steps.dart';
import 'package:hiiko/util/navigation/trail_switch_route.dart';
import 'package:hiiko/util/navigation/wrong_direction_detector.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:objectbox/objectbox.dart';

class NavJunctionAndReverseHelper {
  NavJunctionAndReverseHelper({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._isRecording,
    required this._store,
    required this._trackProgress,
    required this._mapSources,
    required this._alertNotificationService,
    required this._activeTrailId,
    required this._localeCode,
    required this._cachedL10n,
    required this._mapShown,
    required this._mapController,
    required this._currentGeoFix,
    required this._maneuverStartMetersForResponse,
    required void Function(void Function()) setStateFn,
    required this._onApplyReversedTrackState,
    required this._onAfterReverseCleanup,
  }) : _context = contextGetter,
       _setState = setStateFn;

  static const String _junctionPreviewSourceId = 'nav-junction-preview';
  static const String _junctionPreviewLayerId = 'nav-junction-preview-line';

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final bool _isRecording;
  final Store _store;
  final NavTrackProgressController _trackProgress;
  final NavMapSourcesController _mapSources;
  final NavAlertNotificationService _alertNotificationService;
  final String Function() _activeTrailId;
  final String Function() _localeCode;
  final AppLocalizations? Function() _cachedL10n;
  final bool Function() _mapShown;
  final ml.MapController? Function() _mapController;
  final ml.Geographic? Function() _currentGeoFix;
  final List<double> Function(NavigateResponse response)
  _maneuverStartMetersForResponse;
  final void Function(void Function()) _setState;
  final void Function({
    required Gpx gpx,
    required List<Waypoint> waypoints,
    required List<NavigateManeuver> reversedManeuvers,
    required List<double> startM,
    required int switchedIndex,
  })
  _onApplyReversedTrackState;
  final VoidCallback _onAfterReverseCleanup;

  List<Trail> localCatalogTrailsWithGpx = const <Trail>[];
  final ValueNotifier<List<JunctionAlternative>> junctionAlternatives =
      ValueNotifier<List<JunctionAlternative>>(const <JunctionAlternative>[]);
  final ValueNotifier<JunctionAlternative?> selectedJunctionAlt =
      ValueNotifier<JunctionAlternative?>(null);
  bool junctionPreviewLayerAdded = false;
  double? lastJunctionEvalAlongM;
  DateTime? lastJunctionEvalAt;
  VoidCallback? onClearPendingOffTrailOnResume;

  void resetJunctionEval() {
    lastJunctionEvalAlongM = null;
    lastJunctionEvalAt = null;
  }

  /// Loads nearby downloaded massif-pack trails WITH parsed GPX geometry once
  /// per library/trail update so RD4-2 (`alternativesAt`) and RD4-4
  /// (`observeCatalogPathChange`) run 100% offline with zero per-fix XML parse.
  void refreshLocalCatalogTrails() {
    if (!_isMounted() || _isRecording) return;
    final library = _ref.read(trailLibraryProvider);
    if (library.isEmpty) {
      localCatalogTrailsWithGpx = const <Trail>[];
      junctionAlternatives.value = const <JunctionAlternative>[];
      return;
    }

    final pts = _trackProgress.navTrackPoints;
    double? minLat, maxLat, minLon, maxLon;
    for (final p in pts) {
      if (!p.lat.isFinite || !p.lon.isFinite) continue;
      minLat = minLat == null ? p.lat : (p.lat < minLat ? p.lat : minLat);
      maxLat = maxLat == null ? p.lat : (p.lat > maxLat ? p.lat : maxLat);
      minLon = minLon == null ? p.lon : (p.lon < minLon ? p.lon : minLon);
      maxLon = maxLon == null ? p.lon : (p.lon > maxLon ? p.lon : maxLon);
    }
    const padDeg = 0.08;
    final libraryIds = library
        .map((t) => t.id)
        .where((id) => id.isNotEmpty)
        .toSet();
    final hydrated = <Trail>[];
    final seenIds = <String>{};
    final activeId = _activeTrailId();

    for (final t in library) {
      if (t.id.isEmpty || t.id == activeId) continue;
      if (t.expand?.gpx != null || (t.expand?.gpxData ?? '').isNotEmpty) {
        hydrated.add(t);
        seenIds.add(t.id);
      }
    }

    if (libraryIds.length > seenIds.length) {
      try {
        for (final entity in _store.box<TrailEntity>().getAll()) {
          final id = entity.id;
          if (id.isEmpty ||
              id == activeId ||
              seenIds.contains(id) ||
              !libraryIds.contains(id)) {
            continue;
          }
          if ((entity.gpxData ?? '').trim().isEmpty) continue;
          if (minLat != null &&
              maxLat != null &&
              minLon != null &&
              maxLon != null) {
            final overlapsBbox =
                entity.maxLat >= minLat - padDeg &&
                entity.minLat <= maxLat + padDeg &&
                entity.maxLon >= minLon - padDeg &&
                entity.minLon <= maxLon + padDeg;
            if (!overlapsBbox) continue;
          }
          try {
            final model = entity.toModel(includeGpx: true);
            if (model.expand?.gpx != null) {
              hydrated.add(model);
              seenIds.add(id);
            }
          } catch (_) {}
        }
      } catch (_) {}
    }

    localCatalogTrailsWithGpx = List<Trail>.unmodifiable(hydrated);
    final pos = _currentGeoFix();
    if (pos != null) {
      evaluateJunctionAlternatives(position: pos, force: true);
    }
  }

  void evaluateJunctionAlternativesFromProgress() {
    if (!_isMounted() || _isRecording || localCatalogTrailsWithGpx.isEmpty) {
      return;
    }
    final pos = _currentGeoFix();
    if (pos == null) return;
    evaluateJunctionAlternatives(position: pos);
  }

  void evaluateJunctionAlternatives({
    required ml.Geographic position,
    bool force = false,
  }) {
    if (!_isMounted() || _isRecording) return;
    final activePts = _trackProgress.navTrackPoints;
    if (activePts.length < 2 || localCatalogTrailsWithGpx.isEmpty) {
      if (junctionAlternatives.value.isNotEmpty) {
        junctionAlternatives.value = const <JunctionAlternative>[];
      }
      return;
    }
    final alongM =
        _trackProgress.lastMatchedAlongTrackM ??
        _trackProgress.liveTrackMeters.value ??
        0.0;
    final now = DateTime.now();
    if (!force &&
        lastJunctionEvalAlongM != null &&
        (alongM - lastJunctionEvalAlongM!).abs() < 15.0 &&
        lastJunctionEvalAt != null &&
        now.difference(lastJunctionEvalAt!) < const Duration(seconds: 5)) {
      return;
    }
    lastJunctionEvalAlongM = alongM;
    lastJunctionEvalAt = now;

    final paceFactor =
        _trackProgress.etaListenable.value?.paceFactor ??
        _ref.read(fitnessPaceProvider).durationMultiplier;
    final alts = alternativesAt(
      position: position,
      alongTrackM: alongM,
      activePoints: activePts,
      activeTrailId: _activeTrailId(),
      massifPackTrails: localCatalogTrailsWithGpx,
      paceFactor: paceFactor,
      isCycling: _trackProgress.isCycling,
    );
    junctionAlternatives.value = alts;
    final selected = selectedJunctionAlt.value;
    if (selected != null && !alts.any((a) => a.trail.id == selected.trail.id)) {
      selectJunctionAlternative(null);
    }
  }

  void selectJunctionAlternative(JunctionAlternative? alt) {
    if (selectedJunctionAlt.value?.trail.id == alt?.trail.id &&
        (alt == null) == (selectedJunctionAlt.value == null)) {
      return;
    }
    selectedJunctionAlt.value = alt;
    unawaited(pushJunctionPreviewToMap(alt));
  }

  Future<void> pushJunctionPreviewToMap(
    JunctionAlternative? alt, {
    ml.StyleController? style,
  }) async {
    if (!_mapShown() && style == null) return;
    final targetStyle =
        style ?? _mapController()?.style ?? _mapSources.loadedStyle;
    if (targetStyle == null) return;
    final geoJson = NavJunctionPills.previewGeoJson(alt);
    try {
      if (!junctionPreviewLayerAdded) {
        junctionPreviewLayerAdded = true;
        try {
          await targetStyle.addSource(
            ml.GeoJsonSource(id: _junctionPreviewSourceId, data: geoJson),
          );
        } catch (_) {
          await targetStyle.updateGeoJsonSource(
            id: _junctionPreviewSourceId,
            data: geoJson,
          );
        }
        try {
          await targetStyle.addLayer(
            ml.LineStyleLayer(
              id: _junctionPreviewLayerId,
              sourceId: _junctionPreviewSourceId,
              layout: const <String, Object>{
                'line-cap': 'round',
                'line-join': 'round',
              },
              paint: <String, Object>{
                'line-color': NavJunctionPills.cabinetLineColorHex,
                'line-width': 4.5,
                'line-dasharray': <double>[0.5, 1.5],
                'line-opacity': 0.95,
              },
            ),
            belowLayerId: 'breadcrumb-route',
          );
        } catch (_) {
          await targetStyle.addLayer(
            ml.LineStyleLayer(
              id: _junctionPreviewLayerId,
              sourceId: _junctionPreviewSourceId,
              layout: const <String, Object>{
                'line-cap': 'round',
                'line-join': 'round',
              },
              paint: <String, Object>{
                'line-color': NavJunctionPills.cabinetLineColorHex,
                'line-width': 4.5,
                'line-dasharray': <double>[0.5, 1.5],
                'line-opacity': 0.95,
              },
            ),
          );
        }
      } else {
        await targetStyle.updateGeoJsonSource(
          id: _junctionPreviewSourceId,
          data: geoJson,
        );
      }
    } catch (e) {
      debugPrint('NavigationScreen: junction preview push failed — $e');
    }
  }

  Future<void> onSwitchToCatalogTrail(
    Trail trail, {
    bool acceptCatalogPathChange = false,
  }) async {
    if (!_isMounted()) return;
    selectJunctionAlternative(null);
    await switchActiveNavigationToTrail(
      context: _context(),
      ref: _ref,
      trail: trail,
    );
    if (_isMounted() && acceptCatalogPathChange) {
      _trackProgress.acceptCatalogPathChange();
    }
  }

  void onRouteSwitchAccepted() {
    onClearPendingOffTrailOnResume?.call();
    unawaited(HapticFeedback.selectionClick());
    unawaited(_alertNotificationService.clearOffTrail());
    unawaited(_trackProgress.acceptRouteSwitch());
  }

  void onRouteSwitchKept() => _trackProgress.declineRouteSwitch();

  void onOfflineAlternateYes() {
    onClearPendingOffTrailOnResume?.call();
    _trackProgress.acceptOfflineAlternate();
    unawaited(_alertNotificationService.clearOffTrail());
  }

  void onOfflineAlternateNo() => _trackProgress.declineOfflineAlternate();

  void onWrongDirectionKept() {
    unawaited(HapticFeedback.selectionClick());
    _trackProgress.suppressWrongDirectionForSession();
  }

  Future<void> onWrongDirectionReversed({
    required Trail? trail,
    required Gpx? activeGpxOverride,
    required List<Waypoint>? activeWaypointsOverride,
  }) async {
    if (!_isMounted() || _isRecording) return;
    unawaited(HapticFeedback.selectionClick());
    final sourceGpx =
        activeGpxOverride ??
        trail?.expand?.gpx ??
        fallbackGpxFromTrackPoints(_trackProgress.navTrackPoints);
    if (sourceGpx == null) return;

    final sourceWaypoints =
        activeWaypointsOverride ??
        trail?.expand?.waypointsViaTrail ??
        const <Waypoint>[];
    final reversed = reverseActiveNavigationTrack(
      sourceGpx,
      sourceWaypoints,
      localeCode: _localeCode(),
    );
    if (reversed.navPoints.length < 2) return;

    final applied = await _trackProgress.applyReversedTrack(reversed.navPoints);
    if (!applied || !_isMounted()) return;

    final reversedManeuvers = buildNavInstructionSteps(
      reversed.response.maneuvers,
    );
    final startM = _maneuverStartMetersForResponse(
      NavigateResponse(
        maneuvers: reversedManeuvers,
        shape: reversed.response.shape,
      ),
    );
    final along = _trackProgress.lastMatchedAlongTrackM ?? 0.0;
    _setState(() {
      _onApplyReversedTrackState(
        gpx: reversed.gpx,
        waypoints: reversed.waypoints,
        reversedManeuvers: reversedManeuvers,
        startM: startM,
        switchedIndex: switchedManeuverIndex(startM, along, 0),
      );
    });
    _onAfterReverseCleanup();

    final ctx = _context();
    if (!ctx.mounted) return;
    final l10n = AppLocalizations.of(ctx) ?? _cachedL10n();
    if (l10n != null) {
      _ref
          .read(toastProvider.notifier)
          .add(
            ToastMessage(
              type: ToastType.success,
              icon: FontAwesomeIcons.circleCheck,
              text: l10n.navWrongDirectionReversedToast,
            ),
          );
    }
  }

  static Gpx? fallbackGpxFromTrackPoints(List<NavTrackPoint> points) {
    if (points.length < 2) return null;
    return Gpx()
      ..trks = <Trk>[
        Trk(
          trksegs: <Trkseg>[
            Trkseg(
              trkpts: <Wpt>[
                for (final p in points)
                  Wpt(lat: p.lat, lon: p.lon, ele: p.ele),
              ],
            ),
          ],
        ),
      ];
  }

  void dispose() {
    junctionAlternatives.dispose();
    selectedJunctionAlt.dispose();
  }
}
