import 'package:hiiko/components/trail/trail_photo_placeholder.dart'
    show isPlaceholderPhotoName;
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';

/// Immutable vertical-reel slide rendered in the Comunitate Reels feed (`E7`).
///
/// Backed either by `GET /community/reels` (one slide per summit-log photo or
/// cover photo) or flattened from legacy [CommunityPost] items via
/// [CommunityReelItem.flattenFromPost].
class CommunityReelItem {
  const CommunityReelItem({
    required this.id,
    this.summitLogId,
    this.trailId,
    required this.trailName,
    this.location,
    this.photoUrl,
    this.photoIndex = 0,
    this.photoCount = 0,
    this.polyline,
    this.authorId,
    required this.authorName,
    this.authorHandle,
    this.authorAvatar,
    required this.created,
    this.distanceM,
    this.elevationGainM,
    this.durationS,
    this.text,
    this.likeCount = 0,
    this.likedByMe = false,
    this.commentCount = 0,
    this.showStart = true,
    this.activityType = 'hike',
    this.sourceKind = CommunityPostKind.summitLog,
    this.sourcePostId,
  });

  final String id;
  final String? summitLogId;
  final String? trailId;
  final String trailName;
  final String? location;
  final String? photoUrl;
  final int photoIndex;
  final int photoCount;
  final String? polyline;
  final String? authorId;
  final String authorName;
  final String? authorHandle;
  final String? authorAvatar;
  final DateTime created;
  final double? distanceM;
  final double? elevationGainM;
  final double? durationS;
  final String? text;
  final int likeCount;
  final bool likedByMe;
  final int commentCount;
  final bool showStart;
  final String activityType;
  final CommunityPostKind sourceKind;
  final String? sourcePostId;

  bool get isSummitLog => summitLogId != null && summitLogId!.isNotEmpty;

  ContentReportTargetType get moderationTargetType {
    if (isSummitLog) return ContentReportTargetType.summitLog;
    return ContentReportTargetType.fromPostKind(sourceKind);
  }

  String get moderationTargetId {
    if (isSummitLog) return summitLogId!;
    if (sourcePostId != null && sourcePostId!.isNotEmpty) return sourcePostId!;
    if (trailId != null && trailId!.isNotEmpty) return trailId!;
    return id;
  }

  CommunityReelItem copyWith({
    String? id,
    String? summitLogId,
    String? trailId,
    String? trailName,
    String? location,
    String? photoUrl,
    int? photoIndex,
    int? photoCount,
    String? polyline,
    String? authorId,
    String? authorName,
    String? authorHandle,
    String? authorAvatar,
    DateTime? created,
    double? distanceM,
    double? elevationGainM,
    double? durationS,
    String? text,
    int? likeCount,
    bool? likedByMe,
    int? commentCount,
    bool? showStart,
    String? activityType,
    CommunityPostKind? sourceKind,
    String? sourcePostId,
  }) {
    return CommunityReelItem(
      id: id ?? this.id,
      summitLogId: summitLogId ?? this.summitLogId,
      trailId: trailId ?? this.trailId,
      trailName: trailName ?? this.trailName,
      location: location ?? this.location,
      photoUrl: photoUrl ?? this.photoUrl,
      photoIndex: photoIndex ?? this.photoIndex,
      photoCount: photoCount ?? this.photoCount,
      polyline: polyline ?? this.polyline,
      authorId: authorId ?? this.authorId,
      authorName: authorName ?? this.authorName,
      authorHandle: authorHandle ?? this.authorHandle,
      authorAvatar: authorAvatar ?? this.authorAvatar,
      created: created ?? this.created,
      distanceM: distanceM ?? this.distanceM,
      elevationGainM: elevationGainM ?? this.elevationGainM,
      durationS: durationS ?? this.durationS,
      text: text ?? this.text,
      likeCount: likeCount ?? this.likeCount,
      likedByMe: likedByMe ?? this.likedByMe,
      commentCount: commentCount ?? this.commentCount,
      showStart: showStart ?? this.showStart,
      activityType: activityType ?? this.activityType,
      sourceKind: sourceKind ?? this.sourceKind,
      sourcePostId: sourcePostId ?? this.sourcePostId,
    );
  }

  /// Parses one row returned by `GET /community/reels`.
  ///
  /// Accepts both camelCase and snake_case keys and resolves server-relative or
  /// bare PocketBase file names against [baseUrl].
  static CommunityReelItem? fromJson(
    Map<String, dynamic> json, {
    String baseUrl = kDefaultServerUrl,
  }) {
    final summitLogId = _nonEmptyString(
      json['summitLogId'] ?? json['summit_log_id'] ?? json['summit_log'],
    );
    final photoIndex = _toInt(json['photoIndex'] ?? json['photo_index']);
    final rawId = _nonEmptyString(json['id']);
    final id = rawId ?? (summitLogId != null ? '${summitLogId}_$photoIndex' : null);
    if (id == null || id.isEmpty) return null;

    final trailId = _nonEmptyString(
      json['trailId'] ?? json['trail_id'] ?? json['trail'],
    );
    final trailName =
        _nonEmptyString(
          json['trailName'] ?? json['trail_name'] ?? json['title'] ?? json['name'],
        ) ??
        '';
    final location = _nonEmptyString(json['location']);

    final rawPhotoCandidate = _nonEmptyString(
      json['photoUrl'] ?? json['photo_url'],
    );
    final rawPhoto = isPlaceholderPhotoName(rawPhotoCandidate)
        ? null
        : rawPhotoCandidate;
    final photoCollection = summitLogId != null ? 'summit_logs' : 'trails';
    final photoRecordId = summitLogId ?? trailId ?? id;
    final photoUrl = resolveCommunityFileUrl(
      rawPhoto,
      collectionId: photoCollection,
      recordId: photoRecordId,
      baseUrl: baseUrl,
    );

    final parsedPhotoCount = _toInt(json['photoCount'] ?? json['photo_count']);
    final photoCount = photoUrl != null
        ? (parsedPhotoCount > 0 ? parsedPhotoCount : 1)
        : 0;

    final authorId = _nonEmptyString(json['authorId'] ?? json['author_id']);
    final authorHandle = _nonEmptyString(
      json['authorHandle'] ?? json['author_handle'],
    );
    final authorName =
        _nonEmptyString(json['authorName'] ?? json['author_name']) ??
        authorHandle ??
        '';
    final authorAvatar = resolveCommunityFileUrl(
      _nonEmptyString(json['authorAvatar'] ?? json['author_avatar']),
      collectionId: 'actors',
      recordId: authorId ?? '',
      baseUrl: baseUrl,
    );

    final created =
        _parseDateTime(json['created']) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    final showStartRaw = json['showStart'] ?? json['show_start'];
    final showStart = showStartRaw is bool ? showStartRaw : true;
    final activityType = _normalizeActivityType(
      _nonEmptyString(json['activityType'] ?? json['activity_type']),
    );

    return CommunityReelItem(
      id: id,
      summitLogId: summitLogId,
      trailId: trailId,
      trailName: trailName,
      location: location,
      photoUrl: photoUrl,
      photoIndex: photoIndex,
      photoCount: photoCount,
      polyline: _nonEmptyString(json['polyline']),
      authorId: authorId,
      authorName: authorName,
      authorHandle: authorHandle,
      authorAvatar: authorAvatar,
      created: created,
      distanceM: _positiveDouble(
        json['distanceM'] ?? json['distance_m'] ?? json['distance'],
      ),
      elevationGainM: _positiveDouble(
        json['elevationGainM'] ??
            json['elevation_gain_m'] ??
            json['elevation_gain'] ??
            json['gainM'],
      ),
      durationS: _positiveDouble(
        json['durationS'] ??
            json['duration_s'] ??
            json['duration'] ??
            json['ascent_seconds'],
      ),
      text: _plainText(json['text'] ?? json['caption'] ?? json['description']),
      likeCount: _toInt(json['likeCount'] ?? json['like_count']),
      likedByMe: (json['likedByMe'] ?? json['liked_by_me']) == true,
      commentCount: _toInt(json['commentCount'] ?? json['comment_count']),
      showStart: showStart,
      activityType: activityType,
      sourceKind: summitLogId != null
          ? CommunityPostKind.summitLog
          : CommunityPostKind.trail,
      sourcePostId: summitLogId ?? trailId ?? id,
    );
  }

  /// Flattens a legacy [CommunityPost] into vertical reel slides:
  /// 1 reel per photo when [CommunityPost.photos] is non-empty, or 1 cover
  /// reel (using [CommunityPost.thumbnail] or fallback gradient) when empty.
  static List<CommunityReelItem> flattenFromPost(CommunityPost post) {
    final summitLogId =
        post.kind == CommunityPostKind.summitLog ? post.id : null;

    final realPhotos = post.photos
        .where((p) => !isPlaceholderPhotoName(p))
        .toList(growable: false);

    if (realPhotos.isNotEmpty) {
      final total = realPhotos.length;
      return List<CommunityReelItem>.generate(total, (i) {
        return CommunityReelItem(
          id: '${post.id}_$i',
          summitLogId: summitLogId,
          trailId: post.trailId,
          trailName: post.title,
          location: post.location,
          photoUrl: realPhotos[i],
          photoIndex: i,
          photoCount: total,
          polyline: post.polyline,
          authorId: post.authorId,
          authorName: post.authorName,
          authorHandle: post.authorHandle,
          authorAvatar: post.authorAvatar,
          created: post.created,
          distanceM: post.distanceM,
          elevationGainM: post.gainM,
          durationS: post.durationS,
          text: post.text,
          likeCount: post.likeCount,
          likedByMe: post.likedByMe,
          commentCount: 0,
          sourceKind: post.kind,
          sourcePostId: post.id,
        );
      }, growable: false);
    }

    final coverUrl =
        (post.thumbnail != null && !isPlaceholderPhotoName(post.thumbnail))
        ? post.thumbnail!.trim()
        : null;
    return [
      CommunityReelItem(
        id: '${post.id}_0',
        summitLogId: summitLogId,
        trailId: post.trailId,
        trailName: post.title,
        location: post.location,
        photoUrl: coverUrl,
        photoIndex: 0,
        photoCount: coverUrl != null ? 1 : 0,
        polyline: post.polyline,
        authorId: post.authorId,
        authorName: post.authorName,
        authorHandle: post.authorHandle,
        authorAvatar: post.authorAvatar,
        created: post.created,
        distanceM: post.distanceM,
        elevationGainM: post.gainM,
        durationS: post.durationS,
        text: post.text,
        likeCount: post.likeCount,
        likedByMe: post.likedByMe,
        commentCount: 0,
        sourceKind: post.kind,
        sourcePostId: post.id,
      ),
    ];
  }
}

String? _nonEmptyString(Object? raw) {
  if (raw is! String) return null;
  final trimmed = raw.trim();
  return trimmed.isEmpty ? null : trimmed;
}

double? _positiveDouble(Object? raw) {
  if (raw is num) {
    final v = raw.toDouble();
    return v > 0 ? v : null;
  }
  return null;
}

int _toInt(Object? raw) {
  if (raw is num) return raw.toInt();
  return 0;
}

DateTime? _parseDateTime(Object? raw) {
  if (raw is String && raw.isNotEmpty) {
    return DateTime.tryParse(raw)?.toLocal();
  }
  if (raw is num && raw > 0) {
    final ms = raw > 100000000000 ? raw.toInt() : raw.toInt() * 1000;
    return DateTime.fromMillisecondsSinceEpoch(ms, isUtc: true).toLocal();
  }
  return null;
}

String? _plainText(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return null;
  final formatted = formatHtmlAsText(raw).trim();
  return formatted.isEmpty ? null : formatted;
}

String _normalizeActivityType(String? raw) =>
    switch (raw?.trim().toLowerCase()) {
      'ski_touring' => 'ski_touring',
      'resort_ski' => 'resort_ski',
      'snowshoe' => 'snowshoe',
      _ => 'hike',
    };
