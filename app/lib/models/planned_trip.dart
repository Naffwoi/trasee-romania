import 'package:flutter/foundation.dart';

/// Membership state for a participant in a collaborative planned trip (`K4-1`).
enum PlannedTripMemberStatus {
  going,
  invited;

  String get wireValue => name;

  static PlannedTripMemberStatus? tryFromWire(Object? raw) {
    final value = raw?.toString().trim().toLowerCase() ?? '';
    for (final item in PlannedTripMemberStatus.values) {
      if (item.name == value) return item;
    }
    return null;
  }

  static PlannedTripMemberStatus fromWire(
    Object? raw, {
    PlannedTripMemberStatus fallback = PlannedTripMemberStatus.going,
  }) {
    return tryFromWire(raw) ?? fallback;
  }
}

/// Participant in a collaborative planned mountain trip (`K4-1`).
@immutable
class PlannedTripMember {
  const PlannedTripMember({
    required this.tripId,
    required this.displayName,
    this.status = PlannedTripMemberStatus.going,
    this.isOwner = false,
    this.createdAt,
  });

  final String tripId;
  final String displayName;
  final PlannedTripMemberStatus status;
  final bool isOwner;
  final DateTime? createdAt;

  PlannedTripMember copyWith({
    String? tripId,
    String? displayName,
    PlannedTripMemberStatus? status,
    bool? isOwner,
    DateTime? createdAt,
  }) {
    return PlannedTripMember(
      tripId: tripId ?? this.tripId,
      displayName: displayName ?? this.displayName,
      status: status ?? this.status,
      isOwner: isOwner ?? this.isOwner,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'tripId': tripId,
      'displayName': displayName,
      'status': status.wireValue,
      'isOwner': isOwner,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
    };
  }

  static PlannedTripMember fromJson(Map<String, dynamic> json) {
    final name = json['displayName']?.toString().trim() ?? '';
    return PlannedTripMember(
      tripId: json['tripId']?.toString().trim() ?? '',
      displayName: name.isEmpty ? 'Drumeț' : name,
      status: PlannedTripMemberStatus.fromWire(json['status']),
      isOwner: _parseBool(json['isOwner']),
      createdAt: _parseOptionalDate(json['createdAt']),
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlannedTripMember &&
        other.tripId == tripId &&
        other.displayName == displayName &&
        other.status == status &&
        other.isOwner == isOwner &&
        other.createdAt == createdAt;
  }

  @override
  int get hashCode => Object.hash(tripId, displayName, status, isOwner, createdAt);
}

/// Collaborative planned mountain trip with invite code and optional live group (`K4-1`).
@immutable
class PlannedTrip {
  const PlannedTrip({
    required this.id,
    required this.title,
    this.trailId,
    this.massifId,
    required this.startDate,
    required this.endDate,
    required this.inviteCode,
    this.liveGroupCode,
    this.sportMode = 'hiking',
    this.notes = '',
    this.isOwner = false,
    this.members = const <PlannedTripMember>[],
    int? companionsCount,
    this.fromCache = false,
  }) : _companionsCount =
           (companionsCount == null || companionsCount < 0)
               ? null
               : companionsCount;

  final String id;
  final String title;
  final String? trailId;
  final String? massifId;
  final DateTime startDate;
  final DateTime endDate;
  final String inviteCode;
  final String? liveGroupCode;
  final String sportMode;
  final String notes;
  final bool isOwner;
  final List<PlannedTripMember> members;
  final int? _companionsCount;
  final bool fromCache;

  /// Total participants associated with this trip.
  int get companionsCount =>
      members.isNotEmpty ? members.length : (_companionsCount ?? 0);

  /// Returns `true` when the trip has not ended yet relative to [now] (UTC).
  bool isUpcoming(DateTime now) {
    final effectiveEnd = endDate.isBefore(startDate) ? startDate : endDate;
    return !effectiveEnd.toUtc().isBefore(now.toUtc());
  }

  PlannedTrip copyWith({
    String? id,
    String? title,
    String? trailId,
    bool clearTrailId = false,
    String? massifId,
    bool clearMassifId = false,
    DateTime? startDate,
    DateTime? endDate,
    String? inviteCode,
    String? liveGroupCode,
    bool clearLiveGroupCode = false,
    String? sportMode,
    String? notes,
    bool? isOwner,
    List<PlannedTripMember>? members,
    int? companionsCount,
    bool? fromCache,
  }) {
    return PlannedTrip(
      id: id ?? this.id,
      title: title ?? this.title,
      trailId: clearTrailId ? null : (trailId ?? this.trailId),
      massifId: clearMassifId ? null : (massifId ?? this.massifId),
      startDate: startDate ?? this.startDate,
      endDate: endDate ?? this.endDate,
      inviteCode: inviteCode ?? this.inviteCode,
      liveGroupCode: clearLiveGroupCode
          ? null
          : (liveGroupCode ?? this.liveGroupCode),
      sportMode: sportMode ?? this.sportMode,
      notes: notes ?? this.notes,
      isOwner: isOwner ?? this.isOwner,
      members: members ?? this.members,
      companionsCount: companionsCount ?? _companionsCount,
      fromCache: fromCache ?? this.fromCache,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'title': title,
      if (trailId != null) 'trailId': trailId,
      if (massifId != null) 'massifId': massifId,
      'startDate': startDate.toUtc().toIso8601String(),
      'endDate': endDate.toUtc().toIso8601String(),
      'inviteCode': inviteCode,
      if (liveGroupCode != null) 'liveGroupCode': liveGroupCode,
      'sportMode': sportMode,
      'notes': notes,
      'isOwner': isOwner,
      'companionsCount': companionsCount,
      'members': [for (final m in members) m.toJson()],
    };
  }

  static PlannedTrip fromJson(
    Map<String, dynamic> json, {
    bool fromCache = false,
  }) {
    final start =
        _parseOptionalDate(json['startDate']) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final end = _parseOptionalDate(json['endDate']) ?? start;
    final rawMembers = json['members'];
    final parsedMembers = <PlannedTripMember>[];
    if (rawMembers is List) {
      for (final entry in rawMembers) {
        if (entry is Map) {
          parsedMembers.add(
            PlannedTripMember.fromJson(Map<String, dynamic>.from(entry)),
          );
        }
      }
    }
    final rawSport = _cleanOptionalString(json['sportMode']);
    return PlannedTrip(
      id: json['id']?.toString().trim() ?? '',
      title: json['title']?.toString().trim() ?? '',
      trailId: _cleanOptionalString(json['trailId']),
      massifId: _cleanOptionalString(json['massifId']),
      startDate: start,
      endDate: end,
      inviteCode: json['inviteCode']?.toString().trim() ?? '',
      liveGroupCode: _cleanOptionalString(json['liveGroupCode']),
      sportMode: rawSport ?? 'hiking',
      notes: json['notes']?.toString().trim() ?? '',
      isOwner: _parseBool(json['isOwner']),
      members: List<PlannedTripMember>.unmodifiable(parsedMembers),
      companionsCount: _parseOptionalInt(json['companionsCount']),
      fromCache: fromCache,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is PlannedTrip &&
        other.id == id &&
        other.title == title &&
        other.trailId == trailId &&
        other.massifId == massifId &&
        other.startDate == startDate &&
        other.endDate == endDate &&
        other.inviteCode == inviteCode &&
        other.liveGroupCode == liveGroupCode &&
        other.sportMode == sportMode &&
        other.notes == notes &&
        other.isOwner == isOwner &&
        listEquals(other.members, members) &&
        other.companionsCount == companionsCount &&
        other.fromCache == fromCache;
  }

  @override
  int get hashCode => Object.hash(
    id,
    title,
    trailId,
    massifId,
    startDate,
    endDate,
    inviteCode,
    liveGroupCode,
    sportMode,
    notes,
    isOwner,
    Object.hashAll(members),
    companionsCount,
    fromCache,
  );
}

String? _cleanOptionalString(Object? raw) {
  final text = raw?.toString().trim() ?? '';
  return text.isEmpty ? null : text;
}

DateTime? _parseOptionalDate(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toUtc();
}

int? _parseOptionalInt(Object? raw) {
  if (raw == null) return null;
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : null;
  if (raw is String) return int.tryParse(raw.trim());
  return null;
}

bool _parseBool(Object? raw, [bool fallback = false]) {
  if (raw is bool) return raw;
  if (raw is num) return raw != 0;
  if (raw is String) {
    final lower = raw.trim().toLowerCase();
    if (lower == 'true' || lower == '1') return true;
    if (lower == 'false' || lower == '0') return false;
  }
  return fallback;
}
