import 'dart:async';
import 'dart:math' show max;

import 'package:collection/collection.dart';
import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/navigation/nav_rescue_route_helper.dart';
import 'package:hiiko/services/navigation/nav_sos_coordinator.dart';
import 'package:hiiko/services/sos/ble_heard_tracker.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:maplibre/maplibre.dart' as ml;

class NavSosResponderCoordinator {
  NavSosResponderCoordinator({
    required this._ref,
    required this._isMounted,
    required this._isRecording,
    required this._activeTrailId,
    required this._lastKnownAltitudeM,
    required this._currentGeoFix,
    required this._liveService,
    required this._bleMeshEngine,
    required this._sosOutboxStore,
    required this._bleHeard,
    required this._liveActionBusy,
    required this._sosCoordinator,
    required this._rescueHelper,
    required this._resolveDeviceToken,
    required this._ensureBlePermissions,
    required this._flushSosOutboxAndRelayQueue,
  });

  final WidgetRef _ref;
  final bool Function() _isMounted;
  final bool _isRecording;
  final String Function() _activeTrailId;
  final double? Function() _lastKnownAltitudeM;
  final ml.Geographic? Function() _currentGeoFix;
  final TrailLiveService? Function() _liveService;
  final BleMeshEngine _bleMeshEngine;
  final SosOutboxAndRelayStore _sosOutboxStore;
  final BleHeardTracker _bleHeard;
  final ValueNotifier<bool> _liveActionBusy;
  final NavSosCoordinator _sosCoordinator;
  final NavRescueRouteHelper _rescueHelper;
  final Future<String> Function() _resolveDeviceToken;
  final Future<bool> Function() _ensureBlePermissions;
  final Future<void> Function() _flushSosOutboxAndRelayQueue;

  void handleIncomingSosBusAction(IncomingSosActionRequest request) {
    if (!_isMounted()) return;
    var target = _sosCoordinator.nearbySosAlerts.value.firstWhereOrNull(
      (s) => s.dedupeKey == request.id,
    );
    if (target == null) {
      final incoming = _ref.read(incomingSosBusProvider).byId(request.id);
      if (incoming == null) return;
      target = incoming.toAlertModel();
      _sosCoordinator.nearbySosAlerts.value = <SosAlertModel>[
        target,
        ..._sosCoordinator.nearbySosAlerts.value,
      ];
    }
    if (!target.amResponding) unawaited(handleRespondComing(target));
  }

  Future<void> handleRespondComing(SosAlertModel sos) async {
    final pos = _currentGeoFix();
    if (pos == null) return;
    final route = _rescueHelper.recomputeRescueRoute(
      pos,
      sos,
      syncWithServer: false,
    );

    final updatedLocal = sos.copyWith(
      amResponding: true,
      responderCount: sos.amResponding
          ? sos.responderCount
          : sos.responderCount + 1,
    );
    _sosCoordinator.nearbySosAlerts.value = <SosAlertModel>[
      for (final s in _sosCoordinator.nearbySosAlerts.value)
        if (s.dedupeKey == sos.dedupeKey)
          updatedLocal
        else
          s.copyWith(amResponding: false),
    ];

    final cid = sos.clientSosId;
    final nowEpochSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    if (cid != null && cid.isNotEmpty) {
      final token = await _resolveDeviceToken();
      if (!_isMounted()) return;
      final respIdHex = deriveBleResponderIdHex(
        clientSosId: cid,
        responderDeviceToken: token,
      );
      final etaMin = route != null
          ? max(1, (route.estimatedSeconds / 60.0).round())
          : null;
      final distM = route?.distanceM.round();
      final ackPkt = BleSosAckPacket(
        clientSosId: cid,
        responderIdHex: respIdHex,
        etaMin: etaMin,
        distM: distM,
        comingToHelp: true,
        ackEpochSec: nowEpochSec,
      );
      _rescueHelper.lastBleResponderAckAt = DateTime.now();
      unawaited(
        _ensureBlePermissions().then((_) {
          if (!_isMounted()) return;
          unawaited(_bleMeshEngine.publishLocalSosAck(ackPkt));
        }),
      );
      await _sosOutboxStore.setPendingResponderAction(
        PendingResponderAction(
          clientSosId: cid,
          serverSosId: sos.id.startsWith('ble-') ? null : sos.id,
          status: 'coming',
          lat: pos.lat,
          lon: pos.lon,
          ele: _lastKnownAltitudeM() ?? 0.0,
          distanceM: route?.distanceM,
          etaSec: route?.estimatedSeconds,
          createdEpochSec: nowEpochSec,
        ),
      );
    }

    final service = _liveService();
    if (service == null ||
        !service.isConfigured ||
        sos.id.startsWith('ble-') ||
        sos.id.startsWith('local-')) {
      return;
    }

    _liveActionBusy.value = true;
    try {
      final synced = await service.respondToSos(
        sosId: sos.id,
        status: 'coming',
        lat: pos.lat,
        lon: pos.lon,
        ele: _lastKnownAltitudeM(),
        distanceM: route?.distanceM,
        etaSec: route?.estimatedSeconds,
      );
      await _sosOutboxStore.clearPendingResponderAction();
      if (!_isMounted()) return;
      _rescueHelper.lastResponderSyncAt = DateTime.now();
      _sosCoordinator.nearbySosAlerts.value = <SosAlertModel>[
        for (final s in _sosCoordinator.nearbySosAlerts.value)
          if (s.dedupeKey == synced.dedupeKey || s.id == synced.id)
            _sosCoordinator.mergeNearbySos(s, synced).copyWith(amResponding: true)
          else
            s,
      ];
    } catch (e) {
      debugPrint('NavigationScreen: respondToSos queued offline — $e');
    } finally {
      if (_isMounted()) _liveActionBusy.value = false;
    }
  }

  Future<void> handleCancelRespond(SosAlertModel sos) async {
    _rescueHelper.rescueRouteNotifier.value = null;
    _rescueHelper.pushRescueSource(null);
    _sosCoordinator.nearbySosAlerts.value = <SosAlertModel>[
      for (final s in _sosCoordinator.nearbySosAlerts.value)
        if (s.dedupeKey == sos.dedupeKey)
          s.copyWith(amResponding: false)
        else
          s,
    ];

    final pos = _currentGeoFix();
    final cid = sos.clientSosId;
    final nowEpochSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    if (cid != null && cid.isNotEmpty) {
      final token = await _resolveDeviceToken();
      if (!_isMounted()) return;
      final respIdHex = deriveBleResponderIdHex(
        clientSosId: cid,
        responderDeviceToken: token,
      );
      final cancelAck = BleSosAckPacket(
        clientSosId: cid,
        responderIdHex: respIdHex,
        cancelled: true,
        ackEpochSec: nowEpochSec,
      );
      unawaited(_bleMeshEngine.publishLocalSosAck(cancelAck));
      if (pos != null) {
        await _sosOutboxStore.setPendingResponderAction(
          PendingResponderAction(
            clientSosId: cid,
            serverSosId: sos.id.startsWith('ble-') ? null : sos.id,
            status: 'cancelled',
            lat: pos.lat,
            lon: pos.lon,
            ele: _lastKnownAltitudeM() ?? 0.0,
            createdEpochSec: nowEpochSec,
          ),
        );
      } else {
        await _sosOutboxStore.clearPendingResponderAction();
      }
    }

    final service = _liveService();
    if (pos == null ||
        service == null ||
        !service.isConfigured ||
        sos.id.startsWith('ble-') ||
        sos.id.startsWith('local-')) {
      return;
    }
    _liveActionBusy.value = true;
    try {
      final synced = await service.respondToSos(
        sosId: sos.id,
        status: 'cancelled',
        lat: pos.lat,
        lon: pos.lon,
        ele: _lastKnownAltitudeM(),
      );
      await _sosOutboxStore.clearPendingResponderAction();
      if (!_isMounted()) return;
      _sosCoordinator.nearbySosAlerts.value = <SosAlertModel>[
        for (final s in _sosCoordinator.nearbySosAlerts.value)
          if (s.dedupeKey == synced.dedupeKey || s.id == synced.id)
            _sosCoordinator
                .mergeNearbySos(s, synced)
                .copyWith(amResponding: false)
          else
            s,
      ];
    } catch (e) {
      debugPrint('NavigationScreen: cancel respondToSos queued offline — $e');
    } finally {
      if (_isMounted()) _liveActionBusy.value = false;
    }
  }

  void onBleSosAlertReceived(BleSosAlertPacket pkt) {
    if (!_isMounted()) return;
    final mySos = _sosCoordinator.myActiveSos.value;
    if (mySos != null && mySos.clientSosId == pkt.clientSosId) {
      return;
    }
    // An echo of an alert this person already cancelled is never shown again.
    if (_sosOutboxStore.isSosCancelled(pkt.clientSosId)) return;

    // Only a packet stamped newer than any heard before is a sign of life; a
    // multi-hop echo of an old packet keeps the previous `lastSeenAt`.
    final freshSign = _bleHeard.noteHeard(pkt.clientSosId, pkt.createdEpochSec);
    if (!freshSign &&
        _bleHeard.isStale(pkt.clientSosId) &&
        !_sosCoordinator.nearbySosAlerts.value.any(
          (s) => s.clientSosId == pkt.clientSosId,
        )) {
      // Stale echo of an alert already dropped: do not bring it back.
      return;
    }

    final split = pkt.splitRequesterAndMessage();
    final activeId = _activeTrailId();
    final incomingModel = SosAlertModel(
      id: 'ble-${pkt.clientSosId}',
      clientSosId: pkt.clientSosId,
      trailId: _isRecording || activeId.isEmpty ? null : activeId,
      status: 'active',
      reason: pkt.reason,
      message: split.message,
      requesterName: split.requesterName,
      lat: pkt.lat,
      lon: pkt.lon,
      ele: pkt.eleM.toDouble(),
      isMine: false,
      viaBluetooth: true,
      bleHopCount: pkt.hopCount,
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        pkt.createdEpochSec * 1000,
        isUtc: true,
      ),
      // A newer packet: a sign of life, in (estimated) server time like the
      // server's own `lastSeenAt`. An echo leaves the previous value.
      lastSeenAt: freshSign
          ? DateTime.now().toUtc().add(
              _sosCoordinator.serverClockOffset ?? Duration.zero,
            )
          : null,
    );

    final next = List<SosAlertModel>.of(_sosCoordinator.nearbySosAlerts.value);
    final idx = next.indexWhere((s) => s.dedupeKey == incomingModel.dedupeKey);
    if (idx >= 0) {
      next[idx] = _sosCoordinator.mergeNearbySos(next[idx], incomingModel);
    } else {
      next.insert(0, incomingModel);
    }
    _sosCoordinator.nearbySosAlerts.value = next;

    // The app-level IncomingSosBleBridge notifies and feeds the SOS page;
    // here the packet only updates the banner, the rescue route and the
    // relay queue.
    final fix = _currentGeoFix();

    if (fix != null) {
      final responding = _sosCoordinator.activeRespondingSos();
      if (responding != null && responding.clientSosId == pkt.clientSosId) {
        _rescueHelper.recomputeRescueRoute(
          fix,
          responding,
          syncWithServer: false,
        );
      }
    }

    unawaited(
      _sosOutboxStore
          .upsertRelayedAlert(
            clientSosId: pkt.clientSosId,
            sosClaimHash: pkt.sosClaimHash,
            trailId: _isRecording || activeId.isEmpty ? null : activeId,
            reason: pkt.reason,
            message: split.message,
            requesterName: split.requesterName,
            lat: pkt.lat,
            lon: pkt.lon,
            ele: pkt.eleM.toDouble(),
            packetEpochSec: pkt.createdEpochSec,
            hopCount: pkt.hopCount,
          )
          .then((_) => _flushSosOutboxAndRelayQueue()),
    );
  }

  void onBleSosAckReceived(BleSosAckPacket pkt) {
    if (!_isMounted()) return;
    _sosCoordinator.sosController.applyBleAck(pkt);
  }

  void onBleSosResolvedReceived(BleSosResolvedPacket pkt) {
    if (!_isMounted()) return;
    _sosCoordinator.nearbySosAlerts.value = _sosCoordinator
        .nearbySosAlerts
        .value
        .where((s) => s.clientSosId != pkt.clientSosId)
        .toList(growable: false);

    if (_sosCoordinator.activeRespondingSos() == null &&
        _rescueHelper.rescueRouteNotifier.value != null) {
      _rescueHelper.rescueRouteNotifier.value = null;
      _rescueHelper.pushRescueSource(null);
    }

    unawaited(
      _sosOutboxStore
          .applyVerifiedResolution(
            clientSosId: pkt.clientSosId,
            sosRevealTokenHex: pkt.sosRevealTokenHex,
            resolvedEpochSec: pkt.resolvedEpochSec,
          )
          .then((applied) {
            if (applied) {
              return _flushSosOutboxAndRelayQueue();
            }
            return Future<void>.value();
          }),
    );
  }
}
