import 'package:flutter/foundation.dart';
import 'package:hiiko/i18n/app_localizations.dart';

/// Wire-mapped notification types emitted by the backend.
enum AppNotificationType {
  newFollower,
  trailComment,
  trailShare,
  listShare,
  summitLogCreate,
  trailLike,
  commentMention,
  trailMention,
  summitLogMention,
  unknown,
}

AppNotificationType _parseNotificationType(String? raw) => switch (raw) {
  'new_follower' => AppNotificationType.newFollower,
  'trail_comment' => AppNotificationType.trailComment,
  'trail_share' => AppNotificationType.trailShare,
  'list_share' => AppNotificationType.listShare,
  'summit_log_create' => AppNotificationType.summitLogCreate,
  'trail_like' => AppNotificationType.trailLike,
  'comment_mention' => AppNotificationType.commentMention,
  'trail_mention' => AppNotificationType.trailMention,
  'summit_log_mention' => AppNotificationType.summitLogMention,
  _ => AppNotificationType.unknown,
};

String? _nonEmptyString(Object? raw) {
  if (raw == null) return null;
  final s = raw.toString().trim();
  return s.isEmpty ? null : s;
}

String _formatActorHandle(Map<Object?, Object?>? author) {
  if (author == null) return '';
  final preferred = (author['preferred_username'] ?? '').toString().trim();
  if (preferred.isEmpty) return '';
  if (preferred.startsWith('@')) return preferred;
  final domain = (author['domain'] ?? '').toString().trim();
  if (domain.isNotEmpty) return '@$preferred@$domain';
  return '@$preferred';
}

Map<String, String> _parseMetadata(Object? raw) {
  if (raw is! Map) return const <String, String>{};
  final result = <String, String>{};
  for (final entry in raw.entries) {
    final key = entry.key?.toString();
    final value = entry.value;
    if (key != null && key.isNotEmpty && value != null) {
      result[key] = value.toString();
    }
  }
  return Map<String, String>.unmodifiable(result);
}

/// Immutable domain model for a row in `/api/v1/notification`.
@immutable
class AppNotification {
  const AppNotification({
    required this.id,
    required this.type,
    required this.authorName,
    required this.authorHandle,
    required this.authorAvatar,
    this.authorId,
    required this.metadata,
    required this.seen,
    required this.created,
  });

  final String id;
  final AppNotificationType type;
  final String authorName;
  final String authorHandle;
  final String? authorAvatar;
  final String? authorId;
  final Map<String, String> metadata;
  final bool seen;
  final DateTime created;

  factory AppNotification.fromJson(Map<String, dynamic> json) {
    final expandRaw = json['expand'];
    final authorRaw = expandRaw is Map ? expandRaw['author'] : null;
    final author = authorRaw is Map ? authorRaw : null;

    final authorName = (author?['username'] ?? '').toString();
    final authorHandle = _formatActorHandle(author);
    final authorAvatar = _nonEmptyString(author?['icon']);
    final authorId =
        _nonEmptyString(author?['id']) ?? _nonEmptyString(json['author']);
    final createdRaw = (json['created'] ?? '').toString();

    return AppNotification(
      id: (json['id'] ?? '').toString(),
      type: _parseNotificationType(json['type']?.toString()),
      authorName: authorName,
      authorHandle: authorHandle,
      authorAvatar: authorAvatar,
      authorId: authorId,
      metadata: _parseMetadata(json['metadata']),
      seen: json['seen'] == true,
      created:
          DateTime.tryParse(createdRaw) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }

  AppNotification copyWith({
    String? id,
    AppNotificationType? type,
    String? authorName,
    String? authorHandle,
    String? authorAvatar,
    String? authorId,
    Map<String, String>? metadata,
    bool? seen,
    DateTime? created,
  }) {
    return AppNotification(
      id: id ?? this.id,
      type: type ?? this.type,
      authorName: authorName ?? this.authorName,
      authorHandle: authorHandle ?? this.authorHandle,
      authorAvatar: authorAvatar ?? this.authorAvatar,
      authorId: authorId ?? this.authorId,
      metadata: metadata ?? this.metadata,
      seen: seen ?? this.seen,
      created: created ?? this.created,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppNotification &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          type == other.type &&
          authorName == other.authorName &&
          authorHandle == other.authorHandle &&
          authorAvatar == other.authorAvatar &&
          authorId == other.authorId &&
          mapEquals(metadata, other.metadata) &&
          seen == other.seen &&
          created == other.created;

  @override
  int get hashCode => Object.hash(
    id,
    type,
    authorName,
    authorHandle,
    authorAvatar,
    authorId,
    Object.hashAllUnordered(
      metadata.entries.map((e) => Object.hash(e.key, e.value)),
    ),
    seen,
    created,
  );
}

/// Resolves the in-app GoRouter destination for [n], or `null` when required
/// target metadata is absent or the type is unknown.
String? notificationTarget(AppNotification n) {
  switch (n.type) {
    case AppNotificationType.trailLike:
    case AppNotificationType.trailComment:
    case AppNotificationType.summitLogCreate:
    case AppNotificationType.commentMention:
    case AppNotificationType.summitLogMention:
      final trailId = n.metadata['trail_id']?.trim() ?? '';
      return trailId.isNotEmpty ? '/trail/$trailId' : null;
    case AppNotificationType.trailMention:
      // Server rows carry metadata {id, author}; `id` is the trail id.
      final trailId = n.metadata['trail_id']?.trim() ?? '';
      final id = n.metadata['id']?.trim() ?? '';
      final target = trailId.isNotEmpty ? trailId : id;
      return target.isNotEmpty ? '/trail/$target' : null;
    case AppNotificationType.newFollower:
      final follower = n.metadata['follower']?.trim() ?? '';
      final handle = follower.isNotEmpty ? follower : n.authorHandle.trim();
      return handle.isNotEmpty ? '/profile/$handle' : null;
    case AppNotificationType.trailShare:
      final id = n.metadata['id']?.trim() ?? '';
      final trailId = n.metadata['trail_id']?.trim() ?? '';
      final target = id.isNotEmpty ? id : trailId;
      return target.isNotEmpty ? '/trail/$target' : null;
    case AppNotificationType.listShare:
      final listId = n.metadata['id']?.trim() ?? '';
      return listId.isNotEmpty ? '/list/$listId' : null;
    case AppNotificationType.unknown:
      return null;
  }
}

/// Formats the localized notification sentence for [n].
String notificationText(AppLocalizations l10n, AppNotification n) {
  final user = n.authorName.isNotEmpty ? n.authorName : n.authorHandle;
  final trail = n.metadata['trail_name'] ?? n.metadata['trail'] ?? '';
  switch (n.type) {
    case AppNotificationType.trailLike:
      return l10n.notif_trail_like(user, trail);
    case AppNotificationType.trailComment:
      return l10n.notif_trail_comment(user, trail);
    case AppNotificationType.newFollower:
      return l10n.notif_new_follower(user);
    case AppNotificationType.trailShare:
      return l10n.notif_trail_share(user);
    case AppNotificationType.listShare:
      return l10n.notif_list_share(user);
    case AppNotificationType.summitLogCreate:
      return l10n.notif_summit_log_create(user, trail);
    case AppNotificationType.commentMention:
    case AppNotificationType.trailMention:
    case AppNotificationType.summitLogMention:
      if (trail.trim().isEmpty) {
        // No trail name in the metadata: use the name-less variants.
        return switch (n.type) {
          AppNotificationType.commentMention =>
            l10n.settings_notification_comment_mention,
          AppNotificationType.summitLogMention =>
            l10n.settings_notification_summit_log_mention,
          _ => l10n.settings_notification_trail_mention,
        };
      }
      return l10n.notif_mention(user, trail);
    case AppNotificationType.unknown:
      return user.isNotEmpty ? user : l10n.notifications_title;
  }
}
