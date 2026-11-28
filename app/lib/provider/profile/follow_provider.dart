import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/follow.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';

part 'follow_provider.g.dart';

@riverpod
class FollowNotifier extends _$FollowNotifier {
  String? _loadedForActorId;
  Future<void>? _pendingToggle;
  bool _queuedToggle = false;

  @override
  FutureOr<FollowState> build(String profileActorId) async {
    final api = ref.read(apiProvider);
    final user = ref.watch(authProvider).value;
    if (user == null) {
      _loadedForActorId = null;
      return const FollowState(isFollowing: false);
    }

    final response = await api.get(
      '/follow',
      queryParameters: {
        'filter': "follower='${user.actorId}'&&followee='$profileActorId'",
      },
    );

    final items = (response.data['items'] as List?) ?? [];
    _loadedForActorId = user.actorId;
    if (items.isEmpty) return const FollowState(isFollowing: false);
    final follow = items.first as Map<String, dynamic>;
    return FollowState(
      isFollowing: true,
      followRecordId: follow['id'] as String,
    );
  }

  Future<void> toggle() async {
    final user = ref.read(authProvider).value;
    if (user == null) return;
    if (ref.read(pendingConsentsProvider).isNotEmpty) return;

    if (_pendingToggle != null) {
      _queuedToggle = true;
      await _pendingToggle;
      return;
    }

    final op = _runToggleLoop();
    _pendingToggle = op;
    try {
      await op;
    } finally {
      if (identical(_pendingToggle, op)) {
        _pendingToggle = null;
      }
    }
  }

  Future<void> _runToggleLoop() async {
    // Keep the autoDispose provider alive across the async hydration and
    // network write — e.g. when called right after `requireAccount` returns
    // before the follow button has rebuilt to watch `followProvider`.
    final link = ref.keepAlive();
    try {
      var shouldRun = true;
      while (shouldRun) {
        shouldRun = false;
        if (!ref.mounted) return;
        final user = ref.read(authProvider).value;
        if (user == null) return;
        if (ref.read(pendingConsentsProvider).isNotEmpty) return;

        // After a guest signs in through the account gate, the follow status
        // for the signed-in account may not have been fetched yet (or is still
        // rebuilding). Refresh/wait first so we never create a duplicate follow
        // when the user already follows this profile. When an already-loaded
        // signed-in follow state is merely reloading, wait for it and still
        // apply the user's toggle instead of dropping the tap.
        final wasUnloadedForUser = _loadedForActorId != user.actorId;
        final wasGuestPlaceholder =
            wasUnloadedForUser && !(state.hasValue && state.value!.isFollowing);
        if (state.isLoading || wasUnloadedForUser) {
          if (!state.isLoading) {
            ref.invalidateSelf();
          }
          final hydrated = await future;
          if (!ref.mounted) return;
          if (wasGuestPlaceholder && hydrated.isFollowing) {
            if (_queuedToggle) {
              _queuedToggle = false;
              shouldRun = true;
            }
            continue;
          }
        }

        final current = state.value;
        if (current == null || current.isLoading) return;

        final wasFollowing = current.isFollowing;

        // Optimistic flip
        state = AsyncData(
          current.copyWith(isFollowing: !wasFollowing, isLoading: true),
        );

        try {
          final api = ref.read(apiProvider);
          if (!wasFollowing) {
            // Follow — PUT /api/v1/follow  body: { followee: profileActorId }
            final response = await api.put(
              '/follow',
              data: {'followee': profileActorId},
            );
            if (!ref.mounted) return;
            final newId =
                (response.data as Map<String, dynamic>)['id'] as String;
            state = AsyncData(
              FollowState(isFollowing: true, followRecordId: newId),
            );
          } else {
            // Unfollow — DELETE /api/v1/follow/:id
            await api.delete('/follow/${current.followRecordId}');
            if (!ref.mounted) return;
            state = AsyncData(const FollowState(isFollowing: false));
          }
        } catch (_) {
          if (!ref.mounted) return;
          // Roll back optimistic update and show error toast
          state = AsyncData(current.copyWith(isLoading: false));
          ref
              .read(toastProvider.notifier)
              .add(
                ToastMessage(
                  type: ToastType.error,
                  icon: FontAwesomeIcons.circleExclamation,
                  text: wasFollowing
                      ? 'Failed to unfollow.'
                      : 'Failed to follow.',
                ),
              );
        }

        if (_queuedToggle && ref.mounted) {
          _queuedToggle = false;
          shouldRun = true;
        }
      }
    } finally {
      link.close();
    }
  }
}
