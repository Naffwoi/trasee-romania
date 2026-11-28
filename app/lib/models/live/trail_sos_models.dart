import 'dart:math' as math;

import 'package:hiiko/models/live/trail_live_parse.dart';

enum SosReason {
  lost,
  injury,
  exhaustion,
  other;

  String get apiValue => switch (this) {
    SosReason.lost => 'lost',
    SosReason.injury => 'injury',
    SosReason.exhaustion => 'exhaustion',
    SosReason.other => 'other',
  };

  static SosReason fromApi(String? raw) => switch (raw?.trim()) {
    'lost' => SosReason.lost,
    'injury' => SosReason.injury,
    'exhaustion' => SosReason.exhaustion,
    _ => SosReason.other,
  };

  String label({required bool isRo}) => switch (this) {
    SosReason.lost => isRo ? 'Rătăcit pe munte' : 'Lost on trail',
    SosReason.injury => isRo ? 'Accidentare' : 'Injury',
    SosReason.exhaustion =>
      isRo ? 'Epuizare / Fără apă' : 'Exhaustion / Out of water',
    SosReason.other => isRo ? 'Altă urgență' : 'Other emergency',
  };
}

/// An alert whose hiker gave no sign for longer than this is highlighted.
const Duration kSosStaleSignAfter = Duration(hours: 1);

class SosAlertModel {
  const SosAlertModel({
    required this.id,
    this.clientSosId,
    this.trailId,
    this.status = 'active',
    this.reason = SosReason.other,
    this.message = '',
    this.requesterName = '',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.responderCount = 0,
    this.nearestEtaSec,
    this.nearestDistanceM,
    this.isMine = false,
    this.amResponding = false,
    this.createdAt,
    this.expiresAt,
    this.lastSeenAt,
    this.updatedAt,
    this.viaBluetooth = false,
    this.bleHopCount = 0,
    this.bleAckCount = 0,
    this.bleServerConfirmed = false,
    this.bleNearestEtaMin,
    this.bleNearestDistanceM,
    this.localClaimSecret,
    this.locationAgeSec,
  });

  final String id;
  final String? clientSosId;
  final String? trailId;
  final String status;
  final SosReason reason;
  final String message;
  final String requesterName;
  final double lat;
  final double lon;
  final double ele;
  final int responderCount;
  final int? nearestEtaSec;
  final double? nearestDistanceM;
  final bool isMine;
  final bool amResponding;
  final DateTime? createdAt;
  final DateTime? expiresAt;

  /// Last sign of life of the hiker, in SERVER time (RFC3339 `lastSeenAt`):
  /// the last create, owner position update, owner re-activation or relay with
  /// a newer packet stamp. Null on records from servers that do not send it.
  final DateTime? lastSeenAt;
  final DateTime? updatedAt;
  final bool viaBluetooth;
  final int bleHopCount;
  final int bleAckCount;
  final bool bleServerConfirmed;
  final int? bleNearestEtaMin;
  final double? bleNearestDistanceM;
  final String? localClaimSecret;
  final int? locationAgeSec;

  bool get hasLocation =>
      lat.isFinite &&
      lon.isFinite &&
      lat.abs() <= 90 &&
      lon.abs() <= 180 &&
      !(lat == 0.0 && lon == 0.0);

  String get dedupeKey {
    final cid = clientSosId;
    return (cid != null && cid.isNotEmpty) ? 'csos:$cid' : 'id:$id';
  }

  int get effectiveResponderCount => math.max(responderCount, bleAckCount);

  /// The best known time of the last sign of life (server time):
  /// `lastSeenAt`, else `updatedAt`, else `createdAt`.
  DateTime? get lastSignAt => lastSeenAt ?? updatedAt ?? createdAt;

  /// How long ago the last sign of life was, measured on an estimate of the
  /// SERVER's clock (`now + serverClockOffset`, see [isActiveAt]) so a wrong
  /// phone clock does not show a wrong age. Never negative; null when the
  /// record carries no time at all.
  Duration? lastSignAge(DateTime now, {Duration? serverClockOffset}) {
    final at = lastSignAt;
    if (at == null) return null;
    final serverNow = now.toUtc().add(serverClockOffset ?? Duration.zero);
    final age = serverNow.difference(at.toUtc());
    return age.isNegative ? Duration.zero : age;
  }

  /// No sign of life for more than [kSosStaleSignAfter]: rescuers should see
  /// the alert highlighted (the hiker may no longer be able to move or the
  /// phone may be out of coverage).
  bool isSignStale(DateTime now, {Duration? serverClockOffset}) {
    final age = lastSignAge(now, serverClockOffset: serverClockOffset);
    return age != null && age > kSosStaleSignAfter;
  }

  /// Whether the server calls the alert active. The phone's own clock never
  /// decides: it can be hours wrong. This is what the OWNER of an alert uses.
  bool get isActive => status == 'active';

  /// The server let the alert lapse by itself. Never a rescue: the owner keeps
  /// advertising and may resend it.
  bool get isExpired => status == 'expired';

  /// Closed by a person (`resolved` / `cancelled`): the only statuses that end
  /// the owner's alert on the phone.
  bool get isClosed => status == 'resolved' || status == 'cancelled';

  /// [isActive], and for a responder's view also not past `expiresAt` -- but
  /// only measured against an estimate of the SERVER's time:
  /// `now + serverClockOffset` ([serverClockOffset] is server time minus the
  /// phone's, from the HTTP `Date` header). Without an offset the expiry is not
  /// checked: the server's status decides.
  /// An SOS stays active until someone closes it: the server never ends one
  /// by time, so neither does the app. A legacy `expiresAt` in the past must
  /// not hide a still-active alert from rescuers. [now] and
  /// [serverClockOffset] are kept for callers; status alone decides.
  bool isActiveAt(DateTime now, {Duration? serverClockOffset}) => isActive;

  SosAlertModel copyWith({
    String? id,
    String? clientSosId,
    String? trailId,
    String? status,
    SosReason? reason,
    String? message,
    String? requesterName,
    double? lat,
    double? lon,
    double? ele,
    int? responderCount,
    int? nearestEtaSec,
    double? nearestDistanceM,
    bool? isMine,
    bool? amResponding,
    DateTime? createdAt,
    DateTime? expiresAt,
    DateTime? lastSeenAt,
    DateTime? updatedAt,
    bool? viaBluetooth,
    int? bleHopCount,
    int? bleAckCount,
    bool? bleServerConfirmed,
    int? bleNearestEtaMin,
    double? bleNearestDistanceM,
    String? localClaimSecret,
    int? locationAgeSec,
  }) {
    return SosAlertModel(
      id: id ?? this.id,
      clientSosId: clientSosId ?? this.clientSosId,
      trailId: trailId ?? this.trailId,
      status: status ?? this.status,
      reason: reason ?? this.reason,
      message: message ?? this.message,
      requesterName: requesterName ?? this.requesterName,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      responderCount: responderCount ?? this.responderCount,
      nearestEtaSec: nearestEtaSec ?? this.nearestEtaSec,
      nearestDistanceM: nearestDistanceM ?? this.nearestDistanceM,
      isMine: isMine ?? this.isMine,
      amResponding: amResponding ?? this.amResponding,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      lastSeenAt: lastSeenAt ?? this.lastSeenAt,
      updatedAt: updatedAt ?? this.updatedAt,
      viaBluetooth: viaBluetooth ?? this.viaBluetooth,
      bleHopCount: bleHopCount ?? this.bleHopCount,
      bleAckCount: bleAckCount ?? this.bleAckCount,
      bleServerConfirmed: bleServerConfirmed ?? this.bleServerConfirmed,
      bleNearestEtaMin: bleNearestEtaMin ?? this.bleNearestEtaMin,
      bleNearestDistanceM: bleNearestDistanceM ?? this.bleNearestDistanceM,
      localClaimSecret: localClaimSecret ?? this.localClaimSecret,
      locationAgeSec: locationAgeSec ?? this.locationAgeSec,
    );
  }

  factory SosAlertModel.fromJson(Map<String, dynamic> json) {
    final rawNearestEta = liveParseOptionalInt(
      json['nearestEtaSec'] ?? json['nearest_eta_sec'],
    );
    final rawNearestDist = liveParseOptionalDouble(
      json['nearestDistanceM'] ?? json['nearest_distance_m'],
    );
    final rawClientSosId = liveParseOptionalString(
      json['clientSosId'] ?? json['client_sos_id'],
    )?.toLowerCase();
    return SosAlertModel(
      id: (json['id'] ?? '').toString(),
      clientSosId: rawClientSosId,
      trailId: liveParseOptionalString(json['trailId'] ?? json['trail_id']),
      status:
          liveParseOptionalString(json['status'])?.toLowerCase() ?? 'active',
      reason: SosReason.fromApi((json['reason'] as Object?)?.toString()),
      message: (json['message'] ?? '').toString(),
      requesterName: (json['requesterName'] ?? json['requester_name'] ?? '')
          .toString(),
      lat: liveParseDouble(json['lat']),
      lon: liveParseDouble(json['lon']),
      ele: liveParseDouble(json['ele']),
      responderCount: liveParseInt(
        json['responderCount'] ?? json['responder_count'],
        0,
      ),
      nearestEtaSec: (rawNearestEta != null && rawNearestEta > 0)
          ? rawNearestEta
          : null,
      nearestDistanceM: (rawNearestDist != null && rawNearestDist > 0)
          ? rawNearestDist
          : null,
      isMine: liveParseBool(json['isMine'] ?? json['is_mine']),
      amResponding: liveParseBool(
        json['amResponding'] ?? json['am_responding'],
      ),
      createdAt: liveParseOptionalDate(json['createdAt'] ?? json['created']),
      expiresAt: liveParseOptionalDate(
        json['expiresAt'] ?? json['expires_at'],
      ),
      lastSeenAt: liveParseOptionalDate(
        json['lastSeenAt'] ?? json['last_seen_at'],
      ),
      updatedAt: liveParseOptionalDate(
        json['updatedAt'] ?? json['updated_at'],
      ),
      viaBluetooth: liveParseBool(
        json['viaBluetooth'] ?? json['via_bluetooth'],
      ),
      bleHopCount: liveParseInt(
        json['bleHopCount'] ?? json['ble_hop_count'],
        0,
      ),
      bleAckCount: liveParseInt(
        json['bleAckCount'] ?? json['ble_ack_count'],
        0,
      ),
      bleServerConfirmed: liveParseBool(
        json['bleServerConfirmed'] ?? json['ble_server_confirmed'],
      ),
      bleNearestEtaMin: liveParseOptionalInt(
        json['bleNearestEtaMin'] ?? json['ble_nearest_eta_min'],
      ),
      bleNearestDistanceM: liveParseOptionalDouble(
        json['bleNearestDistanceM'] ?? json['ble_nearest_distance_m'],
      ),
      locationAgeSec: liveParseOptionalInt(
        json['locationAgeSec'] ?? json['location_age_sec'],
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (clientSosId != null) 'clientSosId': clientSosId,
    'trailId': trailId,
    'status': status,
    'reason': reason.apiValue,
    'message': message,
    'requesterName': requesterName,
    'lat': lat,
    'lon': lon,
    'ele': ele,
    'responderCount': responderCount,
    'nearestEtaSec': nearestEtaSec,
    'nearestDistanceM': nearestDistanceM,
    'isMine': isMine,
    'amResponding': amResponding,
    'createdAt': createdAt?.toUtc().toIso8601String(),
    'expiresAt': expiresAt?.toUtc().toIso8601String(),
    if (lastSeenAt != null) 'lastSeenAt': lastSeenAt!.toUtc().toIso8601String(),
    if (updatedAt != null) 'updatedAt': updatedAt!.toUtc().toIso8601String(),
    if (viaBluetooth) 'viaBluetooth': viaBluetooth,
    if (bleHopCount > 0) 'bleHopCount': bleHopCount,
    if (bleAckCount > 0) 'bleAckCount': bleAckCount,
    if (bleServerConfirmed) 'bleServerConfirmed': bleServerConfirmed,
    if (bleNearestEtaMin != null) 'bleNearestEtaMin': bleNearestEtaMin,
    if (bleNearestDistanceM != null) 'bleNearestDistanceM': bleNearestDistanceM,
    if (locationAgeSec != null) 'locationAgeSec': locationAgeSec,
  };
}

class TrailEnvHazardModel {
  const TrailEnvHazardModel({
    required this.id,
    this.source = '',
    this.hazardType = 'wildfire',
    this.severity = 'warning',
    this.title = '',
    this.lat,
    this.lon,
    this.radiusM,
    this.detectedAt,
    this.expiresAt,
  });

  final String id;
  final String source;
  final String hazardType;
  final String severity;
  final String title;
  final double? lat;
  final double? lon;
  final double? radiusM;
  final DateTime? detectedAt;
  final DateTime? expiresAt;

  bool isVisibleAt(DateTime now) {
    final exp = expiresAt;
    if (exp != null && !exp.isAfter(now.toUtc())) {
      return false;
    }
    return true;
  }

  factory TrailEnvHazardModel.fromJson(Map<String, dynamic> json) {
    return TrailEnvHazardModel(
      id: (json['id'] ?? '').toString(),
      source: (json['source'] ?? '').toString().trim(),
      hazardType:
          liveParseOptionalString(json['hazardType'] ?? json['hazard_type']) ??
          'wildfire',
      severity: liveParseOptionalString(json['severity']) ?? 'warning',
      title: (json['title'] ?? '').toString().trim(),
      lat: liveParseOptionalDouble(json['lat']),
      lon: liveParseOptionalDouble(json['lon']),
      radiusM: liveParseOptionalDouble(json['radiusM'] ?? json['radius_m']),
      detectedAt: liveParseOptionalDate(
        json['detectedAt'] ?? json['detected_at'],
      ),
      expiresAt: liveParseOptionalDate(json['expiresAt'] ?? json['expires_at']),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    if (source.isNotEmpty) 'source': source,
    'hazardType': hazardType,
    'severity': severity,
    'title': title,
    if (lat != null) 'lat': lat,
    if (lon != null) 'lon': lon,
    if (radiusM != null) 'radiusM': radiusM,
    if (detectedAt != null) 'detectedAt': detectedAt!.toUtc().toIso8601String(),
    if (expiresAt != null) 'expiresAt': expiresAt!.toUtc().toIso8601String(),
  };
}

class HourlyCrowdPoint {
  const HourlyCrowdPoint({
    required this.hour,
    required this.avgHikers,
  });

  final int hour;
  final int avgHikers;

  HourlyCrowdPoint copyWith({
    int? hour,
    int? avgHikers,
  }) {
    return HourlyCrowdPoint(
      hour: hour ?? this.hour,
      avgHikers: avgHikers ?? this.avgHikers,
    );
  }

  factory HourlyCrowdPoint.fromJson(Map<String, dynamic> json) {
    final parsedHour = liveParseInt(json['hour'], 0).clamp(0, 23);
    final parsedAvg = math.max(
      0,
      liveParseInt(json['avgHikers'] ?? json['avg_hikers'], 0),
    );
    return HourlyCrowdPoint(
      hour: parsedHour,
      avgHikers: parsedAvg,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'hour': hour,
    'avgHikers': avgHikers,
  };

  @override
  bool operator ==(Object other) =>
      other is HourlyCrowdPoint &&
      other.hour == hour &&
      other.avgHikers == avgHikers;

  @override
  int get hashCode => Object.hash(hour, avgHikers);
}
