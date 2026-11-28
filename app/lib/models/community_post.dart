import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/format.dart';

/// Kind of item rendered in the Comunitate feed.
enum CommunityPostKind { trail, summitLog, list }

/// Resolves a PocketBase file reference ([raw]) into an absolute HTTP(S) URL.
///
/// Handles:
/// - null / blank -> `null`
/// - already absolute `http://` or `https://` URL -> returned as-is
/// - server-relative path starting with `/` -> prefixed with [baseUrl]
/// - bare PocketBase filename -> `$baseUrl/api/v1/files/$collectionId/$recordId/$raw`
String? resolveCommunityFileUrl(
  String? raw, {
  required String collectionId,
  required String recordId,
  String baseUrl = kDefaultServerUrl,
}) {
  if (raw == null) return null;
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return null;

  final lower = trimmed.toLowerCase();
  if (lower.startsWith('http://') || lower.startsWith('https://')) {
    return trimmed;
  }

  final normalizedBase = baseUrl.endsWith('/')
      ? baseUrl.substring(0, baseUrl.length - 1)
      : baseUrl;

  if (trimmed.startsWith('/')) {
    return '$normalizedBase$trimmed';
  }

  if (collectionId.isEmpty || recordId.isEmpty) {
    return null;
  }

  return '$normalizedBase/api/v1/files/$collectionId/$recordId/$trimmed';
}

/// Unified, immutable feed item rendered by `PostCard` across Prieteni,
/// Lângă mine, and Toată țara.
class CommunityPost {
  const CommunityPost({
    required this.id,
    required this.kind,
    this.trailId,
    this.authorId,
    required this.authorName,
    this.authorHandle,
    this.authorAvatar,
    required this.title,
    this.location,
    required this.created,
    this.completed = false,
    this.photos = const [],
    this.thumbnail,
    this.polyline,
    this.distanceM,
    this.gainM,
    this.durationS,
    this.text,
    this.likeCount = 0,
    this.likedByMe = false,
  });

  final String id;
  final CommunityPostKind kind;
  final String? trailId;
  final String? authorId;
  final String authorName;
  final String? authorHandle;
  final String? authorAvatar;
  final String title;
  final String? location;
  final DateTime created;
  final bool completed;
  final List<String> photos;
  final String? thumbnail;
  final String? polyline;
  final double? distanceM;
  final double? gainM;
  final double? durationS;
  final String? text;
  final int likeCount;
  final bool likedByMe;

  CommunityPost copyWith({
    String? id,
    CommunityPostKind? kind,
    String? trailId,
    String? authorId,
    String? authorName,
    String? authorHandle,
    String? authorAvatar,
    String? title,
    String? location,
    DateTime? created,
    bool? completed,
    List<String>? photos,
    String? thumbnail,
    String? polyline,
    double? distanceM,
    double? gainM,
    double? durationS,
    String? text,
    int? likeCount,
    bool? likedByMe,
  }) {
    return CommunityPost(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      trailId: trailId ?? this.trailId,
      authorId: authorId ?? this.authorId,
      authorName: authorName ?? this.authorName,
      authorHandle: authorHandle ?? this.authorHandle,
      authorAvatar: authorAvatar ?? this.authorAvatar,
      title: title ?? this.title,
      location: location ?? this.location,
      created: created ?? this.created,
      completed: completed ?? this.completed,
      photos: photos ?? this.photos,
      thumbnail: thumbnail ?? this.thumbnail,
      polyline: polyline ?? this.polyline,
      distanceM: distanceM ?? this.distanceM,
      gainM: gainM ?? this.gainM,
      durationS: durationS ?? this.durationS,
      text: text ?? this.text,
      likeCount: likeCount ?? this.likeCount,
      likedByMe: likedByMe ?? this.likedByMe,
    );
  }

  /// Parses a PocketBase `/api/v1/feed` row.
  ///
  /// Returns `null` when `expand.item` is missing or the row `type` is not
  /// one of `trail`, `summit_log`, or `list`.
  static CommunityPost? fromFeedRow(
    Map<String, dynamic> row, {
    String? myActorId,
    String baseUrl = kDefaultServerUrl,
  }) {
    final rowExpand = _asMap(row['expand']);
    final item = _asMap(rowExpand?['item']);
    if (item == null) return null;

    final rawType = _nonEmptyString(row['type']);
    final kind = switch (rawType) {
      'trail' => CommunityPostKind.trail,
      'summit_log' => CommunityPostKind.summitLog,
      'list' => CommunityPostKind.list,
      _ => null,
    };
    if (kind == null) return null;

    final itemExpand = _asMap(item['expand']);
    final authorMap =
        _asMap(itemExpand?['author']) ?? _asMap(rowExpand?['author']);

    final authorId =
        _nonEmptyString(authorMap?['id']) ??
        _nonEmptyString(item['author']) ??
        _nonEmptyString(row['author']) ??
        _nonEmptyString(row['actor']);

    final authorName =
        _nonEmptyString(authorMap?['username']) ??
        _nonEmptyString(authorMap?['preferred_username']) ??
        _nonEmptyString(item['author_name']) ??
        '';

    final authorHandle =
        _nonEmptyString(authorMap?['preferred_username']) ??
        _nonEmptyString(authorMap?['username']);

    final authorAvatar = resolveCommunityFileUrl(
      _nonEmptyString(authorMap?['icon']) ??
          _nonEmptyString(item['author_avatar']),
      collectionId: _nonEmptyString(authorMap?['collectionId']) ?? 'actors',
      recordId: authorId ?? '',
      baseUrl: baseUrl,
    );

    final created =
        _parseDateTime(row['created']) ??
        _parseDateTime(item['created']) ??
        DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    switch (kind) {
      case CommunityPostKind.trail:
        final itemId =
            _nonEmptyString(item['id']) ?? _nonEmptyString(row['id']) ?? '';
        final collectionId =
            _nonEmptyString(item['collectionId']) ?? 'trails';
        final photos = _resolvePhotoList(
          item['photos'],
          collectionId: collectionId,
          recordId: itemId,
          baseUrl: baseUrl,
        );
        final thumbnail = _resolveTrailThumbnail(
          item['thumbnail'],
          photos: photos,
          collectionId: collectionId,
          recordId: itemId,
          baseUrl: baseUrl,
        );
        final movingDuration = _positiveDouble(item['moving_duration']);
        final durationS = movingDuration ?? _positiveDouble(item['duration']);

        return CommunityPost(
          id: itemId,
          kind: CommunityPostKind.trail,
          trailId: itemId.isNotEmpty ? itemId : null,
          authorId: authorId,
          authorName: authorName,
          authorHandle: authorHandle,
          authorAvatar: authorAvatar,
          title: _nonEmptyString(item['name']) ?? '',
          location: _nonEmptyString(item['location']),
          created: created,
          // A recorded moving time means the hike was really walked (older
          // recordings predate the `completed` flag); an estimated
          // `duration` alone does not.
          completed: item['completed'] == true || movingDuration != null,
          photos: photos,
          thumbnail: thumbnail,
          polyline: _nonEmptyString(item['polyline']),
          distanceM: _positiveDouble(item['distance']),
          gainM: _positiveDouble(item['elevation_gain']),
          durationS: durationS,
          text: _plainText(item['description']),
          likeCount: _toInt(item['like_count']),
          likedByMe: _isLikedByMe(item, itemExpand, myActorId),
        );

      case CommunityPostKind.summitLog:
        final itemId =
            _nonEmptyString(item['id']) ?? _nonEmptyString(row['id']) ?? '';
        final collectionId =
            _nonEmptyString(item['collectionId']) ?? 'summit_logs';
        final expandedTrail = _asMap(itemExpand?['trail']);
        final trailId =
            _nonEmptyString(expandedTrail?['id']) ??
            _nonEmptyString(item['trail']);
        final photos = _resolvePhotoList(
          item['photos'],
          collectionId: collectionId,
          recordId: itemId,
          baseUrl: baseUrl,
        );

        return CommunityPost(
          id: itemId,
          kind: CommunityPostKind.summitLog,
          trailId: trailId,
          authorId: authorId,
          authorName: authorName,
          authorHandle: authorHandle,
          authorAvatar: authorAvatar,
          title:
              _nonEmptyString(expandedTrail?['name']) ??
              _nonEmptyString(item['name']) ??
              '',
          location: _nonEmptyString(expandedTrail?['location']),
          created: created,
          completed: true,
          photos: photos,
          thumbnail: photos.isNotEmpty ? photos.first : null,
          polyline: _nonEmptyString(expandedTrail?['polyline']),
          distanceM:
              _positiveDouble(item['distance']) ??
              _positiveDouble(expandedTrail?['distance']),
          gainM:
              _positiveDouble(item['elevation_gain']) ??
              _positiveDouble(expandedTrail?['elevation_gain']),
          durationS:
              _positiveDouble(item['ascent_seconds']) ??
              _positiveDouble(item['duration']) ??
              _positiveDouble(expandedTrail?['duration']),
          text: _plainText(item['text']),
          likeCount: 0,
          likedByMe: false,
        );

      case CommunityPostKind.list:
        final itemId =
            _nonEmptyString(item['id']) ?? _nonEmptyString(row['id']) ?? '';
        final collectionId =
            _nonEmptyString(item['collectionId']) ?? 'lists';
        final thumbnail = resolveCommunityFileUrl(
          _nonEmptyString(item['avatar']),
          collectionId: collectionId,
          recordId: itemId,
          baseUrl: baseUrl,
        );

        return CommunityPost(
          id: itemId,
          kind: CommunityPostKind.list,
          trailId: null,
          authorId: authorId,
          authorName: authorName,
          authorHandle: authorHandle,
          authorAvatar: authorAvatar,
          title: _nonEmptyString(item['name']) ?? '',
          location: null,
          created: created,
          completed: false,
          photos: const [],
          thumbnail: thumbnail,
          polyline: null,
          distanceM: null,
          gainM: null,
          durationS: null,
          text: _plainText(item['description']),
          likeCount: 0,
          likedByMe: false,
        );
    }
  }

  /// Converts a Meilisearch `/search/trails` hit into a [CommunityPost].
  static CommunityPost fromSearchHit(
    TrailSearchResult hit, {
    String? myActorId,
    String baseUrl = kDefaultServerUrl,
  }) {
    final authorId = hit.author.isNotEmpty ? hit.author : null;
    final authorHandle = hit.authorName.isNotEmpty ? hit.authorName : null;
    final authorAvatar = resolveCommunityFileUrl(
      hit.authorAvatar,
      collectionId: 'actors',
      recordId: authorId ?? '',
      baseUrl: baseUrl,
    );
    final thumbnail = resolveCommunityFileUrl(
      hit.thumbnail,
      collectionId: hit.collectionId,
      recordId: hit.id,
      baseUrl: baseUrl,
    );
    final created = hit.created > 0
        ? DateTime.fromMillisecondsSinceEpoch(
            hit.created * 1000,
            isUtc: true,
          ).toLocal()
        : DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

    return CommunityPost(
      id: hit.id,
      kind: CommunityPostKind.trail,
      trailId: hit.id,
      authorId: authorId,
      authorName: hit.authorName,
      authorHandle: authorHandle,
      authorAvatar: authorAvatar,
      title: hit.name,
      location: hit.location.isNotEmpty ? hit.location : null,
      created: created,
      completed: hit.completed,
      photos: const [],
      thumbnail: thumbnail,
      polyline: (hit.polyline != null && hit.polyline!.isNotEmpty)
          ? hit.polyline
          : null,
      distanceM: hit.distance > 0 ? hit.distance : null,
      gainM: hit.elevationGain > 0 ? hit.elevationGain : null,
      durationS: hit.duration > 0 ? hit.duration : null,
      text: _plainText(hit.description),
      likeCount: hit.likeCount,
      likedByMe:
          myActorId != null &&
          myActorId.isNotEmpty &&
          (hit.likes?.contains(myActorId) ?? false),
    );
  }
}

Map<String, dynamic>? _asMap(Object? raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) return Map<String, dynamic>.from(raw);
  return null;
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
    return DateTime.fromMillisecondsSinceEpoch(
      raw.toInt() * 1000,
      isUtc: true,
    ).toLocal();
  }
  return null;
}

String? _plainText(Object? raw) {
  if (raw is! String || raw.trim().isEmpty) return null;
  final formatted = formatHtmlAsText(raw).trim();
  return formatted.isEmpty ? null : formatted;
}

List<String> _resolvePhotoList(
  Object? raw, {
  required String collectionId,
  required String recordId,
  required String baseUrl,
}) {
  if (raw is! List) return const [];
  final resolved = <String>[];
  for (final entry in raw) {
    if (entry is String) {
      final url = resolveCommunityFileUrl(
        entry,
        collectionId: collectionId,
        recordId: recordId,
        baseUrl: baseUrl,
      );
      if (url != null) resolved.add(url);
    }
  }
  return List<String>.unmodifiable(resolved);
}

String? _resolveTrailThumbnail(
  Object? rawThumbnail, {
  required List<String> photos,
  required String collectionId,
  required String recordId,
  required String baseUrl,
}) {
  if (rawThumbnail is num) {
    final idx = rawThumbnail.toInt();
    if (idx >= 0 && idx < photos.length) {
      return photos[idx];
    }
  }
  if (rawThumbnail is String && rawThumbnail.trim().isNotEmpty) {
    return resolveCommunityFileUrl(
      rawThumbnail,
      collectionId: collectionId,
      recordId: recordId,
      baseUrl: baseUrl,
    );
  }
  return photos.isNotEmpty ? photos.first : null;
}

bool _isLikedByMe(
  Map<String, dynamic> item,
  Map<String, dynamic>? itemExpand,
  String? myActorId,
) {
  if (myActorId == null || myActorId.isEmpty) return false;
  final likes = item['likes'];
  if (likes is List && likes.contains(myActorId)) {
    return true;
  }
  final expandedLikes = itemExpand?['trail_like_via_trail'];
  if (expandedLikes is List) {
    for (final entry in expandedLikes) {
      final map = _asMap(entry);
      if (map != null && map['actor'] == myActorId) {
        return true;
      }
    }
  }
  return false;
}
