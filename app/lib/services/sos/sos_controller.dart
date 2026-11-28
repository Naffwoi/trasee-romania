import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show debugPrint, visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_controller_radio.dart';
import 'package:hiiko/services/sos/sos_controller_sync.dart';
import 'package:hiiko/services/sos/sos_providers.dart';
import 'package:hiiko/services/sos/sos_radio.dart';
import 'package:hiiko/services/sos/sos_sender.dart';

export 'package:hiiko/services/sos/sos_providers.dart';

/// App-wide state of the phone's own SOS, so the banner and the cancel button
/// are visible on any screen and navigation shows the same alert.
final mySosProvider = NotifierProvider<MySosController, MySosState>(
  MySosController.new,
);

/// The ONE owner of the phone's own SOS.
///
/// Only this class reads or writes the my-SOS part of the outbox, calls the
/// server's create/resolve for it, runs the retry timer, decides the banner
/// and drives the Bluetooth advert. Navigation and the other screens call
/// [send] / [cancel], read [state] and forward what the server says through
/// [observeServerMine].
///
/// Two serial lanes: the PRIORITY lane (send, cancel) keeps a create ahead of
/// its cancel and never waits behind background work; the BACKGROUND lane
/// (retry tick, poll, restore, observation, expiry, position, radio change)
/// starts an operation only while no priority operation is running, and an
/// operation already running is told to stop at its next checkpoint (between
/// network calls) when a priority operation arrives.
class MySosController extends Notifier<MySosState> {
  MySosController();

  static const Duration retryEvery = MySosSyncCoordinator.retryEvery;
  static const Duration statusPollEvery = MySosSyncCoordinator.statusPollEvery;
  static const Duration keepaliveEvery = MySosSyncCoordinator.keepaliveEvery;
  static const Duration keepaliveBackoffMin =
      MySosSyncCoordinator.keepaliveBackoffMin;
  static const Duration keepaliveBackoffMax =
      MySosSyncCoordinator.keepaliveBackoffMax;
  static const Duration bleKeepaliveEvery =
      MySosSyncCoordinator.bleKeepaliveEvery;
  static const Duration bleTimerEvery = MySosSyncCoordinator.bleTimerEvery;

  Future<void> _bgTail = Future<void>.value();
  Future<void> _prioTail = Future<void>.value();
  int _prioActive = 0;
  Completer<void>? _prioIdle;

  /// Bumped whenever a priority operation arrives; the running background
  /// operation compares it with the value it started under ([_opEpoch]).
  int _bgEpoch = 0;
  int _opEpoch = 0;
  bool _tickAborted = false;
  Future<void>? _readyFuture;
  Future<SosSendResult>? _sendFuture;
  Future<void>? _tickFuture;

  /// Ids cancelled in this session, known synchronously (the persisted set in
  /// the outbox is written inside the queue).
  final Set<String> _cancelled = <String>{};
  final Set<String> _bleAckResponderIds = <String>{};

  /// A cancel arrived while a send was running; [_cancelBeforeId] when the
  /// alert had no id yet (only the "sending" card was up).
  bool _sendCancelled = false;
  bool _cancelBeforeId = false;

  /// The failure card was raised because nothing broadcasts and the server
  /// does not have the alert (so a restored radio may lower it again).
  bool _failedByAir = false;

  late final MySosSyncCoordinator _sync = MySosSyncCoordinator(
    outbox: () => _outbox,
    sender: () => _sender,
    radio: () => _radio,
    isMounted: () => ref.mounted,
    isOnline: () => ref.read(onlineStatusProvider),
    getState: () => state,
    setState: (next) => state = next,
    now: _now,
    nowSec: _nowSec,
    isAborted: () => _aborted,
    isCancelled: _cancelled.contains,
    setBle: _setBle,
    onFailedByAirChanged: (v) => _failedByAir = v,
    onBleAckRespondersCleared: _bleAckResponderIds.clear,
    onTriggerRetryTick: retryTick,
    onRerunTickIfAborted: _rerunTickIfAborted,
    onApplySendResult: _applySendResult,
  );

  DateTime _now() => ref.read(sosClockProvider)().toUtc();
  int _nowSec() {
    // A jump of the wall clock is applied to the stored timestamps before
    // anything new is stamped with it.
    _outbox.checkClock();
    return _now().millisecondsSinceEpoch ~/ 1000;
  }

  SosOutboxAndRelayStore get _outbox => ref.read(sosOutboxProvider);
  SosSender get _sender => ref.read(sosSenderProvider);
  SosRadio get _radio => ref.read(sosRadioProvider);

  @override
  MySosState build() {
    ref.onDispose(_sync.cancelTimers);
    _watchAir();
    ref.listen<bool>(onlineStatusProvider, (prev, next) {
      if (next && prev == false) unawaited(retryTick());
    });
    _readyFuture = _enqueue(_restoreOp);
    return const MySosState();
  }

  void _watchAir() {
    try {
      final radio = ref.read(sosRadioProvider);
      radio.watchAir();
      final sub = radio.airState.listen(_onAirState);
      ref.onDispose(sub.cancel);
    } catch (e) {
      debugPrint('MySosController: air state unavailable — $e');
    }
  }

  /// The Bluetooth adapter turned off / the advertiser failed (`false`), or the
  /// adapter came back (`true`: advertise the alert again).
  void _onAirState(bool ok) {
    if (!ref.mounted) return;
    final cid = state.active?.clientSosId;
    if (cid == null) return;
    if (!ok) {
      _setBle(cid, false);
    } else {
      unawaited(radioChanged());
    }
  }

  /// Records whether the alert [cid] is really on the air. Without Bluetooth
  /// and without the server having the alert, nothing reaches anybody: the
  /// failure card says so.
  void _setBle(String cid, bool on) {
    if (!ref.mounted || _cancelled.contains(cid)) return;
    final cur = state.active;
    if (cur == null || cur.clientSosId != cid) return;
    final unconfirmed = cur.id.startsWith('local-') && !cur.bleServerConfirmed;
    var failed = state.failed;
    if (!on && unconfirmed && !state.submitting) {
      failed = true;
      _failedByAir = true;
    } else if (_failedByAir && (on || !unconfirmed)) {
      failed = false;
      _failedByAir = false;
    }
    state = state.copyWith(
      active: cur.copyWith(viaBluetooth: on),
      failed: failed,
    );
  }

  /// The app came back to the foreground: the wall clock may have been set or
  /// corrected meanwhile. The tick checks it first, then retries what is owed.
  Future<void> onAppResumed() => retryTick();

  /// Completes when the restore of a persisted alert has finished.
  Future<void> get ready => _readyFuture ?? Future<void>.value();

  /// Background lane.
  Future<T> _enqueue<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _bgTail = _bgTail.then((_) async {
      while (_prioActive > 0) {
        await (_prioIdle ??= Completer<void>()).future;
      }
      _opEpoch = _bgEpoch;
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Priority lane (send, cancel): jumps ahead of queued background work.
  Future<T> _enqueuePrio<T>(Future<T> Function() op) {
    final completer = Completer<T>();
    _prioActive++;
    _bgEpoch++;
    _prioTail = _prioTail.then((_) async {
      try {
        completer.complete(await op());
      } catch (e, st) {
        completer.completeError(e, st);
      } finally {
        _prioActive--;
        if (_prioActive == 0) {
          _prioIdle?.complete();
          _prioIdle = null;
          _rerunTickIfAborted();
        }
      }
    });
    return completer.future;
  }

  /// A background operation should stop at its next checkpoint.
  bool get _aborted => _opEpoch != _bgEpoch;

  void _rerunTickIfAborted() {
    if (!_tickAborted || !ref.mounted || _prioActive > 0) return;
    _tickAborted = false;
    unawaited(retryTick());
  }

  // --------------------------------------------------------------- restore

  Future<void> _restoreOp() async {
    try {
      if (!ref.mounted) return;
      await _outbox.ensureLoaded();
      if (!ref.mounted) return;
      final mine = _outbox.myPendingSos;
      if (mine != null && mine.isActive && state.active == null) {
        // An expired slot comes back as expired (never as a plain active
        // alert) and a resend tapped before the app died is still wanted.
        _sync.resendWanted = mine.serverExpired && mine.resendWanted;
        state = state.copyWith(
          active: sosModelFromOutboxSlot(
            mine,
            status: mine.serverExpired ? 'expired' : null,
          ),
          resendPending: _sync.resendWanted,
        );
        // A create the server refused for good (403) before the restart is not
        // "retrying automatically": show the failure card, a new send is free.
        final rejected =
            !mine.needsServerCreateOrClaim && mine.serverSosId == null;
        if (rejected) state = state.copyWith(failed: true);
        await _sync.publishCurrent();
      }
      _sync.armTimers();
    } catch (e) {
      if (ref.mounted) debugPrint('MySosController: restore skipped — $e');
    }
  }

  // ------------------------------------------------------------------ send

  /// Sends [request]. A second call while one is running shares its result; a
  /// call while a server-confirmed alert is active does not create another
  /// incident (the UI shows the active banner instead of the send dialog).
  /// Never throws: any error ends in the failure card and `submitting == false`.
  Future<SosSendResult> send(SosSendRequest request) {
    final running = _sendFuture;
    // A send that was cancelled is no reason to swallow a new one.
    if (running != null && !_sendCancelled) return running;
    final already = _alreadySynced();
    if (already != null) return Future<SosSendResult>.value(already);
    state = state.copyWith(submitting: true, failed: false);
    _failedByAir = false;
    late final Future<SosSendResult> future;
    future = _enqueuePrio(() => _sendOp(request)).whenComplete(() {
      if (identical(_sendFuture, future)) _sendFuture = null;
    });
    _sendFuture = future;
    return future;
  }

  SosSendResult? _alreadySynced() {
    final cur = state.active;
    if (cur != null &&
        !cur.id.startsWith('local-') &&
        (cur.clientSosId ?? '').isNotEmpty) {
      return SosSendResult(
        outcome: SosSendOutcome.synced,
        sos: cur,
        clientSosId: cur.clientSosId!,
      );
    }
    return null;
  }

  Future<SosSendResult> _sendOp(SosSendRequest request) async {
    _sendCancelled = false;
    _cancelBeforeId = false;
    String? firstId;
    try {
      await _outbox.refreshClock();
      final already = _alreadySynced();
      if (already != null) {
        if (ref.mounted) state = state.copyWith(submitting: false);
        return already;
      }
      final result = await _sender.send(
        request,
        isCancelled: _cancelled.contains,
        onLocal: (local) {
          final id = local.clientSosId;
          if (!ref.mounted || (id != null && _cancelled.contains(id))) return;
          state = state.copyWith(active: local);
          // A second id inside one send means the first was dropped (refused
          // or stale): the new one is the one fresh attempt.
          if (id != null) {
            if (firstId != null && firstId != id) _sync.reissued.add(id);
            firstId ??= id;
          }
          if (_cancelBeforeId) {
            // Cancelled while only the "sending" card was up: now that the id
            // exists, cancel it (Bluetooth cancel + no server create).
            _cancelBeforeId = false;
            unawaited(cancel());
          }
        },
        onBle: (cid, on) => _setBle(cid, on),
      );
      if (ref.mounted) {
        _sync.setCreateBackoff(_sender.lastCreateBackoff);
        _applySendResult(result);
      }
      return result;
    } catch (e) {
      debugPrint('MySosController: send failed — $e');
      if (ref.mounted) state = state.copyWith(submitting: false, failed: true);
      return SosSendResult(
        outcome: SosSendOutcome.failed,
        sos: SosAlertModel(
          id: 'local-',
          lat: request.hasLocation ? request.lat! : 0.0,
          lon: request.hasLocation ? request.lon! : 0.0,
          isMine: true,
          locationAgeSec: request.locationAgeSec,
        ),
        clientSosId: '',
      );
    } finally {
      _sendCancelled = false;
      _cancelBeforeId = false;
      if (ref.mounted) _sync.armTimers();
    }
  }

  void _applySendResult(SosSendResult result) {
    if (_cancelled.contains(result.clientSosId)) {
      // The person cancelled while the create was on the wire: the queued
      // cancel resolves it right after this; do not bring the banner back.
      state = state.copyWith(submitting: false);
      return;
    }
    if (result.serverExpired) {
      unawaited(_sync.ownerExpiredOp(result.clientSosId));
      return;
    }
    final failed =
        result.outcome == SosSendOutcome.failed ||
        result.outcome == SosSendOutcome.rejected;
    if (!failed) _failedByAir = false;
    state = state.copyWith(
      active: result.sos,
      submitting: false,
      failed: failed,
    );
  }

  /// Marks a send that could not even start (no position at all).
  void reportFailure() {
    state = state.copyWith(failed: true, submitting: false);
  }

  void dismissFailure() {
    if (state.failed) state = state.copyWith(failed: false);
  }

  // ---------------------------------------------------------------- cancel

  /// Cancels the phone's own alert. The UI clears at once (works offline); the
  /// Bluetooth cancel packet and the server resolve follow inside the queue,
  /// after any create that is still on the wire. A resolve the server has not
  /// acknowledged stays in the outbox and is retried, also after a restart.
  Future<void> cancel() {
    final sos = state.active;
    if (sos == null) {
      if (_sendFuture != null) {
        // Only the "sending" card is up: remember the cancel; it is applied as
        // soon as the alert has an id, before anything is created.
        _sendCancelled = true;
        _cancelBeforeId = true;
        state = state.copyWith(submitting: false, failed: false);
      }
      return Future<void>.value();
    }
    if (_sendFuture != null) _sendCancelled = true;
    final cid = sos.clientSosId;
    if (cid != null && cid.isNotEmpty) {
      _cancelled.add(cid);
      // Durable at once, before anything can wait: if the app dies right now
      // the alert does not come back and the server is still owed the resolve.
      try {
        _outbox.recordCancelSync(clientSosId: cid, resolvedEpochSec: _nowSec());
      } catch (e) {
        debugPrint('MySosController: sync cancel write failed — $e');
      }
      // The advert stops now too, not after a create that may be on the wire.
      final secret = sos.localClaimSecret;
      if (secret != null && secret.isNotEmpty) {
        unawaited(_sync.broadcastResolvedPacket(cid, _nowSec(), secret));
      }
    }
    _bleAckResponderIds.clear();
    _failedByAir = false;
    _sync.clearOnCancel();
    state = state.copyWith(
      clearActive: true,
      failed: false,
      submitting: false,
      resendPending: false,
    );
    return _enqueuePrio(() => _cancelOp(sos))
        .then((resolve) async {
          // The network call runs outside the lane: a send after a cancel never
          // waits for a slow resolve.
          if (resolve != null) await _sync.sendPendingResolve(resolve);
        })
        .whenComplete(() {
          if (ref.mounted) _sync.armTimers();
        });
  }

  /// Local part of the cancel (inside the priority lane). Returns the resolve
  /// the server is owed.
  Future<PendingSosResolve?> _cancelOp(SosAlertModel sos) async {
    try {
      if (!ref.mounted) return null;
      await _outbox.ensureLoaded();
      final slot = _outbox.myPendingSos;
      final cid = sos.clientSosId ?? slot?.clientSosId;
      if (cid == null || cid.isEmpty) {
        debugPrint('MySosController: cancel without a client id');
        return null;
      }
      _cancelled.add(cid);
      var resolve = await _outbox.moveMySosToPendingResolve(
        clientSosId: cid,
        resolvedEpochSec: _nowSec(),
      );
      if (resolve == null) {
        // The slot is already gone (pruned): the credentials are derivable.
        resolve = await _sync.resolveFromDerived(cid, sos.id);
        if (resolve != null) await _outbox.addPendingResolve(resolve);
      }
      if (resolve == null) {
        await _sync.stopRadio(cid);
        return null;
      }
      unawaited(
        _sync.broadcastResolvedPacket(
          resolve.clientSosId,
          resolve.resolvedEpochSec,
          resolve.sosClaimSecret,
        ),
      );
      return resolve;
    } catch (e) {
      debugPrint('MySosController: cancel failed — $e');
      return null;
    }
  }

  // ----------------------------------------------------- server observations

  /// The server's word about the phone's own alert, from the live summary, the
  /// live stream, a send answer or the poll.
  Future<void> observeServerMine({
    String? clientSosId,
    String? status,
    SosAlertModel? server,
  }) => _enqueue(() => _sync.observeOp(clientSosId, status, server));

  /// Re-activates an alert the server let expire.
  Future<void> resend() {
    if (!state.serverExpired) return Future<void>.value();
    // Wanted from this very tap on, written to disk now: an app kill while the
    // phone is offline must not lose it.
    _sync.setResendWanted(true);
    return _enqueue(_sync.resendOp);
  }

  /// One pass of the retry loop.
  Future<void> retryTick({bool forcePoll = false}) {
    final running = _tickFuture;
    if (running != null) return running;
    late final Future<void> future;
    future = _enqueue(
      () => _sync.tickOp(
        forcePoll,
        onAbortedTick: () {
          _tickAborted = true;
          _tickFuture = null;
        },
      ),
    ).whenComplete(() {
      if (identical(_tickFuture, future)) _tickFuture = null;
    });
    _tickFuture = future;
    return future;
  }

  /// The radio owner changed (navigation mounted or closed): advertise the
  /// current alert through the new one.
  Future<void> radioChanged() => _enqueue(() async {
    if (!ref.mounted) return;
    await _outbox.ensureLoaded();
    await _sync.publishCurrent();
  });

  /// A new position of the phone while its alert is active: refreshes the
  /// Bluetooth advert and, when the server knows the alert, its position.
  Future<void> reportPosition({
    required double lat,
    required double lon,
    double? ele,
    bool isStationary = false,
  }) => _enqueue(
    () => _sync.reportPositionOp(
      lat: lat,
      lon: lon,
      ele: ele,
      isStationary: isStationary,
    ),
  );

  /// A responder's acknowledgement heard over Bluetooth (or relayed to the
  /// server by a mule) for the phone's own alert.
  void applyBleAck(BleSosAckPacket pkt) {
    final mine = state.active;
    if (mine == null || mine.clientSosId != pkt.clientSosId) return;
    if (pkt.cancelled) {
      _bleAckResponderIds.remove(pkt.responderIdHex);
    } else if (pkt.comingToHelp) {
      _bleAckResponderIds.add(pkt.responderIdHex);
    }
    final curEta = mine.bleNearestEtaMin;
    final pktEta = pkt.etaMin;
    final int? nextEta = switch ((curEta, pktEta)) {
      (final int a, final int b) => math.min(a, b),
      (final int a, null) => a,
      (null, final int b) => b,
      (null, null) => null,
    };
    final curDist = mine.bleNearestDistanceM;
    final pktDist = pkt.distM?.toDouble();
    final double? nextDist = switch ((curDist, pktDist)) {
      (final double a, final double b) => math.min(a, b),
      (final double a, null) => a,
      (null, final double b) => b,
      (null, null) => null,
    };
    state = state.copyWith(
      active: mine.copyWith(
        bleAckCount: _bleAckResponderIds.length,
        bleServerConfirmed: mine.bleServerConfirmed || pkt.uploadedToServer,
        bleNearestEtaMin: nextEta,
        bleNearestDistanceM: nextDist,
      ),
    );
  }

  @visibleForTesting
  Timer? get debugRetryTimer => _sync.retryTimer;

  /// Test seam: shows [sos] as the active alert without sending anything.
  @visibleForTesting
  void debugSetActive(SosAlertModel? sos) {
    state = sos == null
        ? state.copyWith(clearActive: true)
        : state.copyWith(active: sos);
  }
}
