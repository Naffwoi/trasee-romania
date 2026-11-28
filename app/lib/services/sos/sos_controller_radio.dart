import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_providers.dart';
import 'package:hiiko/services/sos/sos_radio.dart';
import 'package:hiiko/services/sos/sos_sender.dart';

/// Builds a [SosAlertModel] from a persisted [PendingMySosEntry].
SosAlertModel sosModelFromOutboxSlot(
  PendingMySosEntry mine, {
  String? status,
}) {
  final serverId = mine.serverSosId;
  return SosAlertModel(
    id: (serverId != null && serverId.isNotEmpty)
        ? serverId
        : 'local-${mine.clientSosId}',
    clientSosId: mine.clientSosId,
    trailId: mine.trailId,
    status: status ?? 'active',
    reason: mine.reason,
    message: mine.message,
    requesterName: mine.requesterName,
    lat: mine.lat,
    lon: mine.lon,
    ele: mine.ele,
    isMine: true,
    // Unknown until the radio is started again after the restart.
    viaBluetooth: false,
    bleServerConfirmed: serverId != null && serverId.isNotEmpty,
    localClaimSecret: mine.sosClaimSecret,
    locationAgeSec: mine.locationAgeSec,
    createdAt: DateTime.fromMillisecondsSinceEpoch(
      mine.createdEpochSec * 1000,
      isUtc: true,
    ),
  );
}

/// Manages Bluetooth keepalives, packet stamping, and position updates for
/// `MySosController`.
class MySosRadioCoordinator {
  MySosRadioCoordinator({
    required this.outbox,
    required this.sender,
    required this.radio,
    required this.isMounted,
    required this.getState,
    required this.now,
    required this.nowSec,
    required this.isAborted,
    required this.isCancelled,
    required this.setBle,
    required this.onApplyPositionAnswer,
    required this.onArmTimers,
  });

  static const Duration bleKeepaliveEvery = Duration(minutes: 10);

  final SosOutboxAndRelayStore Function() outbox;
  final SosSender Function() sender;
  final SosRadio Function() radio;
  final bool Function() isMounted;
  final MySosState Function() getState;
  final DateTime Function() now;
  final int Function() nowSec;
  final bool Function() isAborted;
  final bool Function(String cid) isCancelled;
  final void Function(String cid, bool on) setBle;
  final Future<void> Function(String cid, SosAlertModel updated)
  onApplyPositionAnswer;
  final void Function() onArmTimers;

  DateTime? lastBleStampAt;
  BleSosAlertPacket? lastPacket;

  void resetOnReissue() {
    lastPacket = null;
    lastBleStampAt = null;
  }

  void clearOnCancel() {
    lastBleStampAt = null;
  }

  Future<void> bleKeepaliveOp(PendingMySosEntry mine) async {
    final cid = mine.clientSosId;
    if (isCancelled(cid) || outbox().isSosCancelled(cid)) return;
    final cur = getState().active;
    if (cur == null || cur.clientSosId != cid) return;
    final t = now();
    final last = lastBleStampAt;
    if (last == null) {
      lastBleStampAt = t;
      return;
    }
    if (!t.isBefore(last) && t.difference(last) < bleKeepaliveEvery) {
      return;
    }
    final prev = lastPacket;
    final p = (prev != null && prev.clientSosId == cid) ? prev : null;
    final hasLoc = mine.hasLocation && !((p?.lat ?? mine.lat) == 0.0 && (p?.lon ?? mine.lon) == 0.0);
    final packet = await nextPacket(
      mine,
      lat: hasLoc ? (p?.lat ?? mine.lat) : 0.0,
      lon: hasLoc ? (p?.lon ?? mine.lon) : 0.0,
      eleM: p?.eleM ?? mine.ele.round(),
      isStationary: true,
    );
    if (packet == null || !isMounted() || isAborted()) return;
    if (isCancelled(cid)) return;
    await republish(packet);
  }

  Future<BleSosAlertPacket?> nextPacket(
    PendingMySosEntry slot, {
    required double lat,
    required double lon,
    required int eleM,
    required bool isStationary,
  }) async {
    final store = outbox();
    await store.refreshClock();
    final stamp = await store.nextPacketStamp(
      nowSec(),
      clientSosId: slot.clientSosId,
    );
    if (stamp == null || !isMounted()) return null;
    final packetHasLocation =
        slot.hasLocation && !(lat == 0.0 && lon == 0.0);
    final packet = BleSosAlertPacket(
      clientSosId: slot.clientSosId,
      sosClaimHash: slot.sosClaimHash,
      reason: slot.reason,
      isStationary: isStationary,
      hasLocation: packetHasLocation,
      lat: packetHasLocation ? lat : 0.0,
      lon: packetHasLocation ? lon : 0.0,
      eleM: eleM,
      createdEpochSec: stamp,
      shortMsg: BleSosAlertPacket.composeShortMsg(
        requesterName: slot.requesterName,
        message: slot.message,
      ),
    );
    lastPacket = packet;
    lastBleStampAt = now();
    return packet;
  }

  Future<void> publishCurrent() async {
    final slot = outbox().myPendingSos;
    final cur = getState().active;
    if (slot == null ||
        !slot.isActive ||
        cur == null ||
        cur.clientSosId != slot.clientSosId) {
      return;
    }
    final last = lastPacket;
    await republish(
      last != null && last.clientSosId == slot.clientSosId
          ? last
          : SosSender.blePacketFor(slot),
    );
  }

  Future<void> republish(BleSosAlertPacket packet) async {
    final cid = packet.clientSosId;
    if (isCancelled(cid) || outbox().isSosCancelled(cid)) return;
    var on = false;
    try {
      on = await radio().publishAlert(packet);
    } catch (e) {
      debugPrint('MySosController: BLE publish failed — $e');
    }
    setBle(cid, on);
  }

  Future<void> reportPositionOp({
    required double lat,
    required double lon,
    double? ele,
    bool isStationary = false,
  }) async {
    Future<void>? bleFuture;
    try {
      if (!isMounted()) return;
      final cur = getState().active;
      final slot = outbox().myPendingSos;
      if (cur == null ||
          slot == null ||
          !slot.isActive ||
          slot.clientSosId != cur.clientSosId ||
          isCancelled(slot.clientSosId)) {
        return;
      }
      final altitude = ele ?? cur.ele;
      final packet = await nextPacket(
        slot,
        lat: lat,
        lon: lon,
        eleM: altitude.round(),
        isStationary: isStationary,
      );
      if (packet == null || !isMounted()) return;
      bleFuture = republish(packet);
      final serverId = slot.serverSosId;
      if (serverId == null || serverId.isEmpty) return;
      if (cur.status == 'expired') return;
      final updated = await sender().pushPosition(
        serverSosId: serverId,
        sosClaimSecret: slot.sosClaimSecret,
        lat: lat,
        lon: lon,
        ele: altitude,
        packetEpochSec: packet.createdEpochSec,
      );
      if (updated == null || !isMounted()) return;
      await onApplyPositionAnswer(slot.clientSosId, updated);
    } finally {
      if (bleFuture != null) await bleFuture;
      if (isMounted()) onArmTimers();
    }
  }
}
