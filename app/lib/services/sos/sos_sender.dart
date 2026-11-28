import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart' show DioException;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/sos_send_models.dart';
import 'package:hiiko/services/trail_live_service.dart';

export 'package:hiiko/services/sos/sos_send_models.dart';

/// The one SOS send pipeline shared by the map, the trail page and the
/// navigation screen: mint (or reuse) the claim credentials, persist the
/// outbox entry, start the Bluetooth broadcast, then register with the server.
///
/// Everything is injected so each screen can hand over its own radio engine
/// and so the pipeline is testable without plugins.
class SosSender {
  SosSender({
    required this.outbox,
    required this.liveService,
    required this.deviceToken,
    required this.publishBle,
    this.stopBle,
    this.bleWait = const Duration(seconds: 8),
    this.requestTimeout = const Duration(seconds: 20),
    int Function()? nowEpochSec,
  }) : _nowEpochSec =
           nowEpochSec ??
           (() => DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000);

  final SosOutboxAndRelayStore outbox;
  final TrailLiveService? Function() liveService;
  final Future<String> Function() deviceToken;

  /// Starts the emergency Bluetooth broadcast. Returns whether the radio is
  /// actually broadcasting (supported platform, permission granted, adapter on
  /// and the native advertiser started).
  final Future<bool> Function(BleSosAlertPacket packet) publishBle;

  /// Takes the advert of [clientSosId] off the air (an id the server refused).
  final Future<void> Function(String clientSosId)? stopBle;

  /// How long a failed server call waits for the Bluetooth result before
  /// declaring the whole send failed.
  final Duration bleWait;

  /// Upper bound for every server call of the pipeline. The shared HTTP client
  /// has no receive timeout, so a stalled connection would otherwise hang the
  /// SOS forever instead of falling back to Bluetooth + retry.
  final Duration requestTimeout;
  final int Function() _nowEpochSec;

  // Monotonic clocks of the alerts created by this process: immune to the phone
  // clock being corrected (NTP / manual) while the SOS is running.
  final Map<String, Stopwatch> _watches = <String, Stopwatch>{};

  /// Age of the owner alert [clientSosId] created at [createdEpochSec], measured
  /// on this phone only. Never compares the phone's clock with the server's.
  /// The smaller of the monotonic and the wall-clock age: a clock jump forward
  /// can not make a fresh SOS look old; after a restart only the wall clock is
  /// known.
  int ownerAgeSec(String clientSosId, int createdEpochSec) {
    final wall = math.max(0, _nowEpochSec() - createdEpochSec);
    final watch = _watches[clientSosId];
    if (watch == null) return wall;
    return math.min(wall, watch.elapsed.inSeconds);
  }

  /// The Bluetooth packet that represents [entry].
  static BleSosAlertPacket blePacketFor(
    PendingMySosEntry entry, {
    bool isStationary = false,
  }) {
    final hasLoc = entry.hasLocation && !(entry.lat == 0.0 && entry.lon == 0.0);
    return BleSosAlertPacket(
      clientSosId: entry.clientSosId,
      sosClaimHash: entry.sosClaimHash,
      reason: entry.reason,
      isStationary: isStationary,
      hasLocation: hasLoc,
      lat: hasLoc ? entry.lat : 0.0,
      lon: hasLoc ? entry.lon : 0.0,
      eleM: hasLoc ? entry.ele.round() : 0,
      createdEpochSec: entry.packetStampEpochSec,
      shortMsg: BleSosAlertPacket.composeShortMsg(
        requesterName: entry.requesterName,
        message: entry.message,
      ),
    );
  }

  /// The server answered 404/410: it does not hold the alert (any more).
  static bool isServerGone(Object e) =>
      e is DioException &&
      (e.response?.statusCode == 404 || e.response?.statusCode == 410);

  /// The server answered 403: it refuses this alert for good.
  static bool isForbidden(Object e) =>
      e is DioException && e.response?.statusCode == 403;

  /// Longest wait a 429 may impose on the create retry.
  static const Duration maxCreateBackoff = Duration(minutes: 5);

  /// Wait before the next create attempt when [e] is a 429: its `Retry-After`
  /// (seconds), 60 s without one, never more than [maxCreateBackoff]. Null for
  /// any other error.
  static Duration? createBackoffFor(Object e) {
    if (e is! DioException || e.response?.statusCode != 429) return null;
    final secs = int.tryParse(
      (e.response?.headers.value('retry-after') ?? '').trim(),
    );
    final wait = Duration(seconds: secs != null && secs >= 0 ? secs : 60);
    return wait > maxCreateBackoff ? maxCreateBackoff : wait;
  }

  /// The 429 wait of the last create attempt of [send] / [reissue]; null when
  /// it was not a 429. The controller reads it to hold the 30 s retry back.
  Duration? lastCreateBackoff;

  static SosServerVerdict verdictFor(Object e) {
    if (isServerGone(e)) return SosServerVerdict.gone;
    if (isForbidden(e)) return SosServerVerdict.forbidden;
    return SosServerVerdict.retry;
  }

  /// Sends [request]. [onLocal] runs as soon as the local alert exists (before
  /// any network wait) so the UI can show the banner immediately.
  ///
  /// An unsent alert that is still pending keeps its `clientSosId` (a double
  /// tap or a resend can never register two incidents). When the server says
  /// the alert behind that id is no longer active (rescuers resolved it; the
  /// server dedupes by id for 6 h and hands the old record back), the stale
  /// entry is dropped and the alert is sent once more with fresh credentials.
  ///
  /// [isCancelled] says whether the person already cancelled an id: a cancelled
  /// alert is never created on the server, and when the first attempt turns out
  /// stale while its id was cancelled, no fresh alert is created either.
  Future<SosSendResult> send(
    SosSendRequest request, {
    void Function(SosAlertModel local)? onLocal,
    bool Function(String clientSosId)? isCancelled,
    void Function(String clientSosId, bool on)? onBle,
  }) async {
    await outbox.ensureLoaded();
    final token = await deviceToken();
    final staleIds = <String>[];
    final first = await _sendOnce(
      request,
      token,
      onLocal,
      isCancelled,
      onBle,
      staleIds,
      allowReuse: true,
      retryOnStale: true,
      retryOnForbidden: true,
    );
    if (first != null) return first;
    final staleId = staleIds.isEmpty ? null : staleIds.first;
    if (staleId != null && (isCancelled?.call(staleId) ?? false)) {
      // Cancelled while the stale alert was being checked: do not bring a new
      // alert to life.
      return SosSendResult(
        outcome: SosSendOutcome.failed,
        sos: SosAlertModel(
          id: 'local-$staleId',
          clientSosId: staleId,
          lat: request.hasLocation ? request.lat! : 0.0,
          lon: request.hasLocation ? request.lon! : 0.0,
          isMine: true,
          locationAgeSec: request.locationAgeSec,
        ),
        clientSosId: staleId,
      );
    }
    final second = await _sendOnce(
      request,
      token,
      onLocal,
      isCancelled,
      onBle,
      staleIds,
      allowReuse: false,
      retryOnStale: false,
    );
    return second!;
  }

  Future<bool> _bleResult(Future<bool> bleFuture) async {
    try {
      return await bleFuture.timeout(bleWait, onTimeout: () => false);
    } catch (_) {
      return false;
    }
  }

  /// Returns null only when [retryOnStale] and the server reported the reused
  /// alert as no longer active (the outbox entry is already cleared then).
  Future<SosSendResult?> _sendOnce(
    SosSendRequest request,
    String token,
    void Function(SosAlertModel local)? onLocal,
    bool Function(String clientSosId)? isCancelled,
    void Function(String clientSosId, bool on)? onBle,
    List<String> staleIds, {
    required bool allowReuse,
    required bool retryOnStale,
    bool retryOnForbidden = false,
  }) async {
    final existing = outbox.myPendingSos;
    SosOriginCredentials? creds;
    if (allowReuse &&
        existing != null &&
        existing.isActive &&
        !existing.needsServerResolve) {
      try {
        final derived = SosOriginCredentials.derive(
          deviceToken: token,
          clientSosId: existing.clientSosId,
        );
        if (derived.sosClaimSecret == existing.sosClaimSecret) {
          creds = derived;
        }
      } catch (_) {
        creds = null;
      }
    }
    creds ??= SosOriginCredentials.mint(token);
    final reuse = existing != null && existing.clientSosId == creds.clientSosId;

    final nowEpochSec = reuse ? existing.createdEpochSec : _nowEpochSec();
    // The first attempt carries no age; a re-send of a pending alert does.
    final ageSec = reuse ? ownerAgeSec(creds.clientSosId, nowEpochSec) : 0;
    _watches.putIfAbsent(creds.clientSosId, Stopwatch.new).start();
    final createdAt = DateTime.fromMillisecondsSinceEpoch(
      nowEpochSec * 1000,
      isUtc: true,
    );

    final hasLocation = request.hasLocation;
    final wireLat = hasLocation ? request.lat! : 0.0;
    final wireLon = hasLocation ? request.lon! : 0.0;
    final wireEle = hasLocation ? request.ele : 0.0;

    var local = SosAlertModel(
      id: reuse && (existing.serverSosId ?? '').isNotEmpty
          ? existing.serverSosId!
          : 'local-${creds.clientSosId}',
      clientSosId: creds.clientSosId,
      trailId: request.trailId,
      status: 'active',
      reason: request.reason,
      message: request.message,
      requesterName: request.requesterName,
      lat: wireLat,
      lon: wireLon,
      ele: wireEle,
      isMine: true,
      // Nothing is on the air yet: Bluetooth is claimed only after the radio
      // confirms it (see [onBle]).
      viaBluetooth: false,
      bleServerConfirmed: reuse && (existing.serverSosId ?? '').isNotEmpty,
      localClaimSecret: creds.sosClaimSecret,
      createdAt: createdAt,
      locationAgeSec: request.locationAgeSec,
    );
    onLocal?.call(local);

    final sosId = creds.clientSosId;
    final bleFuture =
        publishBle(
              BleSosAlertPacket(
                clientSosId: creds.clientSosId,
                sosClaimHash: creds.sosClaimHash,
                reason: request.reason,
                isStationary: request.isStationary,
                hasLocation: hasLocation,
                lat: wireLat,
                lon: wireLon,
                eleM: wireEle.round(),
                // Stamps only grow: a re-send never goes out older than a
                // packet this phone already sent.
                createdEpochSec: reuse
                    ? existing.packetStampEpochSec
                    : nowEpochSec,
                shortMsg: BleSosAlertPacket.composeShortMsg(
                  requesterName: request.requesterName,
                  message: request.message,
                ),
              ),
            )
            .catchError((Object e) {
              debugPrint('SosSender: BLE broadcast failed — $e');
              return false;
            })
            .then((on) {
              onBle?.call(sosId, on);
              return on;
            });

    if (isCancelled?.call(creds.clientSosId) ?? false) {
      // Cancelled before anything was stored: no slot, no create. (The cancel
      // queues the server resolve from the derivable credentials.)
      return SosSendResult(
        outcome: SosSendOutcome.failed,
        sos: local,
        clientSosId: creds.clientSosId,
      );
    }

    // The advert is already starting; now the entry must be durable.
    await outbox.setMyPendingSos(
      PendingMySosEntry(
        clientSosId: creds.clientSosId,
        sosClaimSecret: creds.sosClaimSecret,
        sosClaimHash: creds.sosClaimHash,
        serverSosId: reuse ? existing.serverSosId : null,
        trailId: request.trailId,
        status: 'active',
        reason: request.reason,
        message: request.message,
        requesterName: request.requesterName,
        lat: wireLat,
        lon: wireLon,
        ele: wireEle,
        hasLocation: hasLocation,
        locationAgeSec: request.locationAgeSec,
        createdEpochSec: nowEpochSec,
        lastPacketEpochSec: reuse ? existing.packetStampEpochSec : nowEpochSec,
        // A restored alert the server rejected (403) is sent again when the
        // person sends again.
        needsServerCreateOrClaim: reuse && existing.serverSosId != null
            ? existing.needsServerCreateOrClaim
            : true,
      ),
    );

    if (isCancelled?.call(creds.clientSosId) ?? false) {
      // Cancelled before the create left the phone: never register it.
      return SosSendResult(
        outcome: SosSendOutcome.failed,
        sos: local,
        clientSosId: creds.clientSosId,
      );
    }

    final service = liveService();
    lastCreateBackoff = null;
    if (service != null && service.isConfigured) {
      try {
        // The owner's stamp only grows, the same one the next Bluetooth packet
        // is measured against (the server keeps the newest it has seen).
        final stamp =
            await outbox.nextPacketStamp(
              _nowEpochSec(),
              clientSosId: creds.clientSosId,
            ) ??
            nowEpochSec;
        final server = await service
            .triggerSos(
              trailId: request.trailId,
              reason: request.reason,
              message: request.message,
              requesterName: request.requesterName,
              lat: hasLocation ? wireLat : null,
              lon: hasLocation ? wireLon : null,
              ele: wireEle,
              clientSosId: creds.clientSosId,
              sosClaimSecret: creds.sosClaimSecret,
              packetEpochSec: stamp,
              packetAgeSec: ageSec > 0 ? ageSec : null,
              locationAgeSec: request.locationAgeSec,
            )
            .timeout(requestTimeout);
        if (server.status == 'expired') {
          // `expired` is never a rescue: the slot stays and the advert keeps
          // running; the caller shows "SOS expired on the server" with a
          // "Resend SOS" action (same id and claim, fresh age).
          final bleOn = await _bleResult(bleFuture);
          return SosSendResult(
            outcome: SosSendOutcome.failed,
            sos: local.copyWith(status: 'expired', viaBluetooth: bleOn),
            clientSosId: creds.clientSosId,
            serverExpired: true,
          );
        }
        if (server.status != 'active') {
          // The server handed back an already resolved/cancelled record for
          // this id (6 h dedupe). Never report that as a live alert.
          await outbox.clearMyPendingSos(clientSosId: creds.clientSosId);
          if (retryOnStale) {
            staleIds.add(creds.clientSosId);
            return null;
          }
        } else {
          await outbox.markMySosSyncedOnline(
            clientSosId: creds.clientSosId,
            serverSosId: server.id,
          );
          final bleOn = await _bleResult(bleFuture);
          local = mergeServerIntoMySos(
            local,
            server,
          ).copyWith(viaBluetooth: bleOn);
          return SosSendResult(
            outcome: SosSendOutcome.synced,
            sos: local,
            clientSosId: creds.clientSosId,
          );
        }
      } catch (e) {
        debugPrint('SosSender: triggerSos failed — $e');
        lastCreateBackoff = createBackoffFor(e);
        if (isForbidden(e) && retryOnForbidden) {
          // Someone who heard the id over Bluetooth registered it first with
          // their own secret: this id is lost. Drop it; the caller sends once
          // more under fresh credentials (new id, new secret).
          await outbox.clearMyPendingSos(clientSosId: creds.clientSosId);
          staleIds.add(creds.clientSosId);
          // The dead id's radio start must settle (it may be waiting on a
          // permission prompt) before the fresh id is published, and the dead
          // id must not stay on the air.
          await _bleResult(bleFuture);
          await _dropAdvert(creds.clientSosId);
          return null;
        }
        if (isForbidden(e)) {
          await outbox.markMySosCreateRejected(clientSosId: creds.clientSosId);
          final bleOn = await _bleResult(bleFuture);
          return SosSendResult(
            outcome: SosSendOutcome.rejected,
            sos: local.copyWith(viaBluetooth: bleOn),
            clientSosId: creds.clientSosId,
          );
        }
      }
    }

    final bleOk = await _bleResult(bleFuture);
    return SosSendResult(
      outcome: bleOk ? SosSendOutcome.bluetoothOnly : SosSendOutcome.failed,
      // Do not claim a Bluetooth broadcast that is not running.
      sos: local.copyWith(viaBluetooth: bleOk),
      clientSosId: creds.clientSosId,
    );
  }

  Future<void> _dropAdvert(String clientSosId) async {
    try {
      await stopBle?.call(clientSosId);
    } catch (e) {
      debugPrint('SosSender: stopping the BLE advert failed — $e');
    }
  }

  /// A create for [mine] answered 403 (its id was claimed by somebody else):
  /// sends the same alert ONCE under fresh credentials (new id and secret),
  /// advertising the new id over Bluetooth. A 403 for the fresh one too ends in
  /// `rejected` (failure card). Never throws; null when it could not start.
  Future<SosSendResult?> reissue(
    PendingMySosEntry mine, {
    void Function(SosAlertModel local)? onLocal,
    bool Function(String clientSosId)? isCancelled,
    void Function(String clientSosId, bool on)? onBle,
  }) async {
    try {
      await outbox.ensureLoaded();
      final token = await deviceToken();
      return await _sendOnce(
        SosSendRequest(
          reason: mine.reason,
          message: mine.message,
          requesterName: mine.requesterName,
          lat: mine.hasLocation ? mine.lat : null,
          lon: mine.hasLocation ? mine.lon : null,
          ele: mine.ele,
          trailId: mine.trailId,
          locationAgeSec: mine.locationAgeSec,
        ),
        token,
        onLocal,
        isCancelled,
        onBle,
        <String>[],
        allowReuse: false,
        retryOnStale: false,
      );
    } catch (e) {
      debugPrint('SosSender: fresh-credential resend failed — $e');
      return null;
    }
  }

  /// Re-sends the create/claim of the phone's own alert in [mine]. Returns the
  /// server alert on success (its `status` is `active` for a live alert, or
  /// something else when the server reports it already resolved; the slot is
  /// then cleared and the caller must drop the alert), together with the
  /// verdict. Never throws.
  ///
  /// [fresh] is the person's "Resend SOS" of an alert the server let expire:
  /// same id and claim, a packet stamp of now and no age, so the server takes
  /// it as a brand-new send of the owner and re-activates it.
  Future<
    ({SosAlertModel? server, SosServerVerdict verdict, Duration? retryAfter})
  >
  retryCreate(PendingMySosEntry mine, {bool fresh = false}) async {
    final service = liveService();
    if (service == null || !service.isConfigured) {
      return (server: null, verdict: SosServerVerdict.retry, retryAfter: null);
    }
    try {
      final stamp =
          await outbox.nextPacketStamp(
            _nowEpochSec(),
            clientSosId: mine.clientSosId,
          ) ??
          (fresh ? _nowEpochSec() : mine.createdEpochSec);
      final claimed = await service
          .triggerSos(
            trailId: mine.trailId,
            reason: mine.reason,
            message: mine.message,
            requesterName: mine.requesterName,
            lat: mine.hasLocation ? mine.lat : null,
            lon: mine.hasLocation ? mine.lon : null,
            ele: mine.ele,
            clientSosId: mine.clientSosId,
            sosClaimSecret: mine.sosClaimSecret,
            packetEpochSec: stamp,
            packetAgeSec: fresh
                ? null
                : ownerAgeSec(mine.clientSosId, mine.createdEpochSec),
            locationAgeSec: mine.locationAgeSec,
          )
          .timeout(requestTimeout);
      if (claimed.status == 'resolved' || claimed.status == 'cancelled') {
        await outbox.clearMyPendingSos(clientSosId: mine.clientSosId);
      } else if (claimed.status == 'active') {
        await outbox.markMySosSyncedOnline(
          clientSosId: mine.clientSosId,
          serverSosId: claimed.id,
        );
      }
      return (server: claimed, verdict: SosServerVerdict.ok, retryAfter: null);
    } catch (e) {
      debugPrint('SosSender: claim still pending — $e');
      final v = verdictFor(e);
      if (v == SosServerVerdict.forbidden) {
        await outbox.markMySosCreateRejected(clientSosId: mine.clientSosId);
      }
      return (server: null, verdict: v, retryAfter: createBackoffFor(e));
    }
  }

  /// Sends one cancel to the server: `PATCH` when the server id is known,
  /// otherwise (or when the PATCH answers 404) the relay-resolve, which the
  /// server answers 200 also for an id it never saw (it tombstones it, so a
  /// late create stays resolved). A 200 `tombstoned` is a success. Only a 404
  /// from the relay-resolve means "malformed" and is dropped (`gone`); network
  /// errors and 5xx are retried. Does not touch the outbox.
  Future<SosServerVerdict> sendResolve(PendingSosResolve r) async {
    final service = liveService();
    if (service == null || !service.isConfigured) {
      return SosServerVerdict.retry;
    }
    Future<void> relay() => service
        .relaySos(<String, dynamic>{
          'clientSosId': r.clientSosId,
          'sosClaimHash': r.sosClaimHash,
          'status': 'resolved',
          'sosClaimSecret': r.sosClaimSecret,
          'packetEpochSec': r.resolvedEpochSec,
        })
        .timeout(requestTimeout);
    try {
      final srvId = r.serverSosId;
      if (srvId != null && srvId.isNotEmpty) {
        try {
          await service
              .updateSosStatus(
                sosId: srvId,
                status: 'resolved',
                sosClaimSecret: r.sosClaimSecret,
              )
              .timeout(requestTimeout);
        } catch (e) {
          if (e is DioException && e.response?.statusCode == 404) {
            await relay();
          } else {
            rethrow;
          }
        }
      } else {
        await relay();
      }
      return SosServerVerdict.ok;
    } catch (e) {
      debugPrint('SosSender: resolve not acknowledged — $e');
      return verdictFor(e);
    }
  }

  /// Derives the claim credentials of an alert of this device from its id, for
  /// a cancel whose stored secret is gone (the server still reports an alert
  /// the person cancelled earlier). Null when the id is malformed.
  Future<SosOriginCredentials?> deriveCredentials(String clientSosId) async {
    try {
      return SosOriginCredentials.derive(
        deviceToken: await deviceToken(),
        clientSosId: clientSosId,
      );
    } catch (_) {
      return null;
    }
  }

  /// Pushes a new position of the phone's own alert to the server. Null on any
  /// failure (the next fix tries again).
  Future<SosAlertModel?> pushPosition({
    required String serverSosId,
    required String sosClaimSecret,
    required double lat,
    required double lon,
    required double ele,
    int? packetEpochSec,
  }) async {
    final service = liveService();
    if (service == null || !service.isConfigured) return null;
    try {
      return await service
          .updateSos(
            packetEpochSec: packetEpochSec,
            sosId: serverSosId,
            lat: lat,
            lon: lon,
            ele: ele,
            sosClaimSecret: sosClaimSecret,
          )
          .timeout(requestTimeout);
    } catch (e) {
      debugPrint('SosSender: position update failed — $e');
      return null;
    }
  }

  /// The server's status of the phone's own alert from `GET /live/sos/mine`
  /// (`active`, `resolved`, `cancelled`, `expired`), or null when the server
  /// lists no such entry. Null is UNKNOWN (the list covers 24 h only): the
  /// caller must change nothing. Throws on network errors and on a 503 (the
  /// server's live store is not ready): the caller then keeps its current
  /// state.
  Future<String?> serverStatusOf(PendingMySosEntry mine) async {
    final service = liveService();
    if (service == null || !service.isConfigured) {
      throw StateError('server not configured');
    }
    final entries = await service.fetchMySosEntries().timeout(requestTimeout);
    final wanted = mine.clientSosId.toLowerCase();
    String? seen;
    for (final e in entries) {
      if (e.clientSosId == wanted ||
          ((mine.serverSosId ?? '').isNotEmpty && e.id == mine.serverSosId)) {
        if (e.isActive) return 'active';
        seen ??= e.status;
      }
    }
    return seen;
  }
}
