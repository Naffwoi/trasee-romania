import 'package:hiiko/models/live/trail_live_models.dart'
    show resolveLivePhotoUrl;

/// Minimum word count required for a community highlight tip (`DJ-10`).
const int kMinHighlightTipWords = 4;

/// Maximum rune length allowed for a community highlight tip (`CJ-8`).
const int kMaxHighlightTipRunes = 280;

/// Counts whitespace-separated words in [tip], matching Go's `strings.Fields`.
int countHighlightTipWords(String tip) {
  final trimmed = tip.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
}

/// Validates [tip] against the `>= 4` words and `<= 280` rune bounds (`DJ-10`).
bool isValidHighlightTip(String tip) {
  final trimmed = tip.trim();
  if (countHighlightTipWords(trimmed) < kMinHighlightTipWords) return false;
  return trimmed.runes.length <= kMaxHighlightTipRunes;
}

DateTime? _parseOptionalDate(Object? raw) {
  if (raw == null) return null;
  if (raw is DateTime) return raw.toUtc();
  final text = raw.toString().trim();
  if (text.isEmpty) return null;
  return DateTime.tryParse(text)?.toUtc();
}

String _parseString(Object? raw, [String fallback = '']) {
  if (raw == null) return fallback;
  return raw.toString().trim();
}

String? _parseOptionalString(Object? raw) {
  if (raw == null) return null;
  final text = raw.toString().trim();
  return text.isEmpty ? null : text;
}

double _parseDouble(Object? raw, [double fallback = 0.0]) {
  if (raw is num) {
    final v = raw.toDouble();
    return v.isFinite ? v : fallback;
  }
  if (raw is String) {
    final v = double.tryParse(raw.trim());
    if (v != null && v.isFinite) return v;
  }
  return fallback;
}

int _parseInt(Object? raw, [int fallback = 0]) {
  if (raw is int) return raw;
  if (raw is num) return raw.isFinite ? raw.round() : fallback;
  if (raw is String) return int.tryParse(raw.trim()) ?? fallback;
  return fallback;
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

/// Geometry kind of a [TrailHighlight].
enum TrailHighlightKind {
  point,
  segment;

  String get wireValue => switch (this) {
    TrailHighlightKind.point => 'point',
    TrailHighlightKind.segment => 'segment',
  };

  static TrailHighlightKind fromWire(Object? raw) {
    return switch (_parseString(raw).toLowerCase()) {
      'segment' => TrailHighlightKind.segment,
      _ => TrailHighlightKind.point,
    };
  }
}

/// Semantic category of a [TrailHighlight] (`CJ-8`).
enum HighlightCategory {
  summit,
  viewpoint,
  spring,
  shelter,
  scrambling,
  exposedRidge,
  photoSpot,
  hazard;

  String get wireValue => switch (this) {
    HighlightCategory.summit => 'summit',
    HighlightCategory.viewpoint => 'viewpoint',
    HighlightCategory.spring => 'spring',
    HighlightCategory.shelter => 'shelter',
    HighlightCategory.scrambling => 'scrambling',
    HighlightCategory.exposedRidge => 'exposed_ridge',
    HighlightCategory.photoSpot => 'photo_spot',
    HighlightCategory.hazard => 'hazard',
  };

  static HighlightCategory fromWire(Object? raw) {
    return switch (_parseString(raw).toLowerCase()) {
      'summit' => HighlightCategory.summit,
      'viewpoint' => HighlightCategory.viewpoint,
      'spring' => HighlightCategory.spring,
      'shelter' => HighlightCategory.shelter,
      'scrambling' => HighlightCategory.scrambling,
      'exposed_ridge' || 'exposedridge' => HighlightCategory.exposedRidge,
      'photo_spot' || 'photospot' => HighlightCategory.photoSpot,
      'hazard' => HighlightCategory.hazard,
      _ => HighlightCategory.viewpoint,
    };
  }
}

/// Season filter for Trail View photos and highlight tips (`CJ-8`).
enum TrailSeasonFilter {
  all,
  spring,
  summer,
  autumn,
  winter;

  String get wireValue => switch (this) {
    TrailSeasonFilter.all => 'all',
    TrailSeasonFilter.spring => 'spring',
    TrailSeasonFilter.summer => 'summer',
    TrailSeasonFilter.autumn => 'autumn',
    TrailSeasonFilter.winter => 'winter',
  };

  bool matchesMonth(int month) {
    return switch (this) {
      TrailSeasonFilter.all => true,
      TrailSeasonFilter.winter => month == 12 || month == 1 || month == 2,
      TrailSeasonFilter.spring => month >= 3 && month <= 5,
      TrailSeasonFilter.summer => month >= 6 && month <= 8,
      TrailSeasonFilter.autumn => month >= 9 && month <= 11,
    };
  }

  static TrailSeasonFilter fromMonth(int month) {
    return switch (month) {
      12 || 1 || 2 => TrailSeasonFilter.winter,
      3 || 4 || 5 => TrailSeasonFilter.spring,
      6 || 7 || 8 => TrailSeasonFilter.summer,
      9 || 10 || 11 => TrailSeasonFilter.autumn,
      _ => TrailSeasonFilter.all,
    };
  }

  static TrailSeasonFilter fromWire(Object? raw) {
    return switch (_parseString(raw).toLowerCase()) {
      'spring' => TrailSeasonFilter.spring,
      'summer' => TrailSeasonFilter.summer,
      'autumn' => TrailSeasonFilter.autumn,
      'winter' => TrailSeasonFilter.winter,
      _ => TrailSeasonFilter.all,
    };
  }
}

/// Moderation report reasons for Trail View photos (`DJ-10`, J3-2).
enum TrailViewReportReason {
  outdated,
  wrongPosition,
  accessBlocked;

  String get wireValue => switch (this) {
    TrailViewReportReason.outdated => 'outdated',
    TrailViewReportReason.wrongPosition => 'wrong_position',
    TrailViewReportReason.accessBlocked => 'access_blocked',
  };
}

/// Community tip attached to a [TrailHighlight].
class TrailHighlightTip {
  const TrailHighlightTip({
    required this.id,
    required this.highlightId,
    this.author = '',
    this.authorName = '',
    required this.tip,
    this.seasonTag = TrailSeasonFilter.all,
    this.upvotes = 0,
    this.reportCount = 0,
    this.gpsVerified = false,
    this.createdAt,
    this.isPendingSync = false,
  });

  final String id;
  final String highlightId;
  final String author;
  final String authorName;
  final String tip;
  final TrailSeasonFilter seasonTag;
  final int upvotes;
  final int reportCount;
  final bool gpsVerified;
  final DateTime? createdAt;
  final bool isPendingSync;

  TrailHighlightTip copyWith({
    String? id,
    String? highlightId,
    String? author,
    String? authorName,
    String? tip,
    TrailSeasonFilter? seasonTag,
    int? upvotes,
    int? reportCount,
    bool? gpsVerified,
    DateTime? createdAt,
    bool? isPendingSync,
  }) {
    return TrailHighlightTip(
      id: id ?? this.id,
      highlightId: highlightId ?? this.highlightId,
      author: author ?? this.author,
      authorName: authorName ?? this.authorName,
      tip: tip ?? this.tip,
      seasonTag: seasonTag ?? this.seasonTag,
      upvotes: upvotes ?? this.upvotes,
      reportCount: reportCount ?? this.reportCount,
      gpsVerified: gpsVerified ?? this.gpsVerified,
      createdAt: createdAt ?? this.createdAt,
      isPendingSync: isPendingSync ?? this.isPendingSync,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'highlightId': highlightId,
      if (author.isNotEmpty) 'author': author,
      if (authorName.isNotEmpty) 'authorName': authorName,
      'tip': tip,
      'seasonTag': seasonTag.wireValue,
      'upvotes': upvotes,
      'reportCount': reportCount,
      'gpsVerified': gpsVerified,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      if (isPendingSync) 'isPendingSync': true,
    };
  }

  factory TrailHighlightTip.fromJson(Map<String, dynamic> json) {
    return TrailHighlightTip(
      id: _parseString(json['id']),
      highlightId: _parseString(json['highlightId'] ?? json['highlight_id']),
      author: _parseString(json['author']),
      authorName: _parseString(json['authorName'] ?? json['author_name']),
      tip: _parseString(json['tip']),
      seasonTag: TrailSeasonFilter.fromWire(
        json['seasonTag'] ?? json['season_tag'],
      ),
      upvotes: _parseInt(json['upvotes']),
      reportCount: _parseInt(json['reportCount'] ?? json['report_count']),
      gpsVerified: _parseBool(json['gpsVerified'] ?? json['gps_verified']),
      createdAt: _parseOptionalDate(json['createdAt'] ?? json['created']),
      isPendingSync: _parseBool(
        json['isPendingSync'] ?? json['is_pending_sync'],
      ),
    );
  }
}

/// Anchored point or segment highlight on a trail (`CJ-8`).
class TrailHighlight {
  const TrailHighlight({
    required this.id,
    required this.trailId,
    this.kind = TrailHighlightKind.point,
    required this.category,
    required this.title,
    this.description = '',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.alongTrackStartM = 0.0,
    this.alongTrackEndM = 0.0,
    this.author = '',
    this.authorName = '',
    this.upvotes = 0,
    this.reportCount = 0,
    this.gpsVerified = false,
    this.privateLandWarning = false,
    this.tips = const <TrailHighlightTip>[],
    this.createdAt,
    this.isPendingSync = false,
  });

  final String id;
  final String trailId;
  final TrailHighlightKind kind;
  final HighlightCategory category;
  final String title;
  final String description;
  final double lat;
  final double lon;
  final double ele;
  final double alongTrackStartM;
  final double alongTrackEndM;
  final String author;
  final String authorName;
  final int upvotes;
  final int reportCount;
  final bool gpsVerified;
  final bool privateLandWarning;
  final List<TrailHighlightTip> tips;
  final DateTime? createdAt;
  final bool isPendingSync;

  TrailHighlight copyWith({
    String? id,
    String? trailId,
    TrailHighlightKind? kind,
    HighlightCategory? category,
    String? title,
    String? description,
    double? lat,
    double? lon,
    double? ele,
    double? alongTrackStartM,
    double? alongTrackEndM,
    String? author,
    String? authorName,
    int? upvotes,
    int? reportCount,
    bool? gpsVerified,
    bool? privateLandWarning,
    List<TrailHighlightTip>? tips,
    DateTime? createdAt,
    bool? isPendingSync,
  }) {
    return TrailHighlight(
      id: id ?? this.id,
      trailId: trailId ?? this.trailId,
      kind: kind ?? this.kind,
      category: category ?? this.category,
      title: title ?? this.title,
      description: description ?? this.description,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      alongTrackStartM: alongTrackStartM ?? this.alongTrackStartM,
      alongTrackEndM: alongTrackEndM ?? this.alongTrackEndM,
      author: author ?? this.author,
      authorName: authorName ?? this.authorName,
      upvotes: upvotes ?? this.upvotes,
      reportCount: reportCount ?? this.reportCount,
      gpsVerified: gpsVerified ?? this.gpsVerified,
      privateLandWarning: privateLandWarning ?? this.privateLandWarning,
      tips: tips ?? this.tips,
      createdAt: createdAt ?? this.createdAt,
      isPendingSync: isPendingSync ?? this.isPendingSync,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'trailId': trailId,
      'kind': kind.wireValue,
      'category': category.wireValue,
      'title': title,
      'description': description,
      'lat': lat,
      'lon': lon,
      'ele': ele,
      'alongTrackStartM': alongTrackStartM,
      'alongTrackEndM': alongTrackEndM,
      if (author.isNotEmpty) 'author': author,
      if (authorName.isNotEmpty) 'authorName': authorName,
      'upvotes': upvotes,
      'reportCount': reportCount,
      'gpsVerified': gpsVerified,
      'privateLandWarning': privateLandWarning,
      'tips': [for (final t in tips) t.toJson()],
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      if (isPendingSync) 'isPendingSync': true,
    };
  }

  factory TrailHighlight.fromJson(Map<String, dynamic> json) {
    final rawTips = json['tips'];
    final tips = <TrailHighlightTip>[
      if (rawTips is List)
        for (final entry in rawTips)
          if (entry is Map)
            TrailHighlightTip.fromJson(Map<String, dynamic>.from(entry)),
    ];
    final alongStart = _parseDouble(
      json['alongTrackStartM'] ?? json['along_track_start_m'],
    );
    final alongEnd = _parseDouble(
      json['alongTrackEndM'] ?? json['along_track_end_m'],
      alongStart,
    );
    return TrailHighlight(
      id: _parseString(json['id']),
      trailId: _parseString(json['trailId'] ?? json['trail_id']),
      kind: TrailHighlightKind.fromWire(json['kind']),
      category: HighlightCategory.fromWire(json['category']),
      title: _parseString(json['title']),
      description: _parseString(json['description']),
      lat: _parseDouble(json['lat']),
      lon: _parseDouble(json['lon']),
      ele: _parseDouble(json['ele']),
      alongTrackStartM: alongStart,
      alongTrackEndM: alongEnd,
      author: _parseString(json['author']),
      authorName: _parseString(json['authorName'] ?? json['author_name']),
      upvotes: _parseInt(json['upvotes']),
      reportCount: _parseInt(json['reportCount'] ?? json['report_count']),
      gpsVerified: _parseBool(json['gpsVerified'] ?? json['gps_verified']),
      privateLandWarning: _parseBool(
        json['privateLandWarning'] ?? json['private_land_warning'],
      ),
      tips: List<TrailHighlightTip>.unmodifiable(tips),
      createdAt: _parseOptionalDate(json['createdAt'] ?? json['created']),
      isPendingSync: _parseBool(
        json['isPendingSync'] ?? json['is_pending_sync'],
      ),
    );
  }
}

/// Geolocated seasonal photo for Trail View (`CJ-8`).
class TrailViewPhoto {
  const TrailViewPhoto({
    required this.id,
    required this.trailId,
    this.highlightId,
    this.photoUrl = '',
    this.photoThumbUrl = '',
    this.caption = '',
    required this.lat,
    required this.lon,
    this.ele = 0.0,
    this.alongTrackM = 0.0,
    required this.capturedMonth,
    TrailSeasonFilter? season,
    this.gpsVerified = false,
    this.upvotes = 0,
    this.reportCount = 0,
    this.author = '',
    this.authorName = '',
    this.createdAt,
    this.localFilePath,
    this.isPendingSync = false,
  }) : season = season ?? TrailSeasonFilter.all;

  final String id;
  final String trailId;
  final String? highlightId;
  final String photoUrl;
  final String photoThumbUrl;
  final String caption;
  final double lat;
  final double lon;
  final double ele;
  final double alongTrackM;
  final int capturedMonth;
  final TrailSeasonFilter season;
  final bool gpsVerified;
  final int upvotes;
  final int reportCount;
  final String author;
  final String authorName;
  final DateTime? createdAt;
  final String? localFilePath;
  final bool isPendingSync;

  TrailViewPhoto withResolvedPhotoUrls(String? serverBaseUrl) {
    final resolvedFull =
        resolveLivePhotoUrl(photoUrl, serverBaseUrl: serverBaseUrl) ?? photoUrl;
    final resolvedThumb =
        resolveLivePhotoUrl(photoThumbUrl, serverBaseUrl: serverBaseUrl) ??
        photoThumbUrl;
    if (resolvedFull == photoUrl && resolvedThumb == photoThumbUrl) {
      return this;
    }
    return copyWith(photoUrl: resolvedFull, photoThumbUrl: resolvedThumb);
  }

  TrailViewPhoto copyWith({
    String? id,
    String? trailId,
    String? highlightId,
    String? photoUrl,
    String? photoThumbUrl,
    String? caption,
    double? lat,
    double? lon,
    double? ele,
    double? alongTrackM,
    int? capturedMonth,
    TrailSeasonFilter? season,
    bool? gpsVerified,
    int? upvotes,
    int? reportCount,
    String? author,
    String? authorName,
    DateTime? createdAt,
    String? localFilePath,
    bool? isPendingSync,
  }) {
    return TrailViewPhoto(
      id: id ?? this.id,
      trailId: trailId ?? this.trailId,
      highlightId: highlightId ?? this.highlightId,
      photoUrl: photoUrl ?? this.photoUrl,
      photoThumbUrl: photoThumbUrl ?? this.photoThumbUrl,
      caption: caption ?? this.caption,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      ele: ele ?? this.ele,
      alongTrackM: alongTrackM ?? this.alongTrackM,
      capturedMonth: capturedMonth ?? this.capturedMonth,
      season: season ?? this.season,
      gpsVerified: gpsVerified ?? this.gpsVerified,
      upvotes: upvotes ?? this.upvotes,
      reportCount: reportCount ?? this.reportCount,
      author: author ?? this.author,
      authorName: authorName ?? this.authorName,
      createdAt: createdAt ?? this.createdAt,
      localFilePath: localFilePath ?? this.localFilePath,
      isPendingSync: isPendingSync ?? this.isPendingSync,
    );
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'trailId': trailId,
      if (highlightId != null && highlightId!.isNotEmpty)
        'highlightId': highlightId,
      'photoUrl': photoUrl,
      'photoThumbUrl': photoThumbUrl,
      'caption': caption,
      'lat': lat,
      'lon': lon,
      'ele': ele,
      'alongTrackM': alongTrackM,
      'capturedMonth': capturedMonth,
      'season': season.wireValue,
      'gpsVerified': gpsVerified,
      'upvotes': upvotes,
      'reportCount': reportCount,
      if (author.isNotEmpty) 'author': author,
      if (authorName.isNotEmpty) 'authorName': authorName,
      if (createdAt != null) 'createdAt': createdAt!.toUtc().toIso8601String(),
      if (localFilePath != null && localFilePath!.isNotEmpty)
        'localFilePath': localFilePath,
      if (isPendingSync) 'isPendingSync': true,
    };
  }

  factory TrailViewPhoto.fromJson(Map<String, dynamic> json) {
    final month = _parseInt(
      json['capturedMonth'] ?? json['captured_month'],
      1,
    ).clamp(1, 12);
    final rawSeason = json['season'];
    final resolvedSeason = rawSeason != null && _parseString(rawSeason).isNotEmpty
        ? TrailSeasonFilter.fromWire(rawSeason)
        : TrailSeasonFilter.fromMonth(month);

    return TrailViewPhoto(
      id: _parseString(json['id']),
      trailId: _parseString(json['trailId'] ?? json['trail_id']),
      highlightId: _parseOptionalString(
        json['highlightId'] ?? json['highlight_id'],
      ),
      photoUrl: _parseString(json['photoUrl'] ?? json['photo_url']),
      photoThumbUrl: _parseString(
        json['photoThumbUrl'] ?? json['photo_thumb_url'],
      ),
      caption: _parseString(json['caption']),
      lat: _parseDouble(json['lat']),
      lon: _parseDouble(json['lon']),
      ele: _parseDouble(json['ele']),
      alongTrackM: _parseDouble(
        json['alongTrackM'] ?? json['along_track_m'],
      ),
      capturedMonth: month,
      season: resolvedSeason,
      gpsVerified: _parseBool(json['gpsVerified'] ?? json['gps_verified']),
      upvotes: _parseInt(json['upvotes']),
      reportCount: _parseInt(json['reportCount'] ?? json['report_count']),
      author: _parseString(json['author']),
      authorName: _parseString(json['authorName'] ?? json['author_name']),
      createdAt: _parseOptionalDate(json['createdAt'] ?? json['created']),
      localFilePath: _parseOptionalString(
        json['localFilePath'] ?? json['local_file_path'],
      ),
      isPendingSync: _parseBool(
        json['isPendingSync'] ?? json['is_pending_sync'],
      ),
    );
  }
}

/// Bundle returned by `GET /api/v1/live/trail/{id}/highlights` (with optional
/// offline cache & pending outbox merge).
class TrailHighlightsResponse {
  const TrailHighlightsResponse({
    required this.trailId,
    required this.highlights,
    required this.trailViewCount,
    this.fromCache = false,
  });

  final String trailId;
  final List<TrailHighlight> highlights;
  final int trailViewCount;
  final bool fromCache;

  TrailHighlightsResponse copyWith({
    String? trailId,
    List<TrailHighlight>? highlights,
    int? trailViewCount,
    bool? fromCache,
  }) {
    return TrailHighlightsResponse(
      trailId: trailId ?? this.trailId,
      highlights: highlights ?? this.highlights,
      trailViewCount: trailViewCount ?? this.trailViewCount,
      fromCache: fromCache ?? this.fromCache,
    );
  }
}

/// Result returned from `POST /api/v1/live/highlights/vote` (or optimistic
/// offline queue fallback).
class HighlightVoteResult {
  const HighlightVoteResult({
    required this.targetType,
    required this.targetId,
    required this.vote,
    required this.upvotes,
    required this.reportCount,
    required this.hidden,
    required this.alreadyVoted,
    this.isPendingSync = false,
  });

  final String targetType;
  final String targetId;
  final String vote;
  final int upvotes;
  final int reportCount;
  final bool hidden;
  final bool alreadyVoted;
  final bool isPendingSync;

  factory HighlightVoteResult.fromJson(Map<String, dynamic> json) {
    return HighlightVoteResult(
      targetType: _parseString(json['targetType'] ?? json['target_type']),
      targetId: _parseString(json['targetId'] ?? json['target_id']),
      vote: _parseString(json['vote']),
      upvotes: _parseInt(json['upvotes']),
      reportCount: _parseInt(json['reportCount'] ?? json['report_count']),
      hidden: _parseBool(json['hidden']),
      alreadyVoted: _parseBool(json['alreadyVoted'] ?? json['already_voted']),
      isPendingSync: _parseBool(json['isPendingSync']),
    );
  }
}
