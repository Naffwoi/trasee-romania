import 'package:hiiko/models/live/trail_live_models.dart';

/// How an SOS left the phone.
enum SosSendOutcome {
  /// The server confirmed the alert (and BLE was started when available).
  synced,

  /// The server could not be reached, but the Bluetooth broadcast is running.
  bluetoothOnly,

  /// Nothing confirmed the alert: no server and no Bluetooth broadcast. The UI
  /// must tell the person to call 112 / Salvamont directly.
  failed,

  /// The server refused the alert for good (403): it will never register it.
  /// Same message as [failed]; the Bluetooth broadcast may still be running and
  /// the create is not retried.
  rejected,
}

/// What the server's answer to a create/resolve means for the retry loop.
enum SosServerVerdict {
  /// Acknowledged.
  ok,

  /// 404/410: the server does not hold the alert (any more).
  gone,

  /// 403: refused for good, retrying is pointless.
  forbidden,

  /// Network error, timeout or 5xx: try again later.
  retry,
}

class SosSendRequest {
  const SosSendRequest({
    required this.reason,
    required this.message,
    required this.requesterName,
    this.lat,
    this.lon,
    this.ele = 0.0,
    this.trailId,
    this.isStationary = false,
    this.locationAgeSec,
  });

  final SosReason reason;
  final String message;
  final String requesterName;
  final double? lat;
  final double? lon;
  final double ele;
  final String? trailId;
  final bool isStationary;

  /// Optional age in seconds of the position (e.g. stale or last-known fix).
  final int? locationAgeSec;

  bool get hasLocation =>
      lat != null &&
      lon != null &&
      lat!.isFinite &&
      lon!.isFinite &&
      !(lat == 0.0 && lon == 0.0);
}

class SosSendResult {
  const SosSendResult({
    required this.outcome,
    required this.sos,
    required this.clientSosId,
    this.serverExpired = false,
  });

  final SosSendOutcome outcome;

  /// The server answered `expired` to an owner create (a stale age, or its own
  /// timer). That is NEVER a rescue: the slot and the advert stay and the UI
  /// offers "Resend SOS" (same id and claim, fresh age).
  final bool serverExpired;

  /// The alert as the sender last knew it (server version merged when synced).
  final SosAlertModel sos;
  final String clientSosId;
}

/// Merges a server-confirmed [server] alert into the locally created [local]
/// one, keeping the BLE counters and the claim secret the phone owns.
SosAlertModel mergeServerIntoMySos(SosAlertModel local, SosAlertModel server) {
  return server.copyWith(
    isMine: true,
    clientSosId: server.clientSosId ?? local.clientSosId,
    viaBluetooth: local.viaBluetooth || server.viaBluetooth,
    bleAckCount: local.bleAckCount,
    bleServerConfirmed: true,
    bleNearestEtaMin: local.bleNearestEtaMin,
    bleNearestDistanceM: local.bleNearestDistanceM,
    localClaimSecret: local.localClaimSecret,
    locationAgeSec: server.locationAgeSec ?? local.locationAgeSec,
  );
}
