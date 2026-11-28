import 'dart:math' as math;

import 'package:hiiko/models/live/trail_live_parse.dart';

/// The 8 supported trail community report categories (5 temporary Waze alerts +
/// 3 permanent mountain landmarks).
enum TrailReportCategory {
  bear,
  deer,
  shepherdDogs,
  iceMud,
  fallenTreeTerrain,
  snow,
  spring,
  viewpoint,
  shelter;

  String get apiValue => switch (this) {
    TrailReportCategory.bear => 'bear',
    TrailReportCategory.deer => 'deer',
    TrailReportCategory.shepherdDogs => 'shepherd_dogs',
    TrailReportCategory.iceMud => 'ice_mud',
    TrailReportCategory.fallenTreeTerrain => 'fallen_tree_terrain',
    TrailReportCategory.snow => 'snow',
    TrailReportCategory.spring => 'spring',
    TrailReportCategory.viewpoint => 'viewpoint',
    TrailReportCategory.shelter => 'shelter',
  };

  static TrailReportCategory fromApi(String? raw) => switch (raw?.trim()) {
    'bear' => TrailReportCategory.bear,
    'deer' => TrailReportCategory.deer,
    'shepherd_dogs' => TrailReportCategory.shepherdDogs,
    'ice_mud' => TrailReportCategory.iceMud,
    'fallen_tree_terrain' => TrailReportCategory.fallenTreeTerrain,
    'snow' => TrailReportCategory.snow,
    'spring' => TrailReportCategory.spring,
    'viewpoint' => TrailReportCategory.viewpoint,
    'shelter' => TrailReportCategory.shelter,
    _ => TrailReportCategory.fallenTreeTerrain,
  };

  bool get isPermanent => switch (this) {
    TrailReportCategory.spring ||
    TrailReportCategory.viewpoint ||
    TrailReportCategory.shelter => true,
    _ => false,
  };

  String get defaultKind => switch (this) {
    TrailReportCategory.deer => 'wildlife_good',
    TrailReportCategory.spring ||
    TrailReportCategory.viewpoint ||
    TrailReportCategory.shelter => 'landmark_permanent',
    _ => 'hazard',
  };

  bool get isHazard => defaultKind == 'hazard';

  /// Default time-to-live window for temporary alerts (`null` for permanent landmarks).
  Duration? get defaultTtl => switch (this) {
    TrailReportCategory.bear => const Duration(hours: 3),
    TrailReportCategory.deer => const Duration(hours: 3),
    TrailReportCategory.shepherdDogs => const Duration(hours: 24),
    TrailReportCategory.iceMud => const Duration(hours: 48),
    TrailReportCategory.fallenTreeTerrain => const Duration(days: 14),
    TrailReportCategory.snow => const Duration(hours: 72),
    TrailReportCategory.spring ||
    TrailReportCategory.viewpoint ||
    TrailReportCategory.shelter => null,
  };

  /// Lock-screen / OS notification fallback glyph only.
  /// Never render this in the app UI — use `ReportCategoryIcon` instead.
  String get emoji => switch (this) {
    TrailReportCategory.bear => '🐻',
    TrailReportCategory.deer => '🦌',
    TrailReportCategory.shepherdDogs => '🐕',
    TrailReportCategory.iceMud => '🧊',
    TrailReportCategory.fallenTreeTerrain => '🌲',
    TrailReportCategory.snow => '❄️',
    TrailReportCategory.spring => '💧',
    TrailReportCategory.viewpoint => '📸',
    TrailReportCategory.shelter => '🛖',
  };

  String label({required bool isRo}) => switch (this) {
    TrailReportCategory.bear => isRo ? 'Urs pe traseu' : 'Bear spotted',
    TrailReportCategory.deer => isRo ? 'Căprioare' : 'Deer spotted',
    TrailReportCategory.shepherdDogs =>
      isRo ? 'Câini la stână' : 'Shepherd dogs',
    TrailReportCategory.iceMud => isRo ? 'Gheață / Noroi' : 'Ice / Mud',
    TrailReportCategory.fallenTreeTerrain =>
      isRo ? 'Teren cu probleme / Copac căzut' : 'Fallen tree / Bad terrain',
    TrailReportCategory.snow => isRo ? 'Zăpadă' : 'Snow',
    TrailReportCategory.spring => isRo ? 'Izvor' : 'Water spring',
    TrailReportCategory.viewpoint => isRo ? 'Belvedere' : 'Viewpoint',
    TrailReportCategory.shelter => isRo ? 'Refugiu' : 'Mountain shelter',
  };

  String ttlBadgeLabel({required bool isRo}) => switch (this) {
    TrailReportCategory.bear || TrailReportCategory.deer => '3h',
    TrailReportCategory.shepherdDogs => '24h',
    TrailReportCategory.iceMud => '48h',
    TrailReportCategory.snow => isRo ? '3 zile' : '72h',
    TrailReportCategory.fallenTreeTerrain => isRo ? '14 zile' : '14d',
    TrailReportCategory.spring ||
    TrailReportCategory.viewpoint ||
    TrailReportCategory.shelter => isRo ? 'Permanent' : 'Permanent',
  };

  static const List<TrailReportCategory> temporaryCategories = [
    TrailReportCategory.bear,
    TrailReportCategory.shepherdDogs,
    TrailReportCategory.fallenTreeTerrain,
    TrailReportCategory.iceMud,
    TrailReportCategory.snow,
    TrailReportCategory.deer,
  ];

  static const List<TrailReportCategory> permanentCategories = [
    TrailReportCategory.spring,
    TrailReportCategory.viewpoint,
    TrailReportCategory.shelter,
  ];
}

enum TrailReportVoteType {
  confirm,
  dismiss,
  seasonalOk,
  seasonalDry,
  spam;

  String get apiValue => switch (this) {
    TrailReportVoteType.confirm => 'confirm',
    TrailReportVoteType.dismiss => 'dismiss',
    TrailReportVoteType.seasonalOk => 'seasonal_ok',
    TrailReportVoteType.seasonalDry => 'seasonal_dry',
    TrailReportVoteType.spam => 'spam',
  };
}

class TrailReportModel {
  const TrailReportModel({
    required this.id,
    this.trailId,
    required this.category,
    required this.kind,
    required this.isPermanent,
    this.conditionStatus = 'active',
    this.note = '',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.alongTrackM,
    this.photoUrl,
    this.photoThumbUrl,
    this.photoVerified = false,
    this.confirmCount = 1,
    this.dismissCount = 0,
    this.createdAt,
    this.lastConfirmedAt,
    this.expiresAt,
  });

  final String id;
  final String? trailId;
  final TrailReportCategory category;
  final String kind;
  final bool isPermanent;
  final String conditionStatus;
  final String note;
  final double lat;
  final double lon;
  final double ele;
  final double? alongTrackM;
  final String? photoUrl;
  final String? photoThumbUrl;
  final bool photoVerified;
  final int confirmCount;
  final int dismissCount;
  final DateTime? createdAt;
  final DateTime? lastConfirmedAt;
  final DateTime? expiresAt;

  bool get isDryOrClosed => conditionStatus == 'dry_or_closed';

  bool isVisibleAt(DateTime now) {
    if (conditionStatus == 'resolved' || conditionStatus == 'spam_hidden') {
      return false;
    }
    if (isPermanent) return true;
    final exp = expiresAt;
    if (exp != null && !exp.isAfter(now.toUtc())) {
      return false;
    }
    return true;
  }

  int? minutesSinceLastConfirmation(DateTime now) {
    final anchor = lastConfirmedAt ?? createdAt;
    if (anchor == null) return null;
    final diff = now.toUtc().difference(anchor.toUtc()).inMinutes;
    return math.max(0, diff);
  }

  String confirmedAgoLabel(DateTime now, {required bool isRo}) {
    final mins = minutesSinceLastConfirmation(now);
    if (mins == null || mins < 1) {
      return isRo ? 'Confirmat chiar acum' : 'Confirmed just now';
    }
    if (mins < 60) {
      return isRo ? 'Confirmat acum $mins min' : 'Confirmed $mins min ago';
    }
    final hours = mins ~/ 60;
    if (hours < 24) {
      return isRo ? 'Confirmat acum $hours h' : 'Confirmed ${hours}h ago';
    }
    final days = hours ~/ 24;
    return isRo ? 'Confirmat acum $days zile' : 'Confirmed ${days}d ago';
  }

  /// Applies optimistic local vote rules matching the Go `/live/reports/{id}/vote`
  /// lifecycle (including extending `expiresAt` on `confirm` for temporary alerts).
  TrailReportModel applyLocalVote(TrailReportVoteType vote, {DateTime? now}) {
    final ts = (now ?? DateTime.now()).toUtc();
    switch (vote) {
      case TrailReportVoteType.confirm:
        DateTime? nextExpires = expiresAt;
        if (!isPermanent) {
          final ttl = category.defaultTtl;
          if (ttl != null) {
            final candidate = ts.add(ttl);
            if (nextExpires == null || candidate.isAfter(nextExpires)) {
              nextExpires = candidate;
            }
          }
        } else {
          nextExpires = null;
        }
        return copyWith(
          confirmCount: confirmCount + 1,
          lastConfirmedAt: ts,
          expiresAt: nextExpires,
          clearExpiresAt: isPermanent,
        );
      case TrailReportVoteType.dismiss:
        if (isPermanent) return this;
        final nextDismiss = dismissCount + 1;
        final shouldResolve =
            nextDismiss >= 3 || (nextDismiss - confirmCount) >= 2;
        return copyWith(
          dismissCount: nextDismiss,
          conditionStatus: shouldResolve ? 'resolved' : conditionStatus,
        );
      case TrailReportVoteType.seasonalOk:
        return copyWith(
          conditionStatus: 'active',
          lastConfirmedAt: ts,
          clearExpiresAt: isPermanent,
        );
      case TrailReportVoteType.seasonalDry:
        return copyWith(
          conditionStatus: 'dry_or_closed',
          lastConfirmedAt: ts,
          clearExpiresAt: isPermanent,
        );
      case TrailReportVoteType.spam:
        return copyWith(conditionStatus: 'spam_hidden');
    }
  }

  TrailReportModel copyWith({
    String? id,
    String? trailId,
    TrailReportCategory? category,
    String? kind,
    bool? isPermanent,
    String? conditionStatus,
    String? note,
    double? lat,
    double? lon,
    double? ele,
    double? alongTrackM,
    String? photoUrl,
    String? photoThumbUrl,
    bool? photoVerified,
    int? confirmCount,
    int? dismissCount,
    DateTime? createdAt,
    DateTime? lastConfirmedAt,
    DateTime? expiresAt,
    bool clearExpiresAt = false,
  }) {
    return TrailReportModel(
      id: id ?? this.id,
      trailId: trailId ?? this.trailId,
      category: category ?? this.category,
      kind: kind ?? this.kind,
      isPermanent: isPermanent ?? this.isPermanent,
      conditionStatus: conditionStatus ?? this.conditionStatus,
      note: note ?? this.note,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      alongTrackM: alongTrackM ?? this.alongTrackM,
      photoUrl: photoUrl ?? this.photoUrl,
      photoThumbUrl: photoThumbUrl ?? this.photoThumbUrl,
      photoVerified: photoVerified ?? this.photoVerified,
      confirmCount: confirmCount ?? this.confirmCount,
      dismissCount: dismissCount ?? this.dismissCount,
      createdAt: createdAt ?? this.createdAt,
      lastConfirmedAt: lastConfirmedAt ?? this.lastConfirmedAt,
      expiresAt: clearExpiresAt ? null : (expiresAt ?? this.expiresAt),
    );
  }

  TrailReportModel withResolvedPhotoUrls(String? serverBaseUrl) {
    final resolvedPhoto =
        resolveLivePhotoUrl(photoUrl, serverBaseUrl: serverBaseUrl) ?? photoUrl;
    final resolvedThumb =
        resolveLivePhotoUrl(photoThumbUrl, serverBaseUrl: serverBaseUrl) ??
        photoThumbUrl;
    if (resolvedPhoto == photoUrl && resolvedThumb == photoThumbUrl) {
      return this;
    }
    return copyWith(photoUrl: resolvedPhoto, photoThumbUrl: resolvedThumb);
  }

  factory TrailReportModel.fromJson(Map<String, dynamic> json) {
    final category = TrailReportCategory.fromApi(
      (json['category'] as Object?)?.toString(),
    );
    final isPermanent = json.containsKey('isPermanent')
        ? liveParseBool(json['isPermanent'], category.isPermanent)
        : (json.containsKey('is_permanent')
              ? liveParseBool(json['is_permanent'], category.isPermanent)
              : category.isPermanent);
    final rawExpires = json['expiresAt'] ?? json['expires_at'];
    return TrailReportModel(
      id: (json['id'] ?? '').toString(),
      trailId: liveParseOptionalString(json['trailId'] ?? json['trail_id']),
      category: category,
      kind: liveParseOptionalString(json['kind']) ?? category.defaultKind,
      isPermanent: isPermanent,
      conditionStatus:
          liveParseOptionalString(
            json['conditionStatus'] ?? json['condition_status'],
          ) ??
          'active',
      note: (json['note'] ?? '').toString(),
      lat: liveParseDouble(json['lat']),
      lon: liveParseDouble(json['lon']),
      ele: liveParseDouble(json['ele']),
      alongTrackM: liveParseOptionalDouble(
        json['alongTrackM'] ?? json['along_track_m'],
      ),
      photoUrl: liveParseOptionalString(json['photoUrl'] ?? json['photo_url']),
      photoThumbUrl: liveParseOptionalString(
        json['photoThumbUrl'] ?? json['photo_thumb_url'],
      ),
      photoVerified: liveParseBool(
        json['photoVerified'] ?? json['photo_verified'],
        false,
      ),
      confirmCount: liveParseInt(
        json['confirmCount'] ?? json['confirm_count'],
        1,
      ),
      dismissCount: liveParseInt(
        json['dismissCount'] ?? json['dismiss_count'],
        0,
      ),
      createdAt: liveParseOptionalDate(json['createdAt'] ?? json['created']),
      lastConfirmedAt: liveParseOptionalDate(
        json['lastConfirmedAt'] ?? json['last_confirmed_at'],
      ),
      expiresAt: isPermanent ? null : liveParseOptionalDate(rawExpires),
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
    'id': id,
    'trailId': trailId,
    'category': category.apiValue,
    'kind': kind,
    'isPermanent': isPermanent,
    'conditionStatus': conditionStatus,
    'note': note,
    'lat': lat,
    'lon': lon,
    'ele': ele,
    'alongTrackM': alongTrackM,
    if (photoUrl != null) 'photoUrl': photoUrl,
    if (photoThumbUrl != null) 'photoThumbUrl': photoThumbUrl,
    'photoVerified': photoVerified,
    'confirmCount': confirmCount,
    'dismissCount': dismissCount,
    'createdAt': createdAt?.toUtc().toIso8601String(),
    'lastConfirmedAt': lastConfirmedAt?.toUtc().toIso8601String(),
    'expiresAt': isPermanent ? null : expiresAt?.toUtc().toIso8601String(),
  };
}
