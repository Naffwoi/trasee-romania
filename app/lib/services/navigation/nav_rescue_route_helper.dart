import 'dart:async';
import 'dart:math' show max;

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/navigation/nav_map_sources_controller.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/move_or_elapsed_gate.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:maplibre/maplibre.dart' as ml;

class NavRescueRouteHelper {
  NavRescueRouteHelper({
    required this._isMounted,
    required this._isOnline,
    required this._demGrid,
    required this._trackProgress,
    required this._mapSources,
    required this._bleMeshEngine,
    required this._liveService,
    required this._mapController,
    required this._currentGeoFix,
    required this._lastKnownAltitudeM,
    required this._localeCode,
    required this._resolveDeviceToken,
    required this._activeRespondingSos,
  });

  final bool Function() _isMounted;
  final bool Function() _isOnline;
  final DemTileGrid _demGrid;
  final NavTrackProgressController _trackProgress;
  final NavMapSourcesController _mapSources;
  final BleMeshEngine _bleMeshEngine;
  final TrailLiveService? Function() _liveService;
  final ml.MapController? Function() _mapController;
  final ml.Geographic? Function() _currentGeoFix;
  final double? Function() _lastKnownAltitudeM;
  final String Function() _localeCode;
  final Future<String> Function() _resolveDeviceToken;
  final SosAlertModel? Function() _activeRespondingSos;

  final ValueNotifier<OffTrailRerouteResult?> rescueRouteNotifier =
      ValueNotifier(null);
  final MoveOrElapsedGate rescueRouteGate = MoveOrElapsedGate(
    minDistanceMeters: 20.0,
    minElapsed: const Duration(seconds: 12),
  );
  DateTime? lastResponderSyncAt;
  DateTime? lastBleResponderAckAt;
  bool _rescueDemPrefetchStarted = false;

  void clearRescueRoute() {
    if (rescueRouteNotifier.value != null) {
      rescueRouteNotifier.value = null;
      pushRescueSource(null);
    }
  }

  OffTrailRerouteResult? recomputeRescueRoute(
    ml.Geographic userPos,
    SosAlertModel sos, {
    required bool syncWithServer,
  }) {
    final targetPos = ml.Geographic(lat: sos.lat, lon: sos.lon);
    if (!_rescueDemPrefetchStarted &&
        _isOnline() &&
        (_demGrid.sampleElevation(userPos.lat, userPos.lon) == null ||
            _demGrid.sampleElevation(targetPos.lat, targetPos.lon) == null)) {
      _rescueDemPrefetchStarted = true;
      unawaited(
        _demGrid.prefetchCorridor([userPos, targetPos]).then((_) {
          if (!_isMounted()) return;
          final active = _activeRespondingSos();
          final cur = _currentGeoFix();
          if (active != null && cur != null) {
            recomputeRescueRoute(cur, active, syncWithServer: false);
          }
        }),
      );
    }

    final route = OffTrailRouter.computeDirectRescueRoute(
      userPos: userPos,
      userEleM: _lastKnownAltitudeM(),
      targetPos: targetPos,
      targetEleM: sos.ele > 0 ? sos.ele : null,
      referencePoints: _trackProgress.navTrackPoints,
      sampler: _demGrid.sampleElevation,
      mode: _trackProgress.offTrailMode,
      localeCode: _localeCode(),
      isCycling: _trackProgress.isCycling,
    );

    final now = DateTime.now();
    rescueRouteGate.record(userPos, now);
    rescueRouteNotifier.value = route;
    pushRescueSource(route);

    if (syncWithServer && route != null) {
      // Broadcast updated live BLE responder ETA/distance >= every 30s when offline/BLE.
      final cid = sos.clientSosId;
      final lastBleAck = lastBleResponderAckAt;
      if (cid != null &&
          cid.isNotEmpty &&
          _bleMeshEngine.isSupportedPlatform &&
          (lastBleAck == null || now.difference(lastBleAck).inSeconds >= 32)) {
        lastBleResponderAckAt = now;
        unawaited(
          _resolveDeviceToken().then((token) {
            if (!_isMounted()) return;
            final respIdHex = deriveBleResponderIdHex(
              clientSosId: cid,
              responderDeviceToken: token,
            );
            final ack = BleSosAckPacket(
              clientSosId: cid,
              responderIdHex: respIdHex,
              etaMin: max(1, (route.estimatedSeconds / 60.0).round()),
              distM: route.distanceM.round(),
              comingToHelp: true,
              ackEpochSec: now.toUtc().millisecondsSinceEpoch ~/ 1000,
            );
            unawaited(_bleMeshEngine.publishLocalSosAck(ack));
          }),
        );
      }

      final lastSync = lastResponderSyncAt;
      final sinceSync = lastSync == null
          ? 999
          : now.difference(lastSync).inSeconds;
      final service = _liveService();
      if (sinceSync >= 20 &&
          service != null &&
          service.isConfigured &&
          !sos.id.startsWith('ble-') &&
          !sos.id.startsWith('local-')) {
        lastResponderSyncAt = now;
        unawaited(
          service
              .respondToSos(
                sosId: sos.id,
                status: 'coming',
                lat: userPos.lat,
                lon: userPos.lon,
                ele: _lastKnownAltitudeM(),
                distanceM: route.distanceM,
                etaSec: route.estimatedSeconds,
              )
              .catchError((Object _) => sos),
        );
      }
    }
    return route;
  }

  void pushRescueSource(OffTrailRerouteResult? rescueRoute) =>
      _mapSources.pushRescueSource(rescueRoute);

  void routeToPoint({
    required double lat,
    required double lon,
    double? eleM,
    ml.Geographic? fallbackPos,
  }) {
    final pos = _currentGeoFix() ?? fallbackPos;
    if (pos == null) return;
    final targetGeo = ml.Geographic(lat: lat, lon: lon);
    if (_isOnline() &&
        (_demGrid.sampleElevation(pos.lat, pos.lon) == null ||
            _demGrid.sampleElevation(targetGeo.lat, targetGeo.lon) == null)) {
      unawaited(
        _demGrid.prefetchCorridor([pos, targetGeo]).then((_) {
          if (!_isMounted()) return;
          final cur = _currentGeoFix() ?? fallbackPos;
          if (cur == null) return;
          final refreshed = OffTrailRouter.computeDirectRescueRoute(
            userPos: cur,
            userEleM: _lastKnownAltitudeM(),
            targetPos: targetGeo,
            targetEleM: eleM,
            referencePoints: _trackProgress.navTrackPoints,
            sampler: _demGrid.sampleElevation,
            mode: _trackProgress.offTrailMode,
            localeCode: _localeCode(),
            isCycling: _trackProgress.isCycling,
          );
          rescueRouteNotifier.value = refreshed;
          pushRescueSource(refreshed);
        }),
      );
    }

    final route = OffTrailRouter.computeDirectRescueRoute(
      userPos: pos,
      userEleM: _lastKnownAltitudeM(),
      targetPos: targetGeo,
      targetEleM: eleM,
      referencePoints: _trackProgress.navTrackPoints,
      sampler: _demGrid.sampleElevation,
      mode: _trackProgress.offTrailMode,
      localeCode: _localeCode(),
      isCycling: _trackProgress.isCycling,
    );
    rescueRouteNotifier.value = route;
    pushRescueSource(route);
    unawaited(
      _mapController()?.safeAnimateCamera(
        center: targetGeo,
        nativeDuration: const Duration(milliseconds: 500),
        tag: 'nav_route_to_point',
      ),
    );
  }

  void handleRouteToSalvamontBase(
    SalvamontPoint target, {
    ml.Geographic? fallbackPos,
  }) => routeToPoint(
    lat: target.lat,
    lon: target.lon,
    eleM: target.ele.toDouble(),
    fallbackPos: fallbackPos,
  );

  void dispose() {
    rescueRouteNotifier.dispose();
  }
}
