import 'dart:async';
import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart' as geo;
import 'package:gpx/gpx.dart' show Wpt;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/services/navigation/nav_rescue_route_helper.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/sos/ble_heard_tracker.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_flow.dart' show startSosFromScreen;
import 'package:hiiko/services/sos/sos_location.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';
import 'package:hiiko/util/navigation/move_or_elapsed_gate.dart';
import 'package:maplibre/maplibre.dart' as ml;

Future<void> triggerNavigationSosFlow(
  BuildContext context,
  WidgetRef ref, {
  SosFixCandidate? seedFix,
  double? lastKnownAltitudeM,
  String? trailId,
  String? trailName,
  bool isStationary = false,
}) {
  final hasSeed =
      seedFix != null && !(seedFix.lat == 0.0 && seedFix.lon == 0.0);
  final pos = hasSeed ? ml.Geographic(lat: seedFix.lat, lon: seedFix.lon) : null;
  final accuracy = (seedFix?.accuracy ?? 0) > 0 ? seedFix!.accuracy! : 0.0;
  final ele = seedFix?.ele ?? lastKnownAltitudeM;
  return startSosFromScreen(
    context,
    ref,
    trailId: trailId,
    trailName: trailName,
    seedPosition: pos,
    seedAccuracy: accuracy,
    seedEle: ele,
    seedAt: seedFix?.at,
    isStationary: isStationary,
  );
}

class NavSosCoordinator {
  NavSosCoordinator({
    required this._ref,
    required this._isMounted,
    required this._isRecording,
    required this._initialPosition,
    required this._activeTrailId,
    required this._isFrozen,
    required this._lastKnownAltitudeM,
    required this._lastRawSelfFix,
    required this._readBreadcrumb,
    required this._currentGeoFix,
    required this._mapController,
    required this._cameraFollow,
    required this._trackProgress,
    required this._powerEngine,
    required this._sosOutboxStore,
    required this._bleHeard,
    required this._rescueHelper,
    required this._onSyncBleRadioMode,
  });

  final WidgetRef _ref;
  final bool Function() _isMounted;
  final bool _isRecording;
  final geo.Position? _initialPosition;
  final String Function() _activeTrailId;
  final bool Function() _isFrozen;
  final double? Function() _lastKnownAltitudeM;
  final SelfGpsObservation? Function() _lastRawSelfFix;
  final List<Wpt> Function() _readBreadcrumb;
  final ml.Geographic? Function() _currentGeoFix;
  final ml.MapController? Function() _mapController;
  final NavCameraFollowController _cameraFollow;
  final NavTrackProgressController _trackProgress;
  final MountainPowerEngine Function() _powerEngine;
  final SosOutboxAndRelayStore _sosOutboxStore;
  final BleHeardTracker _bleHeard;
  final NavRescueRouteHelper _rescueHelper;
  final VoidCallback _onSyncBleRadioMode;

  final ValueNotifier<SosAlertModel?> myActiveSos = ValueNotifier(null);
  final ValueNotifier<bool> sosSendFailed = ValueNotifier(false);
  final ValueNotifier<bool> sosResendPending = ValueNotifier(false);
  late final MySosController sosController;
  final ValueNotifier<List<SosAlertModel>> nearbySosAlerts =
      ValueNotifier<List<SosAlertModel>>(const []);
  final MoveOrElapsedGate sosBroadcastGate = MoveOrElapsedGate(
    minDistanceMeters: 15.0,
    minElapsed: const Duration(seconds: 60),
    requireBoth: true,
  );

  /// Server time minus this phone's time (HTTP `Date` of the live calls), for
  /// the responder-side expiry check of alerts of others; null when unknown.
  Duration? get serverClockOffset =>
      _ref.read(trailLiveServiceProvider)?.serverClockOffset;

  void initListeners() {
    bindSharedSos();
    myActiveSos.addListener(syncSosPowerOverride);
    nearbySosAlerts.addListener(syncSosPowerOverride);
  }

  /// Navigation does not own the phone's SOS: it mirrors [MySosController]'s
  /// state (for the banner and the failure card). The Bluetooth radio is the
  /// one app-wide engine, shared with the SOS broadcaster.
  void bindSharedSos() {
    sosController = _ref.read(mySosProvider.notifier);
    myActiveSos.value = _ref.read(mySosProvider).active;
    sosSendFailed.value = _ref.read(mySosProvider).failed;
    sosResendPending.value = _ref.read(mySosProvider).resendPending;
    _ref.listenManual<bool>(mySosProvider.select((s) => s.resendPending), (
      _,
      next,
    ) {
      if (_isMounted() && sosResendPending.value != next) {
        sosResendPending.value = next;
      }
    });
    _ref.listenManual<SosAlertModel?>(mySosProvider.select((s) => s.active), (
      _,
      next,
    ) {
      if (!_isMounted() || identical(myActiveSos.value, next)) return;
      myActiveSos.value = next;
      _onSyncBleRadioMode();
    });
    _ref.listenManual<bool>(mySosProvider.select((s) => s.failed), (_, next) {
      if (_isMounted() && sosSendFailed.value != next) {
        sosSendFailed.value = next;
      }
    });
  }

  void onSosCommunityFix(ml.Geographic fix, double? usableAlt, DateTime now) {
    final mySos = myActiveSos.value;
    if (mySos != null && sosBroadcastGate.checkAndRecord(fix, now)) {
      unawaited(
        sosController.reportPosition(
          lat: fix.lat,
          lon: fix.lon,
          ele: usableAlt ?? _lastKnownAltitudeM(),
          isStationary: _isFrozen(),
        ),
      );
    }

    final respondingSos = activeRespondingSos();
    if (respondingSos != null) {
      if (_rescueHelper.rescueRouteNotifier.value == null ||
          _rescueHelper.rescueRouteGate.shouldFire(fix, now)) {
        _rescueHelper.recomputeRescueRoute(
          fix,
          respondingSos,
          syncWithServer: true,
        );
      }
    } else if (_rescueHelper.rescueRouteNotifier.value != null) {
      _rescueHelper.rescueRouteNotifier.value = null;
      _rescueHelper.pushRescueSource(null);
    }
  }

  SosAlertModel mergeNearbySos(
    SosAlertModel existing,
    SosAlertModel incoming,
  ) {
    final preferIncomingId =
        !incoming.id.startsWith('ble-') || existing.id.startsWith('ble-');
    return incoming.copyWith(
      id: preferIncomingId ? incoming.id : existing.id,
      clientSosId: incoming.clientSosId ?? existing.clientSosId,
      amResponding: existing.amResponding || incoming.amResponding,
      responderCount: max(existing.responderCount, incoming.responderCount),
      viaBluetooth: existing.viaBluetooth || incoming.viaBluetooth,
      bleHopCount: incoming.viaBluetooth
          ? incoming.bleHopCount
          : existing.bleHopCount,
      // The newest sign of life wins, whichever channel carried it.
      lastSeenAt: _laterOf(existing.lastSeenAt, incoming.lastSeenAt),
    );
  }

  static DateTime? _laterOf(DateTime? a, DateTime? b) {
    if (a == null) return b;
    if (b == null) return a;
    return b.isAfter(a) ? b : a;
  }

  SosAlertModel? activeRespondingSos() {
    for (final s in nearbySosAlerts.value) {
      if (s.amResponding && s.status == 'active') return s;
    }
    return null;
  }

  void syncSosPowerOverride() {
    final sosEmergency =
        myActiveSos.value != null || activeRespondingSos() != null;
    _powerEngine().setSosActive(sosEmergency);
  }

  /// Forwards what the live summary says about the phone's own alert to the
  /// single owner ([MySosController]); navigation never decides it itself.
  void forwardMineFromSummary(TrailLiveSummary summary, DateTime now) {
    final currentMine = myActiveSos.value;
    final serverMine = summary.myActiveSos(now: now);
    if (serverMine != null) {
      unawaited(
        sosController.observeServerMine(
          clientSosId: serverMine.clientSosId ?? currentMine?.clientSosId,
          status: 'active',
          server: serverMine,
        ),
      );
      return;
    }
    final myCid = currentMine?.clientSosId;
    if (currentMine == null || myCid == null || myCid.isEmpty) return;
    // A nearby hiker may have relayed our offline SOS (`device_hash == ""` ->
    // `!isMine` until claimed).
    final relayedMatch = summary.sosAlerts.firstWhereOrNull(
      (s) => s.clientSosId == myCid,
    );
    if (relayedMatch != null) {
      // The phone's own alert: the server's status decides, never the clock.
      final active = relayedMatch.isActive;
      unawaited(
        sosController.observeServerMine(
          clientSosId: myCid,
          status: relayedMatch.status,
          server: relayedMatch,
        ),
      );
      if (active) unawaited(sosController.retryTick());
    }
    // Absent from the live summary is no verdict (it only lists alerts near
    // here): the owner ends only by cancel or by what the server says in
    // `GET /live/sos/mine` / the alert's own status.
  }

  void applyLiveSummarySos(TrailLiveSummary summary, DateTime now) {
    forwardMineFromSummary(summary, now);

    final myCid = myActiveSos.value?.clientSosId;
    final existingByKey = <String, SosAlertModel>{
      for (final s in nearbySosAlerts.value) s.dedupeKey: s,
    };
    final mergedNearby = <SosAlertModel>[];
    final seenKeys = <String>{};

    final serverOffset = serverClockOffset;
    for (final s in summary.nearbyActiveSos(
      now: now,
      serverClockOffset: serverOffset,
    )) {
      if (myCid != null && myCid.isNotEmpty && s.clientSosId == myCid) {
        continue;
      }
      final prev = existingByKey[s.dedupeKey];
      final combined = prev != null ? mergeNearbySos(prev, s) : s;
      if (seenKeys.add(combined.dedupeKey)) {
        mergedNearby.add(combined);
      }
    }

    // Retain BLE-discovered alerts that have not yet reached the server.
    final online = _ref.read(onlineStatusProvider);
    for (final prev in nearbySosAlerts.value) {
      if (!prev.viaBluetooth ||
          !prev.isActiveAt(now, serverClockOffset: serverOffset)) {
        continue;
      }
      final phantom = _bleHeard.isPhantom(
        prev.clientSosId,
        online: online,
        listedByServer: seenKeys.contains(prev.dedupeKey),
      );
      if (!phantom && seenKeys.add(prev.dedupeKey)) {
        mergedNearby.add(prev);
      }
    }
    nearbySosAlerts.value = mergedNearby;

    final fix = _currentGeoFix();
    if (fix != null) {
      final responding = activeRespondingSos();
      if (responding != null) {
        _rescueHelper.recomputeRescueRoute(
          fix,
          responding,
          syncWithServer: false,
        );
      } else if (_rescueHelper.rescueRouteNotifier.value != null) {
        _rescueHelper.rescueRouteNotifier.value = null;
        _rescueHelper.pushRescueSource(null);
      }
    }
  }

  void onLiveSseSosEvent(SosAlertModel incomingSos, DateTime now) {
    final currentMine = myActiveSos.value;
    final isSameAsMine =
        currentMine != null &&
        (currentMine.id == incomingSos.id ||
            (currentMine.clientSosId != null &&
                currentMine.clientSosId == incomingSos.clientSosId));
    if (incomingSos.isMine || isSameAsMine) {
      unawaited(
        sosController.observeServerMine(
          clientSosId: incomingSos.clientSosId ?? currentMine?.clientSosId,
          // The phone's own alert: the server's status decides.
          status: incomingSos.status,
          server: incomingSos,
        ),
      );
      return;
    }

    final next = List<SosAlertModel>.of(nearbySosAlerts.value);
    final idx = next.indexWhere(
      (s) => s.id == incomingSos.id || s.dedupeKey == incomingSos.dedupeKey,
    );
    if (!incomingSos.isActiveAt(now, serverClockOffset: serverClockOffset)) {
      if (idx >= 0) next.removeAt(idx);
    } else if (idx >= 0) {
      next[idx] = mergeNearbySos(next[idx], incomingSos);
    } else {
      next.insert(0, incomingSos);
    }
    nearbySosAlerts.value = next;

    final incomingCid = incomingSos.clientSosId;
    if (incomingCid != null && incomingCid.isNotEmpty) {
      unawaited(
        _sosOutboxStore.attachServerSosIdToResponderAction(
          incomingCid,
          incomingSos.id,
        ),
      );
    }

    final fix = _currentGeoFix();
    final responding = activeRespondingSos();
    if (fix != null && responding != null) {
      _rescueHelper.recomputeRescueRoute(
        fix,
        responding,
        syncWithServer: false,
      );
    } else if (responding == null &&
        _rescueHelper.rescueRouteNotifier.value != null) {
      _rescueHelper.rescueRouteNotifier.value = null;
      _rescueHelper.pushRescueSource(null);
    }
  }

  void onSosMarkerTapped(SosAlertModel sos) {
    unawaited(
      _mapController()?.safeAnimateCamera(
        center: ml.Geographic(lat: sos.lat, lon: sos.lon),
        nativeDuration: const Duration(milliseconds: 300),
        tag: 'nav_sos',
      ),
    );
  }

  /// Positions this screen can send an SOS from, freshest first by timestamp
  /// ([pickFreshestSosFix]). The navigation-start position is only one of them
  /// and is never reported as a precise fix.
  List<SosFixCandidate> sosLiveCandidates() {
    final out = <SosFixCandidate>[];
    final raw = _lastRawSelfFix();
    final rawAt = raw == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(raw.timestampMs);
    final camLat = _cameraFollow.latestLat;
    final camLon = _cameraFollow.latestLon;
    // G3 C6 / R-8: the raw accepted own fix (≤ 60 s) comes first; the
    // camera dot (snapped / coasted) only when there is none.
    final report = _trackProgress.positionForReports();
    if (report != null) {
      out.add(
        SosFixCandidate(
          lat: report.lat,
          lon: report.lon,
          accuracy: report.accuracy,
          ele: report.ele ?? _lastKnownAltitudeM(),
          at: DateTime.fromMillisecondsSinceEpoch(report.timestampMs),
          isLive: true,
        ),
      );
    } else if (camLat != null && camLon != null) {
      out.add(
        SosFixCandidate(
          lat: camLat,
          lon: camLon,
          accuracy: _trackProgress.effectiveGpsAccuracy.value,
          ele: _lastKnownAltitudeM(),
          at: rawAt,
          isLive: raw != null,
        ),
      );
    }
    if (raw != null) {
      out.add(
        SosFixCandidate(
          lat: raw.lat,
          lon: raw.lon,
          accuracy: raw.accuracy,
          ele: raw.ele ?? _lastKnownAltitudeM(),
          at: rawAt,
          isLive: true,
        ),
      );
    }
    final seed = _initialPosition;
    if (seed != null) {
      out.add(
        SosFixCandidate(
          lat: seed.latitude,
          lon: seed.longitude,
          accuracy: seed.accuracy,
          ele: seed.altitude != 0.0 ? seed.altitude : null,
          at: seed.timestamp,
        ),
      );
    }
    return out;
  }

  Future<({SosFixCandidate fix, bool isApproximate})?>
  resolveSosPosition() async {
    final candidates = sosLiveCandidates();
    try {
      final lastKnown = await geo.Geolocator.getLastKnownPosition().timeout(
        const Duration(seconds: 1),
        onTimeout: () => null,
      );
      if (lastKnown != null) {
        candidates.add(
          SosFixCandidate(
            lat: lastKnown.latitude,
            lon: lastKnown.longitude,
            accuracy: lastKnown.accuracy > 0 ? lastKnown.accuracy : null,
            ele: lastKnown.altitude != 0.0 ? lastKnown.altitude : null,
            at: lastKnown.timestamp,
          ),
        );
      }
    } catch (_) {
      // Never block opening SOS on platform/permission errors.
    }
    final breadcrumb = _readBreadcrumb();
    for (var i = breadcrumb.length - 1; i >= 0; i--) {
      final wpt = breadcrumb[i];
      if (wpt.lat != null && wpt.lon != null) {
        // No timestamp: the oldest of all, a last resort.
        candidates.add(
          SosFixCandidate(lat: wpt.lat!, lon: wpt.lon!, ele: wpt.ele),
        );
        break;
      }
    }
    final choice = pickFreshestSosFix(candidates);
    if (choice == null) return null;
    return (fix: choice.fix, isApproximate: choice.isApproximate);
  }

  Future<void> onSosButtonPressed(BuildContext context) async {
    // An alert is already running: its banner (with cancel) is on screen; do
    // not open the send screen and start a second incident.
    if (myActiveSos.value != null && !sosSendFailed.value) return;
    final resolved = await resolveSosPosition();
    if (!context.mounted) return;
    final fix = resolved?.fix;
    final activeId = _activeTrailId();
    final trail = _ref.read(trailProvider(activeId)).value;
    final rawTrailName = (trail?.name ?? '').trim();
    final trailId = _isRecording || activeId.isEmpty ? null : activeId;
    final trailName = _isRecording || rawTrailName.isEmpty
        ? null
        : rawTrailName;

    await triggerNavigationSosFlow(
      context,
      _ref,
      seedFix: fix,
      lastKnownAltitudeM: _lastKnownAltitudeM(),
      trailId: trailId,
      trailName: trailName,
      isStationary: _isFrozen(),
    );
    final active = _isMounted() ? _ref.read(mySosProvider).active : null;
    if (active != null && active.hasLocation) {
      sosBroadcastGate.record(
        ml.Geographic(lat: active.lat, lon: active.lon),
        DateTime.now(),
      );
    }
  }

  /// Cancel button of the banner: the controller clears the alert, broadcasts
  /// the cancel over Bluetooth and tells the server (retrying when offline).
  Future<void> handleResolveMySos(SosAlertModel sos) => sosController.cancel();

  void dispose() {
    myActiveSos.removeListener(syncSosPowerOverride);
    nearbySosAlerts.removeListener(syncSosPowerOverride);
    myActiveSos.dispose();
    sosSendFailed.dispose();
    sosResendPending.dispose();
    nearbySosAlerts.dispose();
  }
}
