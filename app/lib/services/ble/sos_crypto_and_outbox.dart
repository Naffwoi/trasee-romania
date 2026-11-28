import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart'
    show debugPrint, kIsWeb, visibleForTesting;
import 'package:path_provider/path_provider.dart';
import 'package:hiiko/models/live/trail_live_models.dart' show SosReason;
import 'package:hiiko/services/sos/clock_jump_guard.dart';

/// Unambiguous 32-character uppercase alphabet (excludes 0, O, 1, I),
/// matching `groupCodeAlphabet` in `db/routes/trail_live_groups.go`.
const String kOfflineGroupCodeAlphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';

/// Exact 6-color group member avatar palette matching `groupMemberPalette` in
/// `db/routes/trail_live_groups.go`.
const List<String> kBleGroupMemberPalette = <String>[
  '#242734',
  '#0f766e',
  '#3730a3',
  '#0369a1',
  '#4d7c0f',
  '#6d28d9',
];

final RegExp _hex16Pattern = RegExp(r'^[0-9a-f]{16}$');
final RegExp _hex32Pattern = RegExp(r'^[0-9a-f]{32}$');

/// Encodes [bytes] as lowercase hexadecimal.
String bytesToHexLower(List<int> bytes) {
  final sb = StringBuffer();
  for (final b in bytes) {
    sb.write((b & 0xFF).toRadixString(16).padLeft(2, '0'));
  }
  return sb.toString();
}

/// Decodes an even-length hexadecimal string into a [Uint8List], returning
/// `null` if [hex] contains non-hex characters or has an odd length.
Uint8List? tryHexToBytes(String hex, {int? expectedByteLength}) {
  final cleaned = hex.trim().toLowerCase();
  if (cleaned.isEmpty || cleaned.length.isOdd) return null;
  final byteLen = cleaned.length ~/ 2;
  if (expectedByteLength != null && byteLen != expectedByteLength) {
    return null;
  }
  final out = Uint8List(byteLen);
  for (var i = 0; i < byteLen; i++) {
    final hi = _hexDigitValue(cleaned.codeUnitAt(i * 2));
    final lo = _hexDigitValue(cleaned.codeUnitAt(i * 2 + 1));
    if (hi < 0 || lo < 0) return null;
    out[i] = (hi << 4) | lo;
  }
  return out;
}

int _hexDigitValue(int codeUnit) {
  if (codeUnit >= 0x30 && codeUnit <= 0x39) return codeUnit - 0x30;
  if (codeUnit >= 0x61 && codeUnit <= 0x66) return codeUnit - 0x61 + 10;
  if (codeUnit >= 0x41 && codeUnit <= 0x46) return codeUnit - 0x41 + 10;
  return -1;
}

/// Constant-time comparison of two byte sequences.
bool constantTimeBytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= (a[i] ^ b[i]) & 0xFF;
  }
  return diff == 0;
}

/// Computes the 8-byte public Lamport commitment from a 16-byte secret preimage:
/// `SHA-256("trasee-sos-claim-v1:" || secret16B)[0..8]`.
///
/// Matches `db/routes/trail_live_sos_relay.go` byte-for-byte.
Uint8List computeSosClaimHashBytes(Uint8List secret16B) {
  if (secret16B.length != 16) {
    throw ArgumentError.value(
      secret16B.length,
      'secret16B',
      'SOS secret preimage must be exactly 16 bytes',
    );
  }
  final prefix = utf8.encode('trasee-sos-claim-v1:');
  final payload = Uint8List(prefix.length + 16);
  payload.setRange(0, prefix.length, prefix);
  payload.setRange(prefix.length, prefix.length + 16, secret16B);
  final digest = sha256.convert(payload);
  return Uint8List.fromList(digest.bytes.sublist(0, 8));
}

/// Verifies in constant time that [reveal16B] hashes to [expectedHash8B] under
/// the canonical Lamport commitment `SHA-256("trasee-sos-claim-v1:" || reveal16B)[0..8]`.
bool verifyPreimageBytes(Uint8List reveal16B, Uint8List expectedHash8B) {
  if (reveal16B.length != 16 || expectedHash8B.length != 8) {
    return false;
  }
  final computed = computeSosClaimHashBytes(reveal16B);
  return constantTimeBytesEqual(computed, expectedHash8B);
}

/// Verifies in constant time that 32-hex [secretHex32] hashes to 16-hex
/// [expectedHashHex16] under the canonical Lamport commitment.
bool verifyPreimageHex(String secretHex32, String expectedHashHex16) {
  final secretBytes = tryHexToBytes(secretHex32, expectedByteLength: 16);
  final expectedBytes = tryHexToBytes(expectedHashHex16, expectedByteLength: 8);
  if (secretBytes == null || expectedBytes == null) {
    return false;
  }
  return verifyPreimageBytes(secretBytes, expectedBytes);
}

/// Derives a deterministic 6-byte responder identifier per `(clientSosId, responderDeviceToken)`
/// so an offline victim accurately counts distinct nearby responders without exposing
/// raw device tokens over BLE.
Uint8List deriveBleResponderIdBytes({
  required String clientSosId,
  required String responderDeviceToken,
}) {
  final normId = clientSosId.trim().toLowerCase();
  final digest = sha256.convert(
    utf8.encode('trasee-sos-resp-v1:$normId:${responderDeviceToken.trim()}'),
  );
  return Uint8List.fromList(digest.bytes.sublist(0, 6));
}

/// Hex-encoded 12-char form of [deriveBleResponderIdBytes].
String deriveBleResponderIdHex({
  required String clientSosId,
  required String responderDeviceToken,
}) {
  return bytesToHexLower(
    deriveBleResponderIdBytes(
      clientSosId: clientSosId,
      responderDeviceToken: responderDeviceToken,
    ),
  );
}

/// Generates an unambiguous 8-character uppercase group code for offline group creation.
String generateOfflineGroupCode({math.Random? random}) {
  final rng = random ?? math.Random.secure();
  final sb = StringBuffer();
  for (var i = 0; i < 8; i++) {
    sb.write(
      kOfflineGroupCodeAlphabet[rng.nextInt(kOfflineGroupCodeAlphabet.length)],
    );
  }
  return sb.toString();
}

/// Derives a deterministic 12-char lowercase hex `memberId` (`6` bytes) for
/// an offline-created group before server sync.
String deriveOfflineGroupMemberId({
  required String groupCode,
  required String deviceToken,
}) {
  final code = groupCode.trim().toUpperCase();
  final digest = sha256.convert(
    utf8.encode('ble-group-member:$code:${deviceToken.trim()}'),
  );
  return bytesToHexLower(digest.bytes.sublist(0, 6));
}

/// Deterministically maps a 6-byte (`12` hex chars) `memberId` to the exact
/// same 6-color palette index (`uint32BE(memberId[0..4]) % 6`) used by
/// `deriveGroupMemberColor` in `db/routes/trail_live_groups.go`.
String deriveBleMemberColor(String memberIdHex) {
  final bytes = tryHexToBytes(memberIdHex);
  if (bytes == null || bytes.length < 4) {
    return kBleGroupMemberPalette.first;
  }
  final bd = ByteData.sublistView(bytes, 0, 4);
  final u32 = bd.getUint32(0, Endian.big);
  return kBleGroupMemberPalette[u32 % kBleGroupMemberPalette.length];
}

/// Deterministic Lamport ownership credentials for a single SOS incident.
///
/// - [clientSosId]: 16 lowercase hex chars (`8` random bytes).
/// - [sosSecretBytes] / [sosClaimSecret]: 16 bytes (`32` lowercase hex chars)
///   derived via `HMAC-SHA256(deviceToken, "trasee-sos-v1:$clientSosId")[0..16]`.
///   Kept private on the victim's phone while the SOS is active; revealed only
///   in `PKT_SOS_RESOLVED (0x04)` or when claiming/resolving on the server.
/// - [sosClaimHashBytes] / [sosClaimHash]: 8 bytes (`16` lowercase hex chars)
///   derived via `SHA-256("trasee-sos-claim-v1:" || sosSecretBytes)[0..8]`.
///   Broadcast publicly in `PKT_SOS_ALERT (0x02)` and uploaded by Store-and-Forward mules.
class SosOriginCredentials {
  SosOriginCredentials._({
    required this.clientSosId,
    required Uint8List sosSecretBytes,
    required this.sosClaimSecret,
    required Uint8List sosClaimHashBytes,
    required this.sosClaimHash,
  }) : _sosSecretBytes = Uint8List.fromList(sosSecretBytes),
       _sosClaimHashBytes = Uint8List.fromList(sosClaimHashBytes);

  final String clientSosId;
  final Uint8List _sosSecretBytes;
  final String sosClaimSecret;
  final Uint8List _sosClaimHashBytes;
  final String sosClaimHash;

  Uint8List get sosSecretBytes => Uint8List.fromList(_sosSecretBytes);
  Uint8List get sosClaimHashBytes => Uint8List.fromList(_sosClaimHashBytes);

  /// Mints a fresh random 8-byte [clientSosId] and derives its Lamport
  /// secret preimage and public claim hash from [deviceToken].
  factory SosOriginCredentials.mint(String deviceToken, {math.Random? random}) {
    final rng = random ?? math.Random.secure();
    final idBytes = Uint8List(8);
    for (var i = 0; i < 8; i++) {
      idBytes[i] = rng.nextInt(256);
    }
    return SosOriginCredentials.derive(
      deviceToken: deviceToken,
      clientSosId: bytesToHexLower(idBytes),
    );
  }

  /// Deterministically re-derives the exact Lamport credentials from
  /// [deviceToken] and an existing 16-hex [clientSosId].
  factory SosOriginCredentials.derive({
    required String deviceToken,
    required String clientSosId,
  }) {
    final normId = clientSosId.trim().toLowerCase();
    final idBytes = tryHexToBytes(normId, expectedByteLength: 8);
    if (idBytes == null || !_hex16Pattern.hasMatch(normId)) {
      throw ArgumentError.value(
        clientSosId,
        'clientSosId',
        'Must be 16 hexadecimal characters (8 bytes)',
      );
    }
    final tokenBytes = utf8.encode(deviceToken);
    final mac = Hmac(
      sha256,
      tokenBytes,
    ).convert(utf8.encode('trasee-sos-v1:$normId'));
    final secretBytes = Uint8List.fromList(mac.bytes.sublist(0, 16));
    final secretHex = bytesToHexLower(secretBytes);
    final claimHashBytes = computeSosClaimHashBytes(secretBytes);
    final claimHashHex = bytesToHexLower(claimHashBytes);

    return SosOriginCredentials._(
      clientSosId: normId,
      sosSecretBytes: secretBytes,
      sosClaimSecret: secretHex,
      sosClaimHashBytes: claimHashBytes,
      sosClaimHash: claimHashHex,
    );
  }
}

/// Persisted state of the local user's own active or pending-resolution SOS
/// so ownership (`sosClaimSecret`) and offline status changes survive app restarts.
class PendingMySosEntry {
  const PendingMySosEntry({
    required this.clientSosId,
    required this.sosClaimSecret,
    required this.sosClaimHash,
    this.serverSosId,
    this.trailId,
    this.status = 'active',
    this.reason = SosReason.other,
    this.message = '',
    this.requesterName = '',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.hasLocation = true,
    this.locationAgeSec,
    required this.createdEpochSec,
    this.resolvedEpochSec,
    this.needsServerCreateOrClaim = true,
    this.needsServerResolve = false,
    this.lastPacketEpochSec,
    this.serverExpired = false,
    this.resendWanted = false,
  });

  final String clientSosId;
  final String sosClaimSecret;
  final String sosClaimHash;
  final String? serverSosId;
  final String? trailId;
  final String status;
  final SosReason reason;
  final String message;
  final String requesterName;
  final double lat;
  final double lon;
  final double ele;
  final bool hasLocation;
  final int? locationAgeSec;
  final int createdEpochSec;
  final int? resolvedEpochSec;
  final bool needsServerCreateOrClaim;
  final bool needsServerResolve;

  /// The stamp of the last Bluetooth packet this phone sent for the alert.
  /// Never shifted by a clock correction: stamps only ever grow, so a mule or
  /// the server never takes a newer position for a duplicate of an older one.
  final int? lastPacketEpochSec;

  /// The server answered `expired` for this alert (an old record: the server
  /// no longer expires alerts by itself). Persisted so that after an app kill
  /// the banner comes back as "expired", never as a plain active alert.
  final bool serverExpired;

  /// The person tapped "Resend SOS" and the server has not taken it yet.
  /// Persisted so a resend tapped offline survives an app kill.
  final bool resendWanted;

  bool get isActive => status == 'active';

  /// The stamp the next Bluetooth packet of the alert must at least carry.
  int get packetStampEpochSec =>
      math.max(createdEpochSec, lastPacketEpochSec ?? 0);

  PendingMySosEntry copyWith({
    String? clientSosId,
    String? sosClaimSecret,
    String? sosClaimHash,
    String? serverSosId,
    String? trailId,
    String? status,
    SosReason? reason,
    String? message,
    String? requesterName,
    double? lat,
    double? lon,
    double? ele,
    bool? hasLocation,
    int? locationAgeSec,
    int? createdEpochSec,
    int? resolvedEpochSec,
    bool? needsServerCreateOrClaim,
    bool? needsServerResolve,
    int? lastPacketEpochSec,
    bool? serverExpired,
    bool? resendWanted,
  }) {
    return PendingMySosEntry(
      clientSosId: clientSosId ?? this.clientSosId,
      sosClaimSecret: sosClaimSecret ?? this.sosClaimSecret,
      sosClaimHash: sosClaimHash ?? this.sosClaimHash,
      serverSosId: serverSosId ?? this.serverSosId,
      trailId: trailId ?? this.trailId,
      status: status ?? this.status,
      reason: reason ?? this.reason,
      message: message ?? this.message,
      requesterName: requesterName ?? this.requesterName,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      hasLocation: hasLocation ?? this.hasLocation,
      locationAgeSec: locationAgeSec ?? this.locationAgeSec,
      createdEpochSec: createdEpochSec ?? this.createdEpochSec,
      resolvedEpochSec: resolvedEpochSec ?? this.resolvedEpochSec,
      needsServerCreateOrClaim:
          needsServerCreateOrClaim ?? this.needsServerCreateOrClaim,
      needsServerResolve: needsServerResolve ?? this.needsServerResolve,
      lastPacketEpochSec: lastPacketEpochSec ?? this.lastPacketEpochSec,
      serverExpired: serverExpired ?? this.serverExpired,
      resendWanted: resendWanted ?? this.resendWanted,
    );
  }

  /// The same alert with its local timestamps moved by [deltaSec] (a wall
  /// clock jump). [lastPacketEpochSec] is deliberately kept.
  PendingMySosEntry shiftedBy(int deltaSec) => PendingMySosEntry(
    clientSosId: clientSosId,
    sosClaimSecret: sosClaimSecret,
    sosClaimHash: sosClaimHash,
    serverSosId: serverSosId,
    trailId: trailId,
    status: status,
    reason: reason,
    message: message,
    requesterName: requesterName,
    lat: lat,
    lon: lon,
    ele: ele,
    hasLocation: hasLocation,
    locationAgeSec: locationAgeSec,
    createdEpochSec: createdEpochSec + deltaSec,
    resolvedEpochSec: resolvedEpochSec == null
        ? null
        : resolvedEpochSec! + deltaSec,
    needsServerCreateOrClaim: needsServerCreateOrClaim,
    needsServerResolve: needsServerResolve,
    lastPacketEpochSec: lastPacketEpochSec,
    serverExpired: serverExpired,
    resendWanted: resendWanted,
  );

  static PendingMySosEntry? tryFromJson(Map<String, dynamic> json) {
    final id = (json['clientSosId'] ?? '').toString().trim().toLowerCase();
    final secret = (json['sosClaimSecret'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final hash = (json['sosClaimHash'] ?? '').toString().trim().toLowerCase();
    if (!_hex16Pattern.hasMatch(id) ||
        !_hex32Pattern.hasMatch(secret) ||
        !_hex16Pattern.hasMatch(hash)) {
      return null;
    }
    final lat = _numDouble(json['lat']);
    final lon = _numDouble(json['lon']);
    return PendingMySosEntry(
      clientSosId: id,
      sosClaimSecret: secret,
      sosClaimHash: hash,
      serverSosId: _optStr(json['serverSosId']),
      trailId: _optStr(json['trailId']),
      status: _optStr(json['status']) ?? 'active',
      reason: SosReason.fromApi(_optStr(json['reason'])),
      message: (json['message'] ?? '').toString(),
      requesterName: (json['requesterName'] ?? '').toString(),
      lat: lat,
      lon: lon,
      ele: _numDouble(json['ele']),
      hasLocation: json['hasLocation'] != null
          ? _boolVal(json['hasLocation'], true)
          : !(lat == 0.0 && lon == 0.0),
      locationAgeSec: _optInt(json['locationAgeSec']),
      createdEpochSec: _numInt(json['createdEpochSec']),
      resolvedEpochSec: _optInt(json['resolvedEpochSec']),
      needsServerCreateOrClaim: _boolVal(
        json['needsServerCreateOrClaim'],
        true,
      ),
      needsServerResolve: _boolVal(json['needsServerResolve'], false),
      lastPacketEpochSec: _optInt(json['lastPacketEpochSec']),
      serverExpired: _boolVal(json['serverExpired'], false),
      resendWanted: _boolVal(json['resendWanted'], false),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'clientSosId': clientSosId,
    'sosClaimSecret': sosClaimSecret,
    'sosClaimHash': sosClaimHash,
    if (serverSosId != null) 'serverSosId': serverSosId,
    if (trailId != null) 'trailId': trailId,
    'status': status,
    'reason': reason.apiValue,
    'message': message,
    'requesterName': requesterName,
    'lat': lat,
    'lon': lon,
    'ele': ele,
    if (!hasLocation) 'hasLocation': false,
    if (locationAgeSec != null) 'locationAgeSec': locationAgeSec,
    'createdEpochSec': createdEpochSec,
    if (resolvedEpochSec != null) 'resolvedEpochSec': resolvedEpochSec,
    'needsServerCreateOrClaim': needsServerCreateOrClaim,
    'needsServerResolve': needsServerResolve,
    if (lastPacketEpochSec != null) 'lastPacketEpochSec': lastPacketEpochSec,
    if (serverExpired) 'serverExpired': true,
    if (resendWanted) 'resendWanted': true,
  };
}

/// A cancel of the phone's own SOS that the server has not acknowledged yet.
/// Kept apart from the single "my SOS" slot and keyed by `clientSosId`, so a
/// new emergency can never drop (or be mistaken for) an older pending cancel.
class PendingSosResolve {
  const PendingSosResolve({
    required this.clientSosId,
    required this.sosClaimSecret,
    required this.sosClaimHash,
    this.serverSosId,
    required this.createdEpochSec,
    required this.resolvedEpochSec,
  });

  final String clientSosId;
  final String sosClaimSecret;
  final String sosClaimHash;
  final String? serverSosId;
  final int createdEpochSec;
  final int resolvedEpochSec;

  /// A cancel is owed to the server for 24 h from the moment the person
  /// cancelled, however old the SOS itself was.
  bool isExpiredAt(
    int nowEpochSec, {
    int ttlSec = SosOutboxAndRelayStore.kSosCancelledTtlSec,
  }) => nowEpochSec - resolvedEpochSec > ttlSec;

  PendingSosResolve shiftedBy(int deltaSec) => PendingSosResolve(
    clientSosId: clientSosId,
    sosClaimSecret: sosClaimSecret,
    sosClaimHash: sosClaimHash,
    serverSosId: serverSosId,
    createdEpochSec: createdEpochSec + deltaSec,
    resolvedEpochSec: resolvedEpochSec + deltaSec,
  );

  PendingSosResolve copyWith({String? serverSosId}) => PendingSosResolve(
    clientSosId: clientSosId,
    sosClaimSecret: sosClaimSecret,
    sosClaimHash: sosClaimHash,
    serverSosId: serverSosId ?? this.serverSosId,
    createdEpochSec: createdEpochSec,
    resolvedEpochSec: resolvedEpochSec,
  );

  static PendingSosResolve? tryFromJson(Map<String, dynamic> json) {
    final id = (json['clientSosId'] ?? '').toString().trim().toLowerCase();
    final secret = (json['sosClaimSecret'] ?? '')
        .toString()
        .trim()
        .toLowerCase();
    final hash = (json['sosClaimHash'] ?? '').toString().trim().toLowerCase();
    if (!_hex16Pattern.hasMatch(id) ||
        !_hex32Pattern.hasMatch(secret) ||
        !_hex16Pattern.hasMatch(hash)) {
      return null;
    }
    return PendingSosResolve(
      clientSosId: id,
      sosClaimSecret: secret,
      sosClaimHash: hash,
      serverSosId: _optStr(json['serverSosId']),
      createdEpochSec: _numInt(json['createdEpochSec']),
      resolvedEpochSec: _numInt(json['resolvedEpochSec']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'clientSosId': clientSosId,
    'sosClaimSecret': sosClaimSecret,
    'sosClaimHash': sosClaimHash,
    if (serverSosId != null) 'serverSosId': serverSosId,
    'createdEpochSec': createdEpochSec,
    'resolvedEpochSec': resolvedEpochSec,
  };
}

/// Store-and-Forward SOS packet received over BLE from another hiker, queued
/// for upload to `POST /api/v1/live/sos/relay` when mobile connectivity returns.
class RelayedSosEntry {
  const RelayedSosEntry({
    required this.clientSosId,
    required this.sosClaimHash,
    this.status = 'active',
    this.sosClaimSecret,
    this.trailId,
    this.reason = SosReason.other,
    this.message = '',
    this.requesterName = '',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    required this.packetEpochSec,
    this.hopCount = 0,
    required this.receivedAtEpochSec,
    this.uploadedActiveToServer = false,
    this.uploadedResolvedToServer = false,
    this.serverSosId,
    this.lastUploadedAtEpochSec,
  });

  final String clientSosId;
  final String sosClaimHash;
  final String status;
  final String? sosClaimSecret;
  final String? trailId;
  final SosReason reason;
  final String message;
  final String requesterName;
  final double lat;
  final double lon;
  final double ele;
  final int packetEpochSec;
  final int hopCount;
  final int receivedAtEpochSec;
  final bool uploadedActiveToServer;
  final bool uploadedResolvedToServer;
  final String? serverSosId;

  /// When (this phone's clock) the entry was last sent to the relay endpoint;
  /// paces the keep-alive re-uploads of an already uploaded active entry.
  final int? lastUploadedAtEpochSec;

  bool get isResolved => status == 'resolved' || status == 'cancelled';

  bool get needsServerUpload =>
      isResolved ? !uploadedResolvedToServer : !uploadedActiveToServer;

  bool isExpiredAt(
    int nowEpochSec, {
    int ttlSec = SosOutboxAndRelayStore.kSosRelayTtlSec,
  }) {
    return nowEpochSec - receivedAtEpochSec > ttlSec;
  }

  RelayedSosEntry copyWith({
    String? clientSosId,
    String? sosClaimHash,
    String? status,
    String? sosClaimSecret,
    String? trailId,
    SosReason? reason,
    String? message,
    String? requesterName,
    double? lat,
    double? lon,
    double? ele,
    int? packetEpochSec,
    int? hopCount,
    int? receivedAtEpochSec,
    bool? uploadedActiveToServer,
    bool? uploadedResolvedToServer,
    String? serverSosId,
    int? lastUploadedAtEpochSec,
  }) {
    return RelayedSosEntry(
      clientSosId: clientSosId ?? this.clientSosId,
      sosClaimHash: sosClaimHash ?? this.sosClaimHash,
      status: status ?? this.status,
      sosClaimSecret: sosClaimSecret ?? this.sosClaimSecret,
      trailId: trailId ?? this.trailId,
      reason: reason ?? this.reason,
      message: message ?? this.message,
      requesterName: requesterName ?? this.requesterName,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      packetEpochSec: packetEpochSec ?? this.packetEpochSec,
      hopCount: hopCount ?? this.hopCount,
      receivedAtEpochSec: receivedAtEpochSec ?? this.receivedAtEpochSec,
      uploadedActiveToServer:
          uploadedActiveToServer ?? this.uploadedActiveToServer,
      uploadedResolvedToServer:
          uploadedResolvedToServer ?? this.uploadedResolvedToServer,
      serverSosId: serverSosId ?? this.serverSosId,
      lastUploadedAtEpochSec:
          lastUploadedAtEpochSec ?? this.lastUploadedAtEpochSec,
    );
  }

  /// Exact JSON payload expected by `POST /api/v1/live/sos/relay`.
  ///
  /// [nowEpochSec] is THIS phone's clock: `packetAgeSec` is how long the mule
  /// has held the packet (`now - receivedAtEpochSec`, both on the mule's own
  /// clock), never derived from the originator's timestamp.
  Map<String, dynamic> toRelayApiJson({int? nowEpochSec}) {
    final secret = sosClaimSecret;
    final tid = trailId;
    return <String, dynamic>{
      'clientSosId': clientSosId,
      'sosClaimHash': sosClaimHash,
      'status': isResolved ? 'resolved' : 'active',
      if (secret != null && secret.isNotEmpty) 'sosClaimSecret': secret,
      if (tid != null && tid.isNotEmpty) 'trailId': tid,
      'reason': reason.apiValue,
      'message': message,
      'requesterName': requesterName,
      'lat': lat,
      'lon': lon,
      'ele': ele,
      'packetEpochSec': packetEpochSec,
      if (nowEpochSec != null)
        'packetAgeSec': math.max(0, nowEpochSec - receivedAtEpochSec),
      'hopCount': hopCount,
    };
  }

  static RelayedSosEntry? tryFromJson(Map<String, dynamic> json) {
    final id = (json['clientSosId'] ?? '').toString().trim().toLowerCase();
    final hash = (json['sosClaimHash'] ?? '').toString().trim().toLowerCase();
    if (!_hex16Pattern.hasMatch(id) || !_hex16Pattern.hasMatch(hash)) {
      return null;
    }
    final rawSecret = _optStr(json['sosClaimSecret'])?.toLowerCase();
    final validSecret = (rawSecret != null && _hex32Pattern.hasMatch(rawSecret))
        ? rawSecret
        : null;
    return RelayedSosEntry(
      clientSosId: id,
      sosClaimHash: hash,
      status: _optStr(json['status']) ?? 'active',
      sosClaimSecret: validSecret,
      trailId: _optStr(json['trailId']),
      reason: SosReason.fromApi(_optStr(json['reason'])),
      message: (json['message'] ?? '').toString(),
      requesterName: (json['requesterName'] ?? '').toString(),
      lat: _numDouble(json['lat']),
      lon: _numDouble(json['lon']),
      ele: _numDouble(json['ele']),
      packetEpochSec: _numInt(json['packetEpochSec']),
      hopCount: _numInt(json['hopCount']),
      // Legacy entries saved before `receivedAtEpochSec` existed: start the
      // mule-held age at load time on THIS phone's clock. Never fall back to
      // the originator's timestamp — a wrong clock there would make a genuine
      // SOS look expired.
      receivedAtEpochSec: json['receivedAtEpochSec'] != null
          ? _numInt(json['receivedAtEpochSec'])
          : DateTime.now().millisecondsSinceEpoch ~/ 1000,
      uploadedActiveToServer: _boolVal(json['uploadedActiveToServer'], false),
      uploadedResolvedToServer: _boolVal(
        json['uploadedResolvedToServer'],
        false,
      ),
      serverSosId: _optStr(json['serverSosId']),
      lastUploadedAtEpochSec: _optInt(json['lastUploadedAtEpochSec']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'clientSosId': clientSosId,
    'sosClaimHash': sosClaimHash,
    'status': status,
    if (sosClaimSecret != null) 'sosClaimSecret': sosClaimSecret,
    if (trailId != null) 'trailId': trailId,
    'reason': reason.apiValue,
    'message': message,
    'requesterName': requesterName,
    'lat': lat,
    'lon': lon,
    'ele': ele,
    'packetEpochSec': packetEpochSec,
    'hopCount': hopCount,
    'receivedAtEpochSec': receivedAtEpochSec,
    'uploadedActiveToServer': uploadedActiveToServer,
    'uploadedResolvedToServer': uploadedResolvedToServer,
    if (serverSosId != null) 'serverSosId': serverSosId,
    if (lastUploadedAtEpochSec != null)
      'lastUploadedAtEpochSec': lastUploadedAtEpochSec,
  };
}

/// Offline responder intent ("Pot să vin să ajut" / cancelled) queued until the
/// server `sosId` is known and mobile connectivity returns.
class PendingResponderAction {
  const PendingResponderAction({
    required this.clientSosId,
    this.serverSosId,
    this.status = 'coming',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.distanceM,
    this.etaSec,
    required this.createdEpochSec,
  });

  final String clientSosId;
  final String? serverSosId;
  final String status;
  final double lat;
  final double lon;
  final double ele;
  final double? distanceM;
  final int? etaSec;
  final int createdEpochSec;

  bool isExpiredAt(int nowEpochSec, {int ttlSec = 6 * 3600}) {
    return nowEpochSec - createdEpochSec > ttlSec;
  }

  PendingResponderAction copyWith({
    String? clientSosId,
    String? serverSosId,
    String? status,
    double? lat,
    double? lon,
    double? ele,
    double? distanceM,
    int? etaSec,
    int? createdEpochSec,
  }) {
    return PendingResponderAction(
      clientSosId: clientSosId ?? this.clientSosId,
      serverSosId: serverSosId ?? this.serverSosId,
      status: status ?? this.status,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      distanceM: distanceM ?? this.distanceM,
      etaSec: etaSec ?? this.etaSec,
      createdEpochSec: createdEpochSec ?? this.createdEpochSec,
    );
  }

  static PendingResponderAction? tryFromJson(Map<String, dynamic> json) {
    final id = (json['clientSosId'] ?? '').toString().trim().toLowerCase();
    if (!_hex16Pattern.hasMatch(id)) return null;
    return PendingResponderAction(
      clientSosId: id,
      serverSosId: _optStr(json['serverSosId']),
      status: _optStr(json['status']) ?? 'coming',
      lat: _numDouble(json['lat']),
      lon: _numDouble(json['lon']),
      ele: _numDouble(json['ele']),
      distanceM: _optDouble(json['distanceM']),
      etaSec: _optInt(json['etaSec']),
      createdEpochSec: _numInt(json['createdEpochSec']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'clientSosId': clientSosId,
    if (serverSosId != null) 'serverSosId': serverSosId,
    'status': status,
    'lat': lat,
    'lon': lon,
    'ele': ele,
    if (distanceM != null) 'distanceM': distanceM,
    if (etaSec != null) 'etaSec': etaSec,
    'createdEpochSec': createdEpochSec,
  };
}

/// Persistent Store-and-Forward outbox in
/// `<ApplicationSupportDirectory>/hiiko_sos_relay_outbox.json`.
///
/// Falls back cleanly to in-memory storage on Web or in unit tests where
/// `path_provider` is unavailable.
class SosOutboxAndRelayStore {
  SosOutboxAndRelayStore({
    File? customFile,
    Future<Directory> Function()? directoryProvider,
    int Function()? nowEpochSec,
    ClockJumpGuard? clockGuard,
  }) : _customFile = customFile,
       _directoryProvider = directoryProvider ?? getApplicationSupportDirectory,
       _nowEpochSec = nowEpochSec ?? _defaultNowEpochSec,
       _clockGuard = clockGuard;

  static const String fileName = 'hiiko_sos_relay_outbox.json';

  /// How long a mule holds a relayed alert after it LAST heard it (a newer
  /// stamp restarts the hold). Matches the server's relay window: a relay
  /// upload older than 24 h is refused, so nothing is held longer.
  static const int kSosRelayTtlSec = 24 * 3600;

  /// Minimum time between two relay uploads of the same active entry: a
  /// stationary hiker re-stamps every 10 min, a mule must not turn each
  /// re-stamp into a request (the relay endpoint is rate limited).
  static const int kRelayReuploadMinSec = 600;

  /// How long a cancelled id is remembered. Matches the server tombstone (24 h)
  /// so a packet held by a chain of mules cannot revive it.
  static const int kSosCancelledTtlSec = 24 * 3600;

  final File? _customFile;
  final Future<Directory> Function() _directoryProvider;
  final int Function() _nowEpochSec;

  /// Notices the wall clock being set or corrected. Every local timestamp of
  /// this store is shifted by such a jump (see [checkClock]), so no age is
  /// ever computed across a correction. Null: no protection (tests).
  final ClockJumpGuard? _clockGuard;

  /// Jumps seen while the file could not be read: they still owe the data
  /// that is on disk.
  int _unappliedShiftSec = 0;
  bool _loading = false;

  /// The my-SOS slot was written while the outbox file could not be read.
  bool _slotTouchedWhileUnloaded = false;

  PendingMySosEntry? _myPendingSos;
  final Map<String, PendingSosResolve> _pendingResolves =
      <String, PendingSosResolve>{};
  // clientSosId -> epoch seconds when the person cancelled it.
  final Map<String, int> _cancelledSosIds = <String, int>{};
  final Map<String, RelayedSosEntry> _relayById = <String, RelayedSosEntry>{};
  PendingResponderAction? _pendingResponderAction;
  bool _loaded = false;
  Future<void>? _inFlightLoad;

  /// The last read of an existing outbox file failed for an I/O reason (e.g.
  /// iOS file protection before the first unlock). The store is NOT loaded and
  /// nothing may be written over the unread file; the next operation retries.
  bool _readFailed = false;

  /// The outbox file once resolved (the support directory is found
  /// asynchronously, a synchronous write needs it known).
  File? _knownFile;

  // The single writer: every write (my-SOS slot, cancels, relay queue,
  // responder action) goes through [_persist], which coalesces concurrent
  // requests into sequential atomic snapshot writes.
  bool _writeRequested = false;
  Future<void>? _writer;

  static int _defaultNowEpochSec() =>
      DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;

  /// The phone clock in epoch seconds, after any clock jump was applied to the
  /// stored timestamps.
  int _now() {
    checkClock();
    return _nowEpochSec();
  }

  /// Samples the platform clock the [ClockJumpGuard] compares the wall clock
  /// with (asynchronous). Call before moments where a jump must be noticed.
  Future<void> refreshClock() => _clockGuard?.refresh() ?? Future<void>.value();

  /// Asks the [ClockJumpGuard] whether the wall clock jumped and, if so,
  /// shifts every stored local timestamp (slot, pending cancels, cancelled
  /// set, relayed entries, responder action) by the jump and persists. Returns
  /// the jump in seconds (0: none). Call it before stamping or aging anything.
  int checkClock() {
    final delta = _clockGuard?.check() ?? 0;
    if (delta == 0) return 0;
    if (_loading) {
      // The file is being read right now: what it holds is shifted when the
      // read ends.
      _unappliedShiftSec += delta;
      return delta;
    }
    _shiftLocalTimestamps(delta);
    if (!_loaded) _unappliedShiftSec += delta;
    if (!_persistSync()) unawaited(_persist());
    return delta;
  }

  void _shiftLocalTimestamps(int d) {
    final mine = _myPendingSos;
    if (mine != null) _myPendingSos = mine.shiftedBy(d);
    _pendingResolves.updateAll((_, r) => r.shiftedBy(d));
    _cancelledSosIds.updateAll((_, at) => at + d);
    _relayById.updateAll(
      (_, e) => e.copyWith(
        receivedAtEpochSec: e.receivedAtEpochSec + d,
        lastUploadedAtEpochSec: e.lastUploadedAtEpochSec == null
            ? null
            : e.lastUploadedAtEpochSec! + d,
      ),
    );
    final resp = _pendingResponderAction;
    if (resp != null) {
      _pendingResponderAction = resp.copyWith(
        createdEpochSec: resp.createdEpochSec + d,
      );
    }
  }

  PendingMySosEntry? get myPendingSos => _myPendingSos;

  /// Cancels of the phone's own SOS the server has not acknowledged yet.
  List<PendingSosResolve> get pendingResolves {
    _pruneExpiredInMemory(_now());
    return _pendingResolves.values.toList(growable: false);
  }

  /// Whether the person cancelled [clientSosId] within the last 24 hours.
  bool isSosCancelled(String clientSosId) {
    _pruneExpiredInMemory(_now());
    return _cancelledSosIds.containsKey(clientSosId.trim().toLowerCase());
  }

  PendingResponderAction? get pendingResponderAction => _pendingResponderAction;

  /// Snapshot of non-expired relayed SOS entries ordered by `packetEpochSec`.
  List<RelayedSosEntry> get relayQueue {
    _pruneExpiredInMemory(_now());
    final list = _relayById.values.toList(growable: false);
    return list;
  }

  /// Relayed SOS entries that still need a `POST /api/v1/live/sos/relay` flush.
  ///
  /// An active entry that was uploaded before and has a newer stamp since (the
  /// hiker's keep-alive) is due again only [kRelayReuploadMinSec] after its
  /// last upload; a first upload and a resolve are never held back.
  List<RelayedSosEntry> get pendingRelayUploads {
    final now = _now();
    _pruneExpiredInMemory(now);
    return _relayById.values
        .where((e) => _relayUploadDue(e, now))
        .toList(growable: false);
  }

  bool _relayUploadDue(RelayedSosEntry e, int now) {
    if (!e.needsServerUpload) return false;
    if (e.isResolved) return true;
    final last = e.lastUploadedAtEpochSec;
    if (last == null) return true;
    return now < last || now - last >= kRelayReuploadMinSec;
  }

  /// Returns the known `sosClaimHash` for [clientSosId], checking both
  /// `myPendingSos` and `relayQueue`.
  String? lookupClaimHash(String clientSosId) {
    final norm = clientSosId.trim().toLowerCase();
    final mine = _myPendingSos;
    if (mine != null && mine.clientSosId == norm) {
      return mine.sosClaimHash;
    }
    final resolve = _pendingResolves[norm];
    if (resolve != null) return resolve.sosClaimHash;
    return _relayById[norm]?.sosClaimHash;
  }

  Future<void> ensureLoaded() {
    checkClock();
    if (_loaded) return Future<void>.value();
    final existing = _inFlightLoad;
    if (existing != null) return existing;
    final future = _loadWithRetryGuard();
    _inFlightLoad = future;
    return future;
  }

  Future<void> _loadWithRetryGuard() async {
    // Changes made while the file was unreadable live only in memory; they are
    // laid over the file once it can be read.
    final hadFailure = _readFailed;
    final memMine = _myPendingSos;
    final memResolves = Map<String, PendingSosResolve>.of(_pendingResolves);
    final memCancelled = Map<String, int>.of(_cancelledSosIds);
    final memRelay = Map<String, RelayedSosEntry>.of(_relayById);
    final memResp = _pendingResponderAction;
    var ok = false;
    _loading = true;
    try {
      ok = await _loadFromDisk();
    } finally {
      _loading = false;
      _inFlightLoad = null;
    }
    _readFailed = !ok;
    if (!ok) return;
    _loaded = true;
    _unappliedShiftSec = 0;
    if (hadFailure) {
      final nowSec = _now();
      // A cancel made while the file was unreadable also ends the SOS that
      // sits in the file: its slot goes, its resolve is owed to the server.
      for (final entry in memCancelled.entries) {
        final disk = _myPendingSos;
        if (disk != null && disk.clientSosId == entry.key) {
          _pendingResolves.putIfAbsent(
            entry.key,
            () => memResolves[entry.key] ?? _resolveOf(disk),
          );
          _myPendingSos = null;
        }
      }
      // A new SOS written while the file was unreadable replaces an older
      // active one found in it: the server is told that one is over.
      final disk = _myPendingSos;
      if (_slotTouchedWhileUnloaded &&
          disk != null &&
          disk.isActive &&
          disk.clientSosId != memMine?.clientSosId) {
        _pendingResolves.putIfAbsent(disk.clientSosId, () => _resolveOf(disk));
        _cancelledSosIds[disk.clientSosId] = nowSec;
        _myPendingSos = null;
      }
      _slotTouchedWhileUnloaded = false;
      if (memMine != null) _myPendingSos = memMine;
      _pendingResolves.addAll(memResolves);
      _cancelledSosIds.addAll(memCancelled);
      _relayById.addAll(memRelay);
      if (memResp != null) _pendingResponderAction = memResp;
      await _persist();
    }
  }

  @visibleForTesting
  Future<void> reloadFromDisk() async {
    _loaded = false;
    await ensureLoaded();
  }

  Future<File?> _resolveFile() async {
    final explicit = _customFile;
    if (explicit != null) return explicit;
    final cached = _knownFile;
    if (cached != null) return cached;
    if (kIsWeb) return null;
    try {
      final dir = await _directoryProvider();
      return _knownFile = File('${dir.path}${Platform.pathSeparator}$fileName');
    } catch (_) {
      return null;
    }
  }

  /// Moves an unreadable outbox aside (`*.corrupt`) so the next write can
  /// never destroy it.
  Future<void> _quarantine(File file, Object why, {required bool move}) async {
    try {
      var target = File('${file.path}.corrupt');
      if (await target.exists()) {
        target = File(
          '${file.path}.corrupt.${DateTime.now().millisecondsSinceEpoch}',
        );
      }
      if (move) {
        try {
          await file.rename(target.path);
        } catch (_) {
          await file.copy(target.path);
          await file.delete();
        }
      } else {
        await file.copy(target.path);
      }
      debugPrint(
        'SosOutboxAndRelayStore: outbox ${move ? 'unreadable' : 'partly '
                  'unreadable'} ($why), kept as ${target.path}',
      );
    } catch (e) {
      debugPrint('SosOutboxAndRelayStore: could not set aside outbox — $e');
    }
  }

  /// Returns false only when an existing file could not be READ (I/O error);
  /// the caller must then not treat the store as loaded.
  Future<bool> _loadFromDisk() async {
    File? file;
    try {
      file = await _resolveFile();
      if (file == null || !await file.exists()) {
        return true;
      }
      List<int>? bytes;
      Object? readError;
      for (var attempt = 0; attempt < 3 && bytes == null; attempt++) {
        try {
          bytes = await file.readAsBytes();
        } catch (e) {
          readError = e;
          debugPrint(
            'SosOutboxAndRelayStore: outbox read failed (try ${attempt + 1}) '
            '— $e',
          );
          await Future<void>.delayed(const Duration(milliseconds: 25));
        }
      }
      if (bytes == null) {
        // An I/O failure is transient (file protection before first unlock):
        // leave the file untouched, stay unloaded, retry on the next operation.
        debugPrint(
          'SosOutboxAndRelayStore: outbox unreadable for now, will retry — '
          '$readError',
        );
        return false;
      }
      final String raw;
      try {
        raw = utf8.decode(bytes).trim();
      } catch (e) {
        await _quarantine(file, e, move: true);
        return true;
      }
      if (raw.isEmpty) return true;
      Map<String, dynamic> map;
      try {
        final decoded = jsonDecode(raw);
        if (decoded is! Map) throw const FormatException('not an object');
        map = Map<String, dynamic>.from(decoded);
      } catch (e) {
        await _quarantine(file, e, move: true);
        return true;
      }

      // Each part is read on its own: what can be parsed is kept, what cannot
      // makes a copy of the file (`*.corrupt`) so nothing is lost for good.
      Object? firstError;
      void guarded(void Function() part) {
        try {
          part();
        } catch (e) {
          firstError ??= e;
        }
      }

      guarded(() {
        final rawMine = map['myPendingSos'];
        if (rawMine is Map) {
          _myPendingSos = PendingMySosEntry.tryFromJson(
            Map<String, dynamic>.from(rawMine),
          );
          if (_myPendingSos == null) {
            firstError ??= const FormatException('my SOS entry');
          }
        } else {
          _myPendingSos = null;
        }
      });

      _pendingResolves.clear();
      guarded(() {
        final rawResolves = map['pendingSosResolves'];
        if (rawResolves is List) {
          for (final item in rawResolves) {
            PendingSosResolve? parsed;
            if (item is Map) {
              try {
                parsed = PendingSosResolve.tryFromJson(
                  Map<String, dynamic>.from(item),
                );
              } catch (_) {}
            }
            if (parsed != null) {
              _pendingResolves[parsed.clientSosId] = parsed;
            } else {
              firstError ??= const FormatException('pending resolve');
            }
          }
        }
      });
      _cancelledSosIds.clear();
      guarded(() {
        final rawCancelled = map['cancelledSosIds'];
        if (rawCancelled is Map) {
          rawCancelled.forEach((k, v) {
            final id = k.toString().trim().toLowerCase();
            if (_hex16Pattern.hasMatch(id)) _cancelledSosIds[id] = _numInt(v);
          });
        }
      });

      // Older builds kept a pending cancel inside the single slot.
      final legacy = _myPendingSos;
      if (legacy != null && legacy.needsServerResolve) {
        _pendingResolves.putIfAbsent(
          legacy.clientSosId,
          () => PendingSosResolve(
            clientSosId: legacy.clientSosId,
            sosClaimSecret: legacy.sosClaimSecret,
            sosClaimHash: legacy.sosClaimHash,
            serverSosId: legacy.serverSosId,
            createdEpochSec: legacy.createdEpochSec,
            resolvedEpochSec: legacy.resolvedEpochSec ?? legacy.createdEpochSec,
          ),
        );
        _cancelledSosIds[legacy.clientSosId] =
            legacy.resolvedEpochSec ?? _now();
        _myPendingSos = null;
      }

      _relayById.clear();
      guarded(() {
        final rawQueue = map['relayQueue'];
        if (rawQueue is List) {
          for (final item in rawQueue) {
            RelayedSosEntry? parsed;
            if (item is Map) {
              try {
                parsed = RelayedSosEntry.tryFromJson(
                  Map<String, dynamic>.from(item),
                );
              } catch (_) {}
            }
            if (parsed != null) {
              _relayById[parsed.clientSosId] = parsed;
            } else {
              firstError ??= const FormatException('relay entry');
            }
          }
        }
      });

      guarded(() {
        final rawResp = map['pendingResponderAction'];
        if (rawResp is Map) {
          _pendingResponderAction = PendingResponderAction.tryFromJson(
            Map<String, dynamic>.from(rawResp),
          );
        } else {
          _pendingResponderAction = null;
        }
      });

      final nowSec = _now();
      if (_unappliedShiftSec != 0) {
        _shiftLocalTimestamps(_unappliedShiftSec);
        _unappliedShiftSec = 0;
      }
      _pruneExpiredInMemory(nowSec);
      final problem = firstError;
      if (problem != null) await _quarantine(file, problem, move: false);
      return true;
    } catch (e) {
      debugPrint('SosOutboxAndRelayStore: failed to read outbox — $e');
    }
    return true;
  }

  void _pruneExpiredInMemory(int nowSec) {
    // The phone's own SOS is never aged out here: only the person's cancel or
    // the server's word ends it (the wall clock may be hours wrong).
    _pendingResolves.removeWhere((_, r) => r.isExpiredAt(nowSec));
    _cancelledSosIds.removeWhere((_, at) => nowSec - at > kSosCancelledTtlSec);
    _relayById.removeWhere((_, entry) => entry.isExpiredAt(nowSec));
    final resp = _pendingResponderAction;
    if (resp != null && resp.isExpiredAt(nowSec)) {
      _pendingResponderAction = null;
    }
  }

  Map<String, dynamic> _snapshotPayload() {
    final mine = _myPendingSos;
    final resp = _pendingResponderAction;
    return <String, dynamic>{
      'version': 1,
      if (mine != null) 'myPendingSos': mine.toJson(),
      if (_pendingResolves.isNotEmpty)
        'pendingSosResolves': _pendingResolves.values
            .map((r) => r.toJson())
            .toList(growable: false),
      if (_cancelledSosIds.isNotEmpty) 'cancelledSosIds': _cancelledSosIds,
      'relayQueue': _relayById.values
          .map((e) => e.toJson())
          .toList(growable: false),
      if (resp != null) 'pendingResponderAction': resp.toJson(),
    };
  }

  /// Writes the current state to disk. Concurrent callers share one writer that
  /// writes sequential atomic snapshots (temp file, then rename), so two writes
  /// can never interleave and a crash never leaves a half-written file. The
  /// returned future completes after a write that includes the caller's change.
  Future<void> _persist() {
    _pruneExpiredInMemory(_now());
    // Never write over an outbox that could not be read yet.
    if (_readFailed) return Future<void>.value();
    _writeRequested = true;
    return _writer ??= _runWriter();
  }

  Future<void> _runWriter() async {
    try {
      while (_writeRequested) {
        _writeRequested = false;
        try {
          final file = await _resolveFile();
          if (file == null) continue;
          await file.parent.create(recursive: true);
          final tmp = File('${file.path}.tmp');
          await tmp.writeAsString(jsonEncode(_snapshotPayload()), flush: true);
          await tmp.rename(file.path);
        } catch (e) {
          debugPrint('SosOutboxAndRelayStore: failed to persist outbox — $e');
        }
      }
    } finally {
      _writer = null;
    }
  }

  /// Synchronous atomic write of the current state. Only possible once the
  /// file location is known; returns whether it was written.
  bool _persistSync() {
    _pruneExpiredInMemory(_now());
    if (_readFailed) return true;
    final file = _customFile ?? _knownFile;
    if (file == null) return false;
    try {
      file.parent.createSync(recursive: true);
      final tmp = File('${file.path}.tmps');
      tmp.writeAsStringSync(jsonEncode(_snapshotPayload()), flush: true);
      tmp.renameSync(file.path);
      // An async writer that snapshotted earlier must write the latest state.
      if (_writer != null) _writeRequested = true;
      return true;
    } catch (e) {
      debugPrint('SosOutboxAndRelayStore: sync persist failed — $e');
      return false;
    }
  }

  /// Records the cancel of [clientSosId] on disk before returning (no await):
  /// the slot moves to the pending resolves, the id joins the cancelled set.
  /// Returns the queued resolve, or null when none could be built (the id is
  /// not in the slot) or the store is not loaded yet (the caller then falls
  /// back to [moveMySosToPendingResolve]). While the file is unreadable the
  /// cancel is remembered in memory and laid over the file once it can be read
  /// (it then also ends the SOS found there).
  PendingSosResolve? recordCancelSync({
    required String clientSosId,
    int? resolvedEpochSec,
  }) {
    final id = clientSosId.trim().toLowerCase();
    if (!_loaded) {
      _cancelledSosIds[id] = _now();
      return null;
    }
    PendingSosResolve? resolve = _pendingResolves[id];
    final current = _myPendingSos;
    if (current != null && current.clientSosId == id) {
      resolve = _resolveOf(current, resolvedEpochSec: resolvedEpochSec);
      _pendingResolves[id] = resolve;
      _myPendingSos = null;
    }
    _cancelledSosIds[id] = _now();
    if (!_persistSync()) unawaited(_persist());
    return resolve;
  }

  /// Stores [entry] as the phone's own SOS. An older, different SOS still in
  /// the slot is never dropped silently: it moves to the pending resolves, so
  /// the server is told it is over.
  Future<void> setMyPendingSos(PendingMySosEntry entry) async {
    await ensureLoaded();
    if (!_loaded) _slotTouchedWhileUnloaded = true;
    final old = _myPendingSos;
    if (old != null && old.clientSosId != entry.clientSosId && old.isActive) {
      _pendingResolves.putIfAbsent(old.clientSosId, () => _resolveOf(old));
      _cancelledSosIds[old.clientSosId] = _now();
    }
    _myPendingSos = entry;
    await _persist();
  }

  PendingSosResolve _resolveOf(PendingMySosEntry e, {int? resolvedEpochSec}) =>
      PendingSosResolve(
        clientSosId: e.clientSosId,
        sosClaimSecret: e.sosClaimSecret,
        sosClaimHash: e.sosClaimHash,
        serverSosId: e.serverSosId,
        createdEpochSec: e.createdEpochSec,
        resolvedEpochSec: resolvedEpochSec ?? _now(),
      );

  /// Records the server's answer to the create of [clientSosId]. A no-op when
  /// the slot now holds another SOS.
  Future<void> markMySosSyncedOnline({
    required String clientSosId,
    required String serverSosId,
  }) async {
    await ensureLoaded();
    final current = _myPendingSos;
    if (current == null || current.clientSosId != clientSosId) return;
    _myPendingSos = current.copyWith(
      serverSosId: serverSosId,
      needsServerCreateOrClaim: false,
    );
    await _persist();
  }

  /// The server refused the create of [clientSosId] for good (403): the
  /// retry stops, the alert stays local (Bluetooth) until the person cancels.
  Future<void> markMySosCreateRejected({required String clientSosId}) async {
    await ensureLoaded();
    final current = _myPendingSos;
    if (current == null || current.clientSosId != clientSosId) return;
    _myPendingSos = current.copyWith(needsServerCreateOrClaim: false);
    await _persist();
  }

  /// Sets the persisted flags of the slot holding [clientSosId]: [serverExpired]
  /// (the server answered `expired`) and [resendWanted] (a "Resend SOS" waits
  /// for the server). Returns false when the slot does not hold the id or the
  /// store is not loaded yet (the async [updateMySosFlags] then applies it).
  /// Written to disk before returning, so an app kill right after a tap keeps it.
  bool updateMySosFlagsSync({
    required String clientSosId,
    bool? serverExpired,
    bool? resendWanted,
  }) {
    if (!_loaded) return false;
    final current = _myPendingSos;
    if (current == null || current.clientSosId != clientSosId) return false;
    final next = current.copyWith(
      serverExpired: serverExpired,
      resendWanted: resendWanted,
    );
    if (next.serverExpired == current.serverExpired &&
        next.resendWanted == current.resendWanted) {
      return true;
    }
    _myPendingSos = next;
    if (!_persistSync()) unawaited(_persist());
    return true;
  }

  Future<void> updateMySosFlags({
    required String clientSosId,
    bool? serverExpired,
    bool? resendWanted,
  }) async {
    await ensureLoaded();
    final current = _myPendingSos;
    if (current == null || current.clientSosId != clientSosId) return;
    final next = current.copyWith(
      serverExpired: serverExpired,
      resendWanted: resendWanted,
    );
    if (next.serverExpired == current.serverExpired &&
        next.resendWanted == current.resendWanted) {
      return;
    }
    _myPendingSos = next;
    await _persist();
  }

  /// Minimum growth of the owner's packet stamp: one second more than the
  /// mules' supersede window (`kBleSupersedeWindowSec` = 30 s; an alert less
  /// than that above the previous one is dropped as a duplicate).
  static const int kOwnerStampStepSec = 31;

  /// The stamp of the next Bluetooth packet of the phone's own alert:
  /// `max(nowEpochSec, last stamp + 31)`, so every position update supersedes
  /// the previous one at mules, even when the
  /// wall clock is corrected backwards (a mule or the server would take a
  /// newer position for a duplicate otherwise). Stored in the slot. Null when
  /// the slot does not hold [clientSosId] (or any alert when it is omitted).
  Future<int?> nextPacketStamp(int nowEpochSec, {String? clientSosId}) async {
    await ensureLoaded();
    final current = _myPendingSos;
    if (current == null ||
        (clientSosId != null && current.clientSosId != clientSosId)) {
      return null;
    }
    final stamp = math.max(
      nowEpochSec,
      current.packetStampEpochSec + kOwnerStampStepSec,
    );
    _myPendingSos = current.copyWith(lastPacketEpochSec: stamp);
    await _persist();
    return stamp;
  }

  /// Cancel of [clientSosId]: atomically takes it out of the slot (when it is
  /// still there), remembers it as cancelled for 6 h and queues the server
  /// resolve. Returns the queued resolve, or null when [clientSosId] is
  /// neither in the slot nor already queued (mismatch: nothing changes).
  Future<PendingSosResolve?> moveMySosToPendingResolve({
    required String clientSosId,
    int? resolvedEpochSec,
  }) async {
    await ensureLoaded();
    final current = _myPendingSos;
    if (current != null && current.clientSosId == clientSosId) {
      final resolve = _resolveOf(current, resolvedEpochSec: resolvedEpochSec);
      _pendingResolves[clientSosId] = resolve;
      _cancelledSosIds[clientSosId] = _now();
      _myPendingSos = null;
      await _persist();
      return resolve;
    }
    return _pendingResolves[clientSosId];
  }

  /// Remembers that the person cancelled [clientSosId] even when no entry
  /// exists (a server alert adopted from a live summary).
  Future<void> markSosCancelled(String clientSosId) async {
    await ensureLoaded();
    _cancelledSosIds[clientSosId] = _now();
    await _persist();
  }

  /// Queues a resolve for an SOS that is not in the slot (for example one the
  /// server reported while the slot is empty).
  Future<void> addPendingResolve(PendingSosResolve resolve) async {
    await ensureLoaded();
    _pendingResolves[resolve.clientSosId] = resolve;
    _cancelledSosIds[resolve.clientSosId] = _now();
    await _persist();
  }

  /// Drops the pending resolve of [clientSosId] (the server acknowledged it,
  /// does not know the alert, or refused it for good).
  Future<void> clearPendingResolve(String clientSosId) async {
    await ensureLoaded();
    if (_pendingResolves.remove(clientSosId) == null) return;
    await _persist();
  }

  /// Empties the slot, but only while it still holds [clientSosId].
  Future<void> clearMyPendingSos({required String clientSosId}) async {
    await ensureLoaded();
    final current = _myPendingSos;
    if (current == null || current.clientSosId != clientSosId) return;
    _myPendingSos = null;
    await _persist();
  }

  /// Inserts or updates a BLE-received SOS alert in `relayQueue`, deduplicating
  /// by `clientSosId`.
  ///
  /// Returns the stored [RelayedSosEntry], or `null` if rejected (e.g. invalid
  /// hex, mismatched `sosClaimHash`, or already resolved/tombstoned).
  Future<RelayedSosEntry?> upsertRelayedAlert({
    required String clientSosId,
    required String sosClaimHash,
    String? trailId,
    SosReason reason = SosReason.other,
    String message = '',
    String requesterName = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    required int packetEpochSec,
    int hopCount = 0,
  }) async {
    await ensureLoaded();
    final nowSec = _now();
    _pruneExpiredInMemory(nowSec);

    final normId = clientSosId.trim().toLowerCase();
    final normHash = sosClaimHash.trim().toLowerCase();
    if (!_hex16Pattern.hasMatch(normId) || !_hex16Pattern.hasMatch(normHash)) {
      return null;
    }

    // An echo of an alert the person cancelled is never queued again.
    if (_cancelledSosIds.containsKey(normId)) return null;

    final existing = _relayById[normId];
    if (existing != null) {
      if (existing.sosClaimHash != normHash) {
        return null;
      }
      if (existing.isResolved) {
        return null;
      }
      if (packetEpochSec <= existing.packetEpochSec) {
        return existing;
      }
      final updated = existing.copyWith(
        trailId: trailId ?? existing.trailId,
        reason: reason,
        message: message.isNotEmpty ? message : existing.message,
        requesterName: requesterName.isNotEmpty
            ? requesterName
            : existing.requesterName,
        lat: lat,
        lon: lon,
        ele: ele,
        packetEpochSec: packetEpochSec,
        hopCount: hopCount,
        receivedAtEpochSec: nowSec,
        uploadedActiveToServer: false,
      );
      _relayById[normId] = updated;
      await _persist();
      return updated;
    }

    final created = RelayedSosEntry(
      clientSosId: normId,
      sosClaimHash: normHash,
      trailId: trailId,
      reason: reason,
      message: message,
      requesterName: requesterName,
      lat: lat,
      lon: lon,
      ele: ele,
      packetEpochSec: packetEpochSec,
      hopCount: hopCount,
      receivedAtEpochSec: nowSec,
    );
    // A full queue never gives up a live alert for a newer one (see
    // [_makeRelayRoom]): the newcomer is the one that is not stored.
    if (!_makeRelayRoom()) return null;
    _relayById[normId] = created;
    await _persist();
    return created;
  }

  /// Most relayed alerts this phone holds at once. A mule in a crowd must not
  /// grow the outbox file without bound.
  static const int kRelayQueueMax = 200;

  /// Makes room for ONE more entry (queue below [kRelayQueueMax]); false only
  /// when the queue is empty and still full (never in practice).
  ///
  /// Victims, in this order: resolved entries already uploaded (they owe
  /// nothing), other resolved entries, entries whose last `receivedAt` is
  /// older than the hold window ([kSosRelayTtlSec], 24 h), and finally the
  /// active alert heard least recently — each time the oldest `receivedAt`
  /// first. `receivedAt` is reset whenever a newer stamp is heard, and a real
  /// hiker's phone re-stamps its SOS every 10 min, so a genuine nearby SOS is
  /// always among the most recently heard and is never the one given up; a
  /// flood of fake alerts can't lock a new real SOS out of this mule. The
  /// queue (hence the outbox file) never holds more than [kRelayQueueMax]
  /// entries.
  bool _makeRelayRoom() {
    final nowSec = _now();
    while (_relayById.length >= kRelayQueueMax) {
      RelayedSosEntry? victim;
      int rank(RelayedSosEntry e) {
        if (e.isResolved && e.uploadedResolvedToServer) return 0;
        if (e.isResolved) return 1;
        if (nowSec - e.receivedAtEpochSec > kSosRelayTtlSec) return 2;
        return 3;
      }

      for (final e in _relayById.values) {
        final r = rank(e);
        if (victim == null) {
          victim = e;
          continue;
        }
        final vr = rank(victim);
        if (r < vr ||
            (r == vr && e.receivedAtEpochSec < victim.receivedAtEpochSec)) {
          victim = e;
        }
      }
      if (victim == null) return false;
      _relayById.remove(victim.clientSosId);
    }
    return true;
  }

  /// Verifies [sosRevealTokenHex] (`32` hex chars = `16` bytes) against the
  /// stored `sosClaimHash` (or [expectedClaimHashHex]) in constant time and
  /// transitions the entry to `status: 'resolved'` for 4G upload + 6h tombstoning.
  Future<bool> applyVerifiedResolution({
    required String clientSosId,
    required String sosRevealTokenHex,
    required int resolvedEpochSec,
    String? expectedClaimHashHex,
  }) async {
    await ensureLoaded();
    final nowSec = _now();
    _pruneExpiredInMemory(nowSec);

    final normId = clientSosId.trim().toLowerCase();
    final normSecret = sosRevealTokenHex.trim().toLowerCase();
    final secretBytes = tryHexToBytes(normSecret, expectedByteLength: 16);
    if (!_hex16Pattern.hasMatch(normId) || secretBytes == null) {
      return false;
    }

    final existing = _relayById[normId];
    final targetHash =
        existing?.sosClaimHash ?? expectedClaimHashHex?.trim().toLowerCase();
    if (targetHash != null) {
      if (!verifyPreimageHex(normSecret, targetHash)) {
        return false;
      }
    }

    final derivedHash = bytesToHexLower(computeSosClaimHashBytes(secretBytes));
    if (existing != null) {
      _relayById[normId] = existing.copyWith(
        status: 'resolved',
        sosClaimSecret: normSecret,
        packetEpochSec: math.max(existing.packetEpochSec, resolvedEpochSec),
        receivedAtEpochSec: nowSec,
        uploadedResolvedToServer: false,
      );
    } else {
      _relayById[normId] = RelayedSosEntry(
        clientSosId: normId,
        sosClaimHash: derivedHash,
        status: 'resolved',
        sosClaimSecret: normSecret,
        lat: 0.0,
        lon: 0.0,
        packetEpochSec: resolvedEpochSec,
        receivedAtEpochSec: nowSec,
      );
    }
    await _persist();
    return true;
  }

  /// Marks a relayed SOS entry as uploaded to `/api/v1/live/sos/relay` while
  /// keeping its deduplication/tombstone record in `relayQueue` until 6h expiry.
  Future<void> markRelayedUploaded(
    String clientSosId, {
    String? serverSosId,
    bool resolved = false,
  }) async {
    await ensureLoaded();
    final normId = clientSosId.trim().toLowerCase();
    final existing = _relayById[normId];
    if (existing == null) return;
    _relayById[normId] = existing.copyWith(
      serverSosId: serverSosId ?? existing.serverSosId,
      uploadedActiveToServer: resolved ? existing.uploadedActiveToServer : true,
      uploadedResolvedToServer: resolved
          ? true
          : existing.uploadedResolvedToServer,
      lastUploadedAtEpochSec: _now(),
    );
    final resp = _pendingResponderAction;
    if (resp != null &&
        resp.clientSosId == normId &&
        serverSosId != null &&
        serverSosId.isNotEmpty) {
      _pendingResponderAction = resp.copyWith(serverSosId: serverSosId);
    }
    await _persist();
  }

  Future<void> setPendingResponderAction(PendingResponderAction? action) async {
    await ensureLoaded();
    _pendingResponderAction = action;
    await _persist();
  }

  Future<void> attachServerSosIdToResponderAction(
    String clientSosId,
    String serverSosId,
  ) async {
    await ensureLoaded();
    final current = _pendingResponderAction;
    if (current == null) return;
    if (current.clientSosId != clientSosId.trim().toLowerCase()) return;
    _pendingResponderAction = current.copyWith(serverSosId: serverSosId);
    await _persist();
  }

  Future<void> clearPendingResponderAction() async {
    await ensureLoaded();
    if (_pendingResponderAction == null) return;
    _pendingResponderAction = null;
    await _persist();
  }
}

String? _optStr(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

double _numDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : fallback;
  }
  if (raw is String) {
    final d = double.tryParse(raw.trim());
    if (d != null && d.isFinite) return d;
  }
  return fallback;
}

double? _optDouble(Object? raw) {
  if (raw == null) return null;
  if (raw is num) {
    final d = raw.toDouble();
    return d.isFinite ? d : null;
  }
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    final d = double.tryParse(s);
    return (d != null && d.isFinite) ? d : null;
  }
  return null;
}

int _numInt(Object? raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : fallback;
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
}

int? _optInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : null;
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return null;
    return int.tryParse(s);
  }
  return null;
}

bool _boolVal(Object? raw, [bool fallback = false]) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final l = raw.trim().toLowerCase();
    if (l == 'true' || l == '1') return true;
    if (l == 'false' || l == '0') return false;
  }
  return fallback;
}
