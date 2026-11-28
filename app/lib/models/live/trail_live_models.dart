import 'dart:convert';
import 'dart:math' as math;

import 'package:hiiko/models/live/trail_live_parse.dart';
import 'package:hiiko/models/live/trail_report_models.dart';
import 'package:hiiko/models/live/trail_sos_models.dart';

export 'package:hiiko/models/live/trail_live_parse.dart';
export 'package:hiiko/models/live/trail_report_models.dart';
export 'package:hiiko/models/live/trail_sos_models.dart';

class TrailLiveSummary {
  const TrailLiveSummary({
    this.trailId,
    required this.activeHikers30m,
    this.reports = const [],
    this.sosAlerts = const [],
    this.envHazards = const [],
    this.hourlyCrowd = const [],
    this.stateHash,
    this.unchanged = false,
  });

  final String? trailId;
  final int activeHikers30m;
  final List<TrailReportModel> reports;
  final List<SosAlertModel> sosAlerts;
  final List<TrailEnvHazardModel> envHazards;
  final List<HourlyCrowdPoint> hourlyCrowd;
  final String? stateHash;
  final bool unchanged;

  TrailLiveSummary copyWith({
    String? trailId,
    int? activeHikers30m,
    List<TrailReportModel>? reports,
    List<SosAlertModel>? sosAlerts,
    List<TrailEnvHazardModel>? envHazards,
    List<HourlyCrowdPoint>? hourlyCrowd,
    String? stateHash,
    bool? unchanged,
  }) {
    return TrailLiveSummary(
      trailId: trailId ?? this.trailId,
      activeHikers30m: activeHikers30m ?? this.activeHikers30m,
      reports: reports ?? this.reports,
      sosAlerts: sosAlerts ?? this.sosAlerts,
      envHazards: envHazards ?? this.envHazards,
      hourlyCrowd: hourlyCrowd ?? this.hourlyCrowd,
      stateHash: stateHash ?? this.stateHash,
      unchanged: unchanged ?? this.unchanged,
    );
  }

  List<TrailReportModel> visibleReports({DateTime? now}) {
    final ts = now ?? DateTime.now();
    return reports.where((r) => r.isVisibleAt(ts)).toList(growable: false);
  }

  /// The phone's own active alert: the server's status decides, never the
  /// phone's clock.
  SosAlertModel? myActiveSos({DateTime? now}) {
    for (final s in sosAlerts) {
      if (s.isMine && s.isActive) return s;
    }
    return null;
  }

  /// Alerts of others still active. [serverClockOffset]: see
  /// [SosAlertModel.isActiveAt].
  List<SosAlertModel> nearbyActiveSos({
    DateTime? now,
    Duration? serverClockOffset,
  }) {
    final ts = now ?? DateTime.now();
    return sosAlerts
        .where(
          (s) =>
              !s.isMine &&
              s.isActiveAt(ts, serverClockOffset: serverClockOffset),
        )
        .toList(growable: false);
  }

  factory TrailLiveSummary.fromJson(Map<String, dynamic> json) {
    final rawReports = json['reports'] ?? json['nearbyReports'];
    final parsedReports = <TrailReportModel>[];
    if (rawReports is List) {
      for (final item in rawReports) {
        if (item is Map) {
          parsedReports.add(
            TrailReportModel.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawSos = json['sosAlerts'] ?? json['activeSosAlerts'];
    final parsedSos = <SosAlertModel>[];
    final seenSosIds = <String>{};
    final seenDedupeKeys = <String>{};
    if (rawSos is List) {
      for (final item in rawSos) {
        if (item is Map) {
          final model = SosAlertModel.fromJson(Map<String, dynamic>.from(item));
          if (model.id.isNotEmpty &&
              !seenSosIds.contains(model.id) &&
              !seenDedupeKeys.contains(model.dedupeKey)) {
            seenSosIds.add(model.id);
            seenDedupeKeys.add(model.dedupeKey);
            parsedSos.add(model);
          }
        }
      }
    }

    final rawMySos = json['myActiveSos'];
    if (rawMySos is Map) {
      final mine = SosAlertModel.fromJson(Map<String, dynamic>.from(rawMySos))
          .copyWith(isMine: true);
      if (mine.id.isNotEmpty &&
          !seenSosIds.contains(mine.id) &&
          !seenDedupeKeys.contains(mine.dedupeKey)) {
        seenSosIds.add(mine.id);
        seenDedupeKeys.add(mine.dedupeKey);
        parsedSos.insert(0, mine);
      }
    }

    final rawEnvHazards = json['envHazards'] ?? json['env_hazards'];
    final parsedEnvHazards = <TrailEnvHazardModel>[];
    if (rawEnvHazards is List) {
      for (final item in rawEnvHazards) {
        if (item is Map) {
          parsedEnvHazards.add(
            TrailEnvHazardModel.fromJson(Map<String, dynamic>.from(item)),
          );
        }
      }
    }

    final rawHourlyCrowd = json['hourlyCrowd'] ?? json['hourly_crowd'];
    final parsedHourlyCrowd = <HourlyCrowdPoint>[];
    if (rawHourlyCrowd is List) {
      for (final item in rawHourlyCrowd) {
        if (item is Map) {
          final map = Map<String, dynamic>.from(item);
          final rawHour = liveParseOptionalInt(map['hour']);
          if (rawHour == null || rawHour < 0 || rawHour > 23) continue;
          parsedHourlyCrowd.add(HourlyCrowdPoint.fromJson(map));
        }
      }
    }

    return TrailLiveSummary(
      trailId: liveParseOptionalString(json['trailId'] ?? json['trail_id']),
      activeHikers30m: math.max(
        0,
        liveParseInt(json['activeHikers30m'] ?? json['active_hikers_30m'], 0),
      ),
      reports: parsedReports,
      sosAlerts: parsedSos,
      envHazards: parsedEnvHazards,
      hourlyCrowd: parsedHourlyCrowd,
      stateHash: liveParseOptionalString(
        json['stateHash'] ?? json['state_hash'],
      ),
      unchanged: liveParseBool(json['unchanged'], false),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'trailId': trailId,
    'activeHikers30m': activeHikers30m,
    'reports': reports.map((r) => r.toJson()).toList(growable: false),
    'sosAlerts': sosAlerts.map((s) => s.toJson()).toList(growable: false),
    if (envHazards.isNotEmpty)
      'envHazards': envHazards.map((h) => h.toJson()).toList(growable: false),
    if (hourlyCrowd.isNotEmpty)
      'hourlyCrowd': hourlyCrowd.map((p) => p.toJson()).toList(growable: false),
    if (stateHash != null) 'stateHash': stateHash,
    if (unchanged) 'unchanged': true,
  };
}

class GroupMemberModel {
  const GroupMemberModel({
    required this.memberId,
    required this.displayName,
    this.colorHex = '#242734',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.accuracy = 15.0,
    this.heading,
    this.speed,
    this.alongTrackM,
    this.inNavigation = false,
    this.isStationary = false,
    this.offTrail = false,
    this.isSelf = false,
    this.updatedAt,
    this.viaBluetooth = false,
    this.bleHopCount = 0,
  });

  final String memberId;
  final String displayName;
  final String colorHex;
  final double lat;
  final double lon;
  final double ele;
  final double accuracy;
  final double? heading;
  final double? speed;
  final double? alongTrackM;
  final bool inNavigation;
  final bool isStationary;
  final bool offTrail;
  final bool isSelf;
  final DateTime? updatedAt;
  final bool viaBluetooth;
  final int bleHopCount;

  String get initials {
    final cleaned = displayName.trim();
    if (cleaned.isEmpty) return 'DR';
    final parts = cleaned
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty)
        .toList(growable: false);
    if (parts.length >= 2) {
      final a = String.fromCharCode(parts[0].runes.first).toUpperCase();
      final b = String.fromCharCode(parts[1].runes.first).toUpperCase();
      return '$a$b';
    }
    final runes = parts.first.runes.toList(growable: false);
    if (runes.length >= 2) {
      return String.fromCharCodes(runes.sublist(0, 2)).toUpperCase();
    }
    return String.fromCharCodes(runes).toUpperCase();
  }

  GroupMemberModel copyWith({
    String? memberId,
    String? displayName,
    String? colorHex,
    double? lat,
    double? lon,
    double? ele,
    double? accuracy,
    double? heading,
    double? speed,
    double? alongTrackM,
    bool? inNavigation,
    bool? isStationary,
    bool? offTrail,
    bool? isSelf,
    DateTime? updatedAt,
    bool? viaBluetooth,
    int? bleHopCount,
  }) {
    return GroupMemberModel(
      memberId: memberId ?? this.memberId,
      displayName: displayName ?? this.displayName,
      colorHex: colorHex ?? this.colorHex,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      accuracy: accuracy ?? this.accuracy,
      heading: heading ?? this.heading,
      speed: speed ?? this.speed,
      alongTrackM: alongTrackM ?? this.alongTrackM,
      inNavigation: inNavigation ?? this.inNavigation,
      isStationary: isStationary ?? this.isStationary,
      offTrail: offTrail ?? this.offTrail,
      isSelf: isSelf ?? this.isSelf,
      updatedAt: updatedAt ?? this.updatedAt,
      viaBluetooth: viaBluetooth ?? this.viaBluetooth,
      bleHopCount: bleHopCount ?? this.bleHopCount,
    );
  }

  factory GroupMemberModel.fromJson(Map<String, dynamic> json) {
    final rawAcc = liveParseDouble(json['accuracy'], 15.0);
    return GroupMemberModel(
      memberId: (json['memberId'] ?? json['member_id'] ?? '').toString().trim(),
      displayName:
          liveParseOptionalString(json['displayName'] ?? json['display_name']) ??
          'Drumeț',
      colorHex:
          liveParseOptionalString(json['colorHex'] ?? json['color_hex']) ??
          '#242734',
      lat: liveParseDouble(json['lat']),
      lon: liveParseDouble(json['lon']),
      ele: liveParseDouble(json['ele']),
      accuracy: rawAcc > 0.0 ? rawAcc : 15.0,
      heading: liveParseOptionalDouble(json['heading']),
      speed: liveParseOptionalDouble(json['speed']),
      alongTrackM: liveParseOptionalDouble(
        json['alongTrackM'] ?? json['along_track_m'],
      ),
      inNavigation: liveParseBool(
        json['inNavigation'] ?? json['in_navigation'],
        false,
      ),
      isStationary: liveParseBool(
        json['stationary'] ?? json['isStationary'] ?? json['is_stationary'],
        false,
      ),
      offTrail: liveParseBool(json['offTrail'] ?? json['off_trail'], false),
      isSelf: liveParseBool(json['isSelf'] ?? json['is_self'], false),
      updatedAt: liveParseOptionalDate(
        json['updatedAt'] ??
            json['updated_at'] ??
            json['lastSeen'] ??
            json['last_seen'],
      ),
      viaBluetooth: liveParseBool(
        json['viaBluetooth'] ?? json['via_bluetooth'],
        false,
      ),
      bleHopCount: liveParseInt(
        json['bleHopCount'] ?? json['ble_hop_count'],
        0,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'memberId': memberId,
    'displayName': displayName,
    'colorHex': colorHex,
    'lat': lat,
    'lon': lon,
    'ele': ele,
    'accuracy': accuracy,
    'heading': heading,
    'speed': speed,
    'alongTrackM': alongTrackM,
    'inNavigation': inNavigation,
    if (isStationary) 'stationary': true,
    if (offTrail) 'offTrail': true,
    'isSelf': isSelf,
    'updatedAt': updatedAt?.toUtc().toIso8601String(),
    if (viaBluetooth) 'viaBluetooth': viaBluetooth,
    if (bleHopCount > 0) 'bleHopCount': bleHopCount,
  };
}

class GroupSessionModel {
  const GroupSessionModel({
    required this.code,
    this.trailId,
    this.expiresAt,
    required this.selfMemberId,
    this.members = const [],
    this.hasMembersSnapshot = true,
    this.isOfflineBleGroup = false,
    this.watchActive = false,
  });

  final String code;
  final String? trailId;
  final DateTime? expiresAt;
  final String selfMemberId;
  final List<GroupMemberModel> members;
  final bool hasMembersSnapshot;
  final bool isOfflineBleGroup;
  final bool watchActive;

  List<GroupMemberModel> get peers => members
      .where((m) => !m.isSelf && m.memberId != selfMemberId)
      .toList(growable: false);

  GroupSessionModel copyWith({
    String? code,
    String? trailId,
    DateTime? expiresAt,
    String? selfMemberId,
    List<GroupMemberModel>? members,
    bool? hasMembersSnapshot,
    bool? isOfflineBleGroup,
    bool? watchActive,
  }) {
    return GroupSessionModel(
      code: code ?? this.code,
      trailId: trailId ?? this.trailId,
      expiresAt: expiresAt ?? this.expiresAt,
      selfMemberId: selfMemberId ?? this.selfMemberId,
      members: members ?? this.members,
      hasMembersSnapshot: hasMembersSnapshot ?? this.hasMembersSnapshot,
      isOfflineBleGroup: isOfflineBleGroup ?? this.isOfflineBleGroup,
      watchActive: watchActive ?? this.watchActive,
    );
  }

  factory GroupSessionModel.fromJson(Map<String, dynamic> json) {
    final source = json['group'] is Map
        ? Map<String, dynamic>.from(json['group'] as Map)
        : json;
    final selfId = (source['selfMemberId'] ?? source['self_member_id'] ?? '')
        .toString()
        .trim();
    final rawMembers = source['members'];
    final parsedMembers = <GroupMemberModel>[];
    if (rawMembers is List) {
      for (final item in rawMembers) {
        if (item is Map) {
          final member = GroupMemberModel.fromJson(
            Map<String, dynamic>.from(item),
          );
          if (member.memberId.isNotEmpty) {
            parsedMembers.add(
              selfId.isNotEmpty && member.memberId == selfId
                  ? member.copyWith(isSelf: true)
                  : member,
            );
          }
        }
      }
    }
    return GroupSessionModel(
      code: (source['code'] ?? source['groupCode'] ?? '')
          .toString()
          .trim()
          .toUpperCase(),
      trailId: liveParseOptionalString(source['trailId'] ?? source['trail_id']),
      expiresAt: liveParseOptionalDate(
        source['expiresAt'] ?? source['expires_at'],
      ),
      selfMemberId: selfId,
      members: parsedMembers,
      hasMembersSnapshot: rawMembers is List,
      isOfflineBleGroup: liveParseBool(
        source['isOfflineBleGroup'] ?? source['is_offline_ble_group'],
        false,
      ),
      watchActive: liveParseBool(
        source['watchActive'] ?? source['watch_active'],
        false,
      ),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'code': code,
    'trailId': trailId,
    'expiresAt': expiresAt?.toUtc().toIso8601String(),
    'selfMemberId': selfMemberId,
    'members': members.map((m) => m.toJson()).toList(growable: false),
    if (!hasMembersSnapshot) 'hasMembersSnapshot': false,
    if (isOfflineBleGroup) 'isOfflineBleGroup': isOfflineBleGroup,
    if (watchActive) 'watchActive': true,
  };
}

class TrailLiveSseEvent {
  const TrailLiveSseEvent({
    required this.type,
    this.eventId,
    this.report,
    this.sos,
    this.envHazard,
    this.groupMember,
    this.leftMemberId,
    this.groupCode,
    this.raw = const {},
  });

  static const String groupMemberUpdate = 'group_member_update';
  static const String groupMemberLeft = 'group_member_left';
  static const String resyncRequired = 'resync_required';
  static const String envHazardAlert = 'env_hazard_alert';

  /// The server's `: keepalive` SSE comment (every ~20 s): the stream is
  /// alive. Carries nothing else.
  static const String keepalive = 'keepalive';

  /// The one keepalive event (a constructor cannot share the name above).
  static const TrailLiveSseEvent keepaliveEvent = TrailLiveSseEvent(
    type: keepalive,
  );

  bool get isKeepalive => type == keepalive;

  final String type;
  final String? eventId;
  final TrailReportModel? report;
  final SosAlertModel? sos;
  final TrailEnvHazardModel? envHazard;
  final GroupMemberModel? groupMember;
  final String? leftMemberId;
  final String? groupCode;
  final Map<String, dynamic> raw;

  TrailLiveSseEvent withResolvedPhotoUrls(String? serverBaseUrl) {
    final cur = report;
    if (cur == null) return this;
    final resolved = cur.withResolvedPhotoUrls(serverBaseUrl);
    if (identical(resolved, cur)) return this;
    return TrailLiveSseEvent(
      type: type,
      eventId: eventId,
      report: resolved,
      sos: sos,
      envHazard: envHazard,
      groupMember: groupMember,
      leftMemberId: leftMemberId,
      groupCode: groupCode,
      raw: raw,
    );
  }

  static TrailLiveSseEvent? tryParse({
    String? eventName,
    String? eventId,
    required String data,
  }) {
    final trimmed = data.trim();
    if (trimmed.isEmpty) return null;
    try {
      final decoded = jsonDecode(trimmed);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);
      final effectiveType =
          liveParseOptionalString(eventName) ??
          liveParseOptionalString(map['type']) ??
          'message';

      TrailReportModel? report;
      SosAlertModel? sos;
      TrailEnvHazardModel? envHazard;
      GroupMemberModel? groupMember;
      String? leftMemberId;
      final groupCode = liveParseOptionalString(
        map['groupCode'] ?? map['group_code'] ?? map['code'],
      )?.toUpperCase();

      if (map['report'] is Map) {
        report = TrailReportModel.fromJson(
          Map<String, dynamic>.from(map['report'] as Map),
        );
      } else if (effectiveType.contains('report') && map.containsKey('id')) {
        report = TrailReportModel.fromJson(map);
      }

      if (map['sos'] is Map) {
        sos = SosAlertModel.fromJson(
          Map<String, dynamic>.from(map['sos'] as Map),
        );
      } else if (effectiveType.contains('sos') && map.containsKey('id')) {
        sos = SosAlertModel.fromJson(map);
      }

      if (map['hazard'] is Map) {
        final parsed = TrailEnvHazardModel.fromJson(
          Map<String, dynamic>.from(map['hazard'] as Map),
        );
        if (parsed.id.isNotEmpty) {
          envHazard = parsed;
        }
      } else if (map['envHazard'] is Map) {
        final parsed = TrailEnvHazardModel.fromJson(
          Map<String, dynamic>.from(map['envHazard'] as Map),
        );
        if (parsed.id.isNotEmpty) {
          envHazard = parsed;
        }
      } else if (effectiveType == envHazardAlert && map.containsKey('id')) {
        final parsed = TrailEnvHazardModel.fromJson(map);
        if (parsed.id.isNotEmpty) {
          envHazard = parsed;
        }
      }

      if (effectiveType == groupMemberUpdate) {
        final rawMember = map['member'] is Map
            ? Map<String, dynamic>.from(map['member'] as Map)
            : map;
        final parsedMember = GroupMemberModel.fromJson(rawMember);
        if (parsedMember.memberId.isNotEmpty) {
          groupMember = parsedMember;
        }
      } else if (effectiveType == groupMemberLeft) {
        leftMemberId = liveParseOptionalString(
          map['memberId'] ?? map['member_id'],
        );
      }

      return TrailLiveSseEvent(
        type: effectiveType,
        eventId: liveParseOptionalString(eventId),
        report: report,
        sos: sos,
        envHazard: envHazard,
        groupMember: groupMember,
        leftMemberId: leftMemberId,
        groupCode: groupCode,
        raw: map,
      );
    } catch (_) {
      return null;
    }
  }
}
