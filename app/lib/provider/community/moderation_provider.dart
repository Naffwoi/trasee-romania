import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';

/// Target content type accepted by `POST /moderation/reports`.
enum ContentReportTargetType {
  trail('trail'),
  summitLog('summit_log'),
  list('list'),
  comment('comment');

  const ContentReportTargetType(this.wireValue);
  final String wireValue;

  static ContentReportTargetType fromPostKind(CommunityPostKind kind) =>
      switch (kind) {
        CommunityPostKind.trail => ContentReportTargetType.trail,
        CommunityPostKind.summitLog => ContentReportTargetType.summitLog,
        CommunityPostKind.list => ContentReportTargetType.list,
      };
}

/// Moderation report reason accepted by `POST /moderation/reports`.
enum ContentReportReason {
  inappropriate('inappropriate'),
  dangerousInfo('dangerous_info'),
  privacy('privacy'),
  spam('spam'),
  harassment('harassment');

  const ContentReportReason(this.wireValue);
  final String wireValue;
}

/// Result of submitting a content report.
enum ModerationReportResult { submitted, rateLimited, failed }

/// Client-side moderation state for optimistic hiding of blocked authors
/// and locally reported items across feeds and comments.
class ModerationState {
  const ModerationState({
    this.blockedActorIds = const <String>{},
    this.hiddenTargets = const <String>{},
  });

  final Set<String> blockedActorIds;
  final Set<String> hiddenTargets;

  static String targetKey(ContentReportTargetType type, String id) =>
      '${type.wireValue}:$id';

  bool isAuthorBlocked(String? actorId) =>
      actorId != null &&
      actorId.isNotEmpty &&
      blockedActorIds.contains(actorId);

  bool isTargetHidden(ContentReportTargetType type, String id) =>
      id.isNotEmpty && hiddenTargets.contains(targetKey(type, id));

  ModerationState copyWith({
    Set<String>? blockedActorIds,
    Set<String>? hiddenTargets,
  }) {
    return ModerationState(
      blockedActorIds: blockedActorIds ?? this.blockedActorIds,
      hiddenTargets: hiddenTargets ?? this.hiddenTargets,
    );
  }
}

final moderationProvider =
    NotifierProvider<ModerationNotifier, ModerationState>(
      ModerationNotifier.new,
    );

class ModerationNotifier extends Notifier<ModerationState> {
  @override
  ModerationState build() {
    // Reset local optimistic moderation state whenever the signed-in account changes.
    ref.watch(authProvider.select((a) => a.value?.id));
    return const ModerationState();
  }

  /// Syncs the signed-in user's blocked actor IDs from `/moderation/blocks`.
  Future<void> loadBlockedAuthors() async {
    final user = ref.read(authProvider).value;
    if (user == null) return;
    try {
      final api = ref.read(apiProvider);
      final response = await api.get<dynamic>('/moderation/blocks');
      final data = response.data;
      if (data is Map && data['blocked_actor_ids'] is List) {
        final ids = (data['blocked_actor_ids'] as List)
            .whereType<String>()
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toSet();
        if (!ref.mounted) return;
        state = state.copyWith(
          blockedActorIds: {...state.blockedActorIds, ...ids},
        );
      }
    } catch (_) {
      // Keep existing local state on transient failures.
    }
  }

  /// Submits a content report to `POST /moderation/reports`.
  /// On success, hides the target locally for the reporter immediately.
  Future<ModerationReportResult> reportContent({
    required ContentReportTargetType targetType,
    required String targetId,
    required ContentReportReason reason,
    String? note,
  }) async {
    final trimmedId = targetId.trim();
    if (trimmedId.isEmpty) return ModerationReportResult.failed;

    final payload = <String, dynamic>{
      'target_type': targetType.wireValue,
      'target_id': trimmedId,
      'reason': reason.wireValue,
    };
    final trimmedNote = note?.trim();
    if (trimmedNote != null && trimmedNote.isNotEmpty) {
      payload['note'] = trimmedNote;
    }

    try {
      final api = ref.read(apiProvider);
      await api.post<dynamic>('/moderation/reports', data: payload);
      if (!ref.mounted) return ModerationReportResult.submitted;
      state = state.copyWith(
        hiddenTargets: {
          ...state.hiddenTargets,
          ModerationState.targetKey(targetType, trimmedId),
        },
      );
      return ModerationReportResult.submitted;
    } on DioException catch (e) {
      if (e.response?.statusCode == 429) {
        return ModerationReportResult.rateLimited;
      }
      return ModerationReportResult.failed;
    } catch (_) {
      return ModerationReportResult.failed;
    }
  }

  /// Optimistically hides all content by [actorId] and persists the block via
  /// `POST /moderation/blocks`. Rolls back if the request fails.
  Future<bool> blockAuthor(String actorId) async {
    final trimmed = actorId.trim();
    if (trimmed.isEmpty) return false;

    final hadAlready = state.blockedActorIds.contains(trimmed);
    if (!hadAlready) {
      state = state.copyWith(
        blockedActorIds: {...state.blockedActorIds, trimmed},
      );
    }

    try {
      final api = ref.read(apiProvider);
      await api.post<dynamic>(
        '/moderation/blocks',
        data: <String, dynamic>{'blocked': trimmed},
      );
      return true;
    } catch (_) {
      if (!ref.mounted) return false;
      if (!hadAlready) {
        final reverted = Set<String>.from(state.blockedActorIds)
          ..remove(trimmed);
        state = state.copyWith(blockedActorIds: reverted);
      }
      return false;
    }
  }

  /// Optimistically removes [actorId] from blocked authors and deletes the
  /// server block via `DELETE /moderation/blocks/{actorId}`.
  Future<bool> unblockAuthor(String actorId) async {
    final trimmed = actorId.trim();
    if (trimmed.isEmpty) return false;

    final hadBefore = state.blockedActorIds.contains(trimmed);
    if (hadBefore) {
      final updated = Set<String>.from(state.blockedActorIds)..remove(trimmed);
      state = state.copyWith(blockedActorIds: updated);
    }

    try {
      final api = ref.read(apiProvider);
      await api.delete<dynamic>('/moderation/blocks/$trimmed');
      return true;
    } catch (_) {
      if (!ref.mounted) return false;
      if (hadBefore) {
        state = state.copyWith(
          blockedActorIds: {...state.blockedActorIds, trimmed},
        );
      }
      return false;
    }
  }
}
