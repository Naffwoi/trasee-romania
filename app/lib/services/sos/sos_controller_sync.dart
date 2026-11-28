import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart'
    show BleSosResolvedPacket;
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_controller_radio.dart';
import 'package:hiiko/services/sos/sos_providers.dart';
import 'package:hiiko/services/sos/sos_radio.dart';
import 'package:hiiko/services/sos/sos_sender.dart';

/// Coordinates background retry, status polling, keepalive, BLE republishing,
/// and server observation for `MySosController`.
class MySosSyncCoordinator {
  MySosSyncCoordinator({
    required this.outbox,
    required this.sender,
    required this.radio,
    required this.isMounted,
    required this.isOnline,
    required this.getState,
    required this.setState,
    required this.now,
    required this.nowSec,
    required this.isAborted,
    required this.isCancelled,
    required this.setBle,
    required this.onFailedByAirChanged,
    required this.onBleAckRespondersCleared,
    required this.onTriggerRetryTick,
    required this.onRerunTickIfAborted,
    required this.onApplySendResult,
  });

  static const Duration retryEvery = Duration(seconds: 30);
  static const Duration statusPollEvery = Duration(seconds: 60);
  static const Duration keepaliveEvery = Duration(minutes: 25);
  static const Duration keepaliveBackoffMin = Duration(seconds: 30);
  static const Duration keepaliveBackoffMax = Duration(minutes: 5);
  static const Duration bleKeepaliveEvery =
      MySosRadioCoordinator.bleKeepaliveEvery;
  static const Duration bleTimerEvery = Duration(minutes: 1);

  final SosOutboxAndRelayStore Function() outbox;
  final SosSender Function() sender;
  final SosRadio Function() radio;
  final bool Function() isMounted;
  final bool Function() isOnline;
  final MySosState Function() getState;
  final void Function(MySosState next) setState;
  final DateTime Function() now;
  final int Function() nowSec;
  final bool Function() isAborted;
  final bool Function(String cid) isCancelled;
  final void Function(String cid, bool on) setBle;
  final void Function(bool failedByAir) onFailedByAirChanged;
  final void Function() onBleAckRespondersCleared;
  final Future<void> Function() onTriggerRetryTick;
  final void Function() onRerunTickIfAborted;
  final void Function(SosSendResult result) onApplySendResult;

  final Set<String> _resolvesInFlight = <String>{};
  final Set<String> _resolvedBroadcast = <String>{};
  final Set<String> reissued = <String>{};

  late final MySosRadioCoordinator radioCoord = MySosRadioCoordinator(
    outbox: outbox,
    sender: sender,
    radio: radio,
    isMounted: isMounted,
    getState: getState,
    now: now,
    nowSec: nowSec,
    isAborted: isAborted,
    isCancelled: isCancelled,
    setBle: setBle,
    onApplyPositionAnswer: applyPositionAnswer,
    onArmTimers: armTimers,
  );

  Timer? retryTimer;
  Timer? bleTimer;
  DateTime? _lastPollAt;
  DateTime? _lastKeepaliveAt;
  int _keepaliveFailures = 0;
  DateTime? _keepaliveRetryAt;
  DateTime? _createRetryAt;
  bool resendWanted = false;

  bool get _createHeldBack {
    final at = _createRetryAt;
    if (at == null) return false;
    final t = now();
    return t.isBefore(at) && at.difference(t) <= SosSender.maxCreateBackoff;
  }

  void setCreateBackoff(Duration? wait) {
    _createRetryAt = wait == null ? null : now().add(wait);
  }

  void clearOnCancel() {
    resendWanted = false;
    radioCoord.clearOnCancel();
  }

  void cancelTimers() {
    retryTimer?.cancel();
    bleTimer?.cancel();
  }

  void setResendWanted(bool wanted, {String? cid}) {
    resendWanted = wanted;
    final cur = getState();
    if (isMounted() && cur.resendPending != wanted) {
      setState(cur.copyWith(resendPending: wanted));
    }
    final id = cid ?? cur.active?.clientSosId;
    if (id != null && id.isNotEmpty) persistFlags(id, resend: wanted);
  }

  void persistFlags(String cid, {bool? expired, bool? resend}) {
    try {
      final store = outbox();
      if (!store.updateMySosFlagsSync(
        clientSosId: cid,
        serverExpired: expired,
        resendWanted: resend,
      )) {
        unawaited(
          store.updateMySosFlags(
            clientSosId: cid,
            serverExpired: expired,
            resendWanted: resend,
          ),
        );
      }
    } catch (e) {
      debugPrint('MySosController: slot flags write failed — $e');
    }
  }

  void onServerActive(String cid) {
    setResendWanted(false, cid: cid);
    persistFlags(cid, expired: false);
  }

  Future<PendingSosResolve?> resolveFromDerived(
    String cid,
    String? serverId,
  ) async {
    final creds = await sender().deriveCredentials(cid);
    if (creds == null) return null;
    final t = nowSec();
    return PendingSosResolve(
      clientSosId: cid,
      sosClaimSecret: creds.sosClaimSecret,
      sosClaimHash: creds.sosClaimHash,
      serverSosId: (serverId != null && !serverId.startsWith('local-'))
          ? serverId
          : null,
      createdEpochSec: t,
      resolvedEpochSec: t,
    );
  }

  Future<void> broadcastResolvedPacket(
    String cid,
    int resolvedEpochSec,
    String secretHex,
  ) async {
    if (!_resolvedBroadcast.add(cid)) return;
    try {
      final pkt = BleSosResolvedPacket.fromHexSecret(
        clientSosId: cid,
        resolvedEpochSec: resolvedEpochSec,
        sosClaimSecretHex: secretHex,
      );
      await radio().publishResolved(pkt);
    } catch (e) {
      debugPrint('MySosController: BLE SOS_RESOLVED failed — $e');
    }
  }

  Future<void> sendPendingResolve(PendingSosResolve r) async {
    if (!isMounted() || !_resolvesInFlight.add(r.clientSosId)) return;
    try {
      final verdict = await sender().sendResolve(r);
      switch (verdict) {
        case SosServerVerdict.ok:
          await outbox().clearPendingResolve(r.clientSosId);
        case SosServerVerdict.gone:
          debugPrint(
            'MySosController: server called the resolve of ${r.clientSosId} '
            'malformed / gone; dropped',
          );
          await outbox().clearPendingResolve(r.clientSosId);
        case SosServerVerdict.forbidden:
          debugPrint(
            'MySosController: server refused the resolve of ${r.clientSosId}; '
            'dropped',
          );
          await outbox().clearPendingResolve(r.clientSosId);
        case SosServerVerdict.retry:
          break;
      }
    } finally {
      _resolvesInFlight.remove(r.clientSosId);
    }
  }

  Future<void> stopRadio(String cid) async {
    try {
      await radio().stopAlert(cid);
    } catch (e) {
      debugPrint('MySosController: stopping the BLE advert failed — $e');
    }
  }

  Future<void> observeOp(
    String? clientSosId,
    String? status,
    SosAlertModel? server,
  ) async {
    try {
      if (!isMounted()) return;
      final cid = clientSosId?.trim().toLowerCase();
      if (cid == null || cid.isEmpty) return;
      final store = outbox();
      await store.ensureLoaded();
      final active = status == 'active';
      final ended = status == 'resolved' || status == 'cancelled';

      if (isCancelled(cid) || store.isSosCancelled(cid)) {
        if (active) await reResolve(cid, server?.id);
        return;
      }
      final cur = getState().active;
      final slot = store.myPendingSos;
      final isCurrent = cur?.clientSosId == cid;
      final inSlot = slot?.clientSosId == cid;

      if (!active) {
        if (isCurrent || inSlot) {
          if (status == 'expired') {
            await ownerExpiredOp(cid);
          } else if (ended) {
            await serverResolvedOp(cid);
          }
        }
        return;
      }
      if (isCurrent) {
        if (server != null) {
          onServerActive(cid);
          setState(getState().copyWith(active: mergeServerIntoMySos(cur!, server)));
          if (inSlot && slot!.serverSosId == null) {
            await store.markMySosSyncedOnline(
              clientSosId: cid,
              serverSosId: server.id,
            );
          }
        }
        return;
      }
      if (cur == null && slot == null && server != null) {
        setState(getState().copyWith(active: server.copyWith(isMine: true)));
      }
    } catch (e) {
      debugPrint('MySosController: observe failed — $e');
    } finally {
      if (isMounted()) armTimers();
    }
  }

  Future<void> reResolve(String cid, String? serverId) async {
    final store = outbox();
    PendingSosResolve? r;
    for (final p in store.pendingResolves) {
      if (p.clientSosId == cid) r = p;
    }
    if (r == null) {
      r = await resolveFromDerived(cid, serverId);
      if (r == null) return;
      await store.addPendingResolve(r);
    } else if (r.serverSosId == null &&
        serverId != null &&
        !serverId.startsWith('local-')) {
      r = r.copyWith(serverSosId: serverId);
      await store.addPendingResolve(r);
    }
    await sendPendingResolve(r);
  }

  Future<void> serverResolvedOp(String cid) async {
    await outbox().clearMyPendingSos(clientSosId: cid);
    if (!isMounted()) return;
    resendWanted = false;
    final cur = getState().active;
    if (cur == null || cur.clientSosId == cid) {
      onBleAckRespondersCleared();
      setState(
        getState().copyWith(
          clearActive: true,
          failed: false,
          resendPending: false,
        ),
      );
    }
    await stopRadio(cid);
  }

  Future<void> ownerExpiredOp(String cid) async {
    if (!isMounted() || isCancelled(cid)) return;
    onFailedByAirChanged(false);
    final cur = getState().active;
    if (cur != null && cur.clientSosId == cid) {
      persistFlags(cid, expired: true);
      setState(
        getState().copyWith(
          active: cur.copyWith(status: 'expired'),
          failed: false,
          submitting: false,
        ),
      );
      return;
    }
    final slot = outbox().myPendingSos;
    if (cur == null && slot != null && slot.clientSosId == cid) {
      persistFlags(cid, expired: true);
      setState(
        getState().copyWith(
          active: sosModelFromOutboxSlot(slot, status: 'expired'),
          failed: false,
          submitting: false,
        ),
      );
      await publishCurrent();
    }
  }

  Future<void> resendOp() async {
    try {
      if (!isMounted()) return;
      final store = outbox();
      await store.refreshClock();
      await store.ensureLoaded();
      final mine = store.myPendingSos;
      final cur = getState().active;
      if (mine == null ||
          !mine.isActive ||
          cur == null ||
          cur.clientSosId != mine.clientSosId ||
          isCancelled(mine.clientSosId)) {
        return;
      }
      await createOp(mine, fresh: true);
    } catch (e) {
      debugPrint('MySosController: resend failed — $e');
    } finally {
      if (isMounted()) armTimers();
    }
  }

  void armTimers() {
    if (!isMounted()) return;
    final store = outbox();
    final mine = store.myPendingSos;
    final liveSlot =
        mine != null &&
        mine.isActive &&
        (mine.needsServerCreateOrClaim || mine.serverSosId != null);
    final owes = store.pendingResolves.isNotEmpty || liveSlot;
    if (owes) {
      _lastPollAt ??= now();
      final running = retryTimer;
      if (running == null || !running.isActive) {
        retryTimer = Timer.periodic(
          retryEvery,
          (_) => unawaited(onTriggerRetryTick()),
        );
      }
    } else {
      retryTimer?.cancel();
      retryTimer = null;
      _lastPollAt = null;
    }
    final advertised = mine != null && mine.isActive;
    if (advertised && !owes) {
      final running = bleTimer;
      if (running == null || !running.isActive) {
        bleTimer = Timer.periodic(
          bleTimerEvery,
          (_) => unawaited(onTriggerRetryTick()),
        );
      }
    } else {
      bleTimer?.cancel();
      bleTimer = null;
    }
  }

  Future<void> tickOp(
    bool forcePoll, {
    required void Function() onAbortedTick,
  }) async {
    try {
      if (!isMounted()) return;
      final store = outbox();
      await store.refreshClock();
      await store.ensureLoaded();

      for (final r in List<PendingSosResolve>.of(store.pendingResolves)) {
        if (isAborted()) return;
        await sendPendingResolve(r);
        if (!isMounted()) return;
      }
      if (isAborted()) return;

      final mine = store.myPendingSos;
      if (mine != null && mine.isActive) {
        final cid = mine.clientSosId;
        await radioCoord.bleKeepaliveOp(mine);
        if (isAborted() || !isMounted()) return;
        if (_isExpiredState(cid)) {
          if (resendWanted) await createOp(mine, fresh: true);
          if (isAborted() || !isMounted()) return;
          if (_isExpiredState(cid) && _pollDue(forcePoll)) await _pollOp(mine);
        } else if (mine.needsServerCreateOrClaim) {
          if (!_createHeldBack) await createOp(mine);
        } else if (mine.serverSosId != null) {
          if (_pollDue(forcePoll)) await _pollOp(mine);
          if (isAborted() || !isMounted()) return;
          if (!_isExpiredState(cid) &&
              store.myPendingSos?.clientSosId == cid) {
            await _keepaliveOp(mine);
          }
        }
      }
    } catch (e) {
      debugPrint('MySosController: tick failed — $e');
    } finally {
      if (isMounted()) {
        if (isAborted()) {
          onAbortedTick();
          onRerunTickIfAborted();
        }
        armTimers();
      }
    }
  }

  bool _isExpiredState(String cid) {
    final cur = getState().active;
    return cur != null && cur.clientSosId == cid && cur.status == 'expired';
  }

  bool _pollDue(bool forcePoll) =>
      forcePoll ||
      _lastPollAt == null ||
      now().difference(_lastPollAt!) >=
          statusPollEvery - const Duration(seconds: 5);

  Future<void> createOp(PendingMySosEntry mine, {bool fresh = false}) async {
    final res = await sender().retryCreate(mine, fresh: fresh);
    if (!isMounted()) return;
    setCreateBackoff(res.retryAfter);
    if (isCancelled(mine.clientSosId)) {
      final srv = res.server;
      if (srv != null && srv.status == 'active') {
        await reResolve(mine.clientSosId, srv.id);
      }
      return;
    }
    switch (res.verdict) {
      case SosServerVerdict.ok:
        final server = res.server!;
        if (server.status == 'expired') {
          await ownerExpiredOp(mine.clientSosId);
        } else if (server.status == 'resolved' ||
            server.status == 'cancelled') {
          await serverResolvedOp(mine.clientSosId);
        } else if (server.status == 'active') {
          final cur = getState().active;
          if (cur != null && cur.clientSosId == mine.clientSosId) {
            onFailedByAirChanged(false);
            onServerActive(mine.clientSosId);
            _lastKeepaliveAt = now();
            setState(
              getState().copyWith(
                active: mergeServerIntoMySos(cur, server),
                failed: false,
              ),
            );
          }
        }
      case SosServerVerdict.forbidden:
        if (reissued.contains(mine.clientSosId)) {
          setState(getState().copyWith(failed: true));
        } else {
          await _reissueOp(mine);
        }
      case SosServerVerdict.gone:
      case SosServerVerdict.retry:
        break;
    }
  }

  Future<void> _reissueOp(PendingMySosEntry old) async {
    final result = await sender().reissue(
      old,
      isCancelled: isCancelled,
      onLocal: (local) {
        final id = local.clientSosId;
        if (!isMounted() || (id != null && isCancelled(id))) return;
        reissued.add(id ?? '');
        radioCoord.resetOnReissue();
        if (getState().active?.clientSosId == old.clientSosId) {
          setState(getState().copyWith(active: local));
        }
      },
      onBle: setBle,
    );
    if (!isMounted()) return;
    if (result == null) {
      setState(getState().copyWith(failed: true));
      return;
    }
    final cur = getState().active;
    if (cur != null && cur.clientSosId == result.clientSosId) {
      onApplySendResult(result);
    } else if (cur?.clientSosId == old.clientSosId) {
      setState(getState().copyWith(failed: true));
    }
  }

  Future<void> _pollOp(PendingMySosEntry mine) async {
    _lastPollAt = now();
    try {
      final status = await sender().serverStatusOf(mine);
      if (!isMounted() || isAborted()) return;
      switch (status) {
        case 'active':
          final cur = getState().active;
          if (cur != null &&
              cur.clientSosId == mine.clientSosId &&
              cur.status == 'expired') {
            onServerActive(mine.clientSosId);
            setState(
              getState().copyWith(active: cur.copyWith(status: 'active')),
            );
          }
        case 'expired':
          await ownerExpiredOp(mine.clientSosId);
        case 'resolved':
        case 'cancelled':
          await serverResolvedOp(mine.clientSosId);
        default:
          break;
      }
    } catch (e) {
      debugPrint('MySosController: status poll failed — $e');
    }
  }

  Future<void> _keepaliveOp(PendingMySosEntry mine) async {
    final serverId = mine.serverSosId;
    if (serverId == null || serverId.isEmpty) return;
    if (!isOnline()) return;
    final last = _lastKeepaliveAt;
    final t = now();
    final due =
        last == null ||
        t.isBefore(last) ||
        t.difference(last) >= keepaliveEvery;
    if (!due) return;
    final retryAt = _keepaliveRetryAt;
    if (retryAt != null &&
        t.isBefore(retryAt) &&
        retryAt.difference(t) <= keepaliveBackoffMax) {
      return;
    }
    final pkt = radioCoord.lastPacket;
    final p = (pkt != null && pkt.clientSosId == mine.clientSosId) ? pkt : null;
    final store = outbox();
    await store.refreshClock();
    final stamp = await store.nextPacketStamp(
      nowSec(),
      clientSosId: mine.clientSosId,
    );
    if (stamp == null || !isMounted() || isAborted()) return;
    final updated = await sender().pushPosition(
      serverSosId: serverId,
      sosClaimSecret: mine.sosClaimSecret,
      lat: p?.lat ?? mine.lat,
      lon: p?.lon ?? mine.lon,
      ele: p != null ? p.eleM.toDouble() : mine.ele,
      packetEpochSec: stamp,
    );
    if (!isMounted() || isAborted()) return;
    if (updated == null) {
      _keepaliveFailures++;
      final factor = 1 << math.min(_keepaliveFailures - 1, 10);
      final delay = Duration(
        milliseconds: math.min(
          keepaliveBackoffMin.inMilliseconds * factor,
          keepaliveBackoffMax.inMilliseconds,
        ),
      );
      _keepaliveRetryAt = now().add(delay);
      return;
    }
    _keepaliveFailures = 0;
    _keepaliveRetryAt = null;
    await applyPositionAnswer(mine.clientSosId, updated);
  }

  Future<void> applyPositionAnswer(String cid, SosAlertModel updated) async {
    if (isCancelled(cid)) return;
    switch (updated.status) {
      case 'active':
        _lastKeepaliveAt = now();
        if (_isExpiredState(cid) ||
            outbox().myPendingSos?.serverExpired == true) {
          onServerActive(cid);
        }
        final cur = getState().active;
        if (cur != null && cur.clientSosId == cid) {
          setState(
            getState().copyWith(active: mergeServerIntoMySos(cur, updated)),
          );
        }
      case 'expired':
        await ownerExpiredOp(cid);
      case 'resolved':
      case 'cancelled':
        await serverResolvedOp(cid);
      default:
        break;
    }
  }

  Future<void> publishCurrent() => radioCoord.publishCurrent();

  Future<void> reportPositionOp({
    required double lat,
    required double lon,
    double? ele,
    bool isStationary = false,
  }) => radioCoord.reportPositionOp(
    lat: lat,
    lon: lon,
    ele: ele,
    isStationary: isStationary,
  );
}
