import 'dart:async';
import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/models/app_notification.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/paged_load_more.dart';

const int kNotificationsPerPage = 30;
const int _maxMarkSeenConcurrency = 4;

class _ResumeLifecycleObserver with WidgetsBindingObserver {
  _ResumeLifecycleObserver(this.onResumed);

  final VoidCallback onResumed;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      onResumed();
    }
  }
}

/// Unread notification badge count for the signed-in user (`0` for guests).
final unreadNotificationCountProvider =
    AsyncNotifierProvider<UnreadNotificationCountNotifier, int>(
      UnreadNotificationCountNotifier.new,
    );

class UnreadNotificationCountNotifier extends AsyncNotifier<int> {
  @override
  Future<int> build() async {
    final observer = _ResumeLifecycleObserver(() {
      unawaited(refresh());
    });
    try {
      final binding = WidgetsBinding.instance;
      binding.addObserver(observer);
      ref.onDispose(() => binding.removeObserver(observer));
    } catch (_) {
      // Bare unit tests without WidgetsBinding initialized skip lifecycle hook.
    }

    final user = ref.watch(authProvider).value;
    if (user == null) return 0;

    final api = ref.watch(apiProvider);
    return _fetchUnreadCount(api);
  }

  Future<int> _fetchUnreadCount(Dio api) async {
    final response = await api.get<dynamic>(
      '/notification',
      queryParameters: const <String, dynamic>{
        'filter': 'seen=false',
        'perPage': 1,
        'fields': 'id',
      },
    );
    final data = response.data;
    if (data is Map) {
      final total = data['totalItems'];
      if (total is int) return total < 0 ? 0 : total;
      if (total is num) return math.max(0, total.toInt());
    }
    return 0;
  }

  /// Re-fetches the unread count from the server (no-op `0` when signed out).
  Future<void> refresh() async {
    if (!ref.mounted) return;
    final user = ref.read(authProvider).value;
    if (user == null) {
      state = const AsyncData(0);
      return;
    }
    final api = ref.read(apiProvider);
    final next = await AsyncValue.guard(() => _fetchUnreadCount(api));
    if (!ref.mounted) return;
    if (next.hasValue || !state.hasValue) {
      state = next;
    }
  }

  /// Optimistically decrements the cached unread count (clamped at `0`).
  void decrement([int by = 1]) {
    if (by <= 0 || !ref.mounted) return;
    final current = state.value;
    if (current == null) return;
    state = AsyncData(math.max(0, current - by));
  }
}

/// Paged notifications inbox state.
@immutable
class NotificationsState implements PagedState {
  const NotificationsState({
    this.items = const <AppNotification>[],
    this.page = 1,
    this.totalPages = 1,
    this.totalItems = 0,
    this.isLoadingMore = false,
  });

  final List<AppNotification> items;
  @override
  final int page;
  @override
  final int totalPages;
  final int totalItems;
  final bool isLoadingMore;

  @override
  bool get hasMore => page < totalPages;

  NotificationsState copyWith({
    List<AppNotification>? items,
    int? page,
    int? totalPages,
    int? totalItems,
    bool? isLoadingMore,
  }) {
    return NotificationsState(
      items: items ?? this.items,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      totalItems: totalItems ?? this.totalItems,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }
}

/// Paginated inbox notifications for the signed-in user (empty for guests).
///
/// Auto-disposed so every time the inbox opens it loads a fresh first page
/// (otherwise a cached page has nothing unseen and the bell dot never clears).
final notificationsProvider =
    AsyncNotifierProvider.autoDispose<NotificationsNotifier, NotificationsState>(
      NotificationsNotifier.new,
    );

class NotificationsNotifier extends AsyncNotifier<NotificationsState>
    with PagedLoadMore<NotificationsState> {
  Set<String> _firstPageIds = const <String>{};
  final Set<String> _markingIds = <String>{};
  int _seenGeneration = 0;

  @override
  Future<NotificationsState> build() async {
    resetPaging();
    _seenGeneration++;
    _firstPageIds = const <String>{};
    _markingIds.clear();

    final user = ref.watch(authProvider).value;
    if (user == null) {
      return const NotificationsState();
    }

    final api = ref.watch(apiProvider);
    return _fetchPage(api, 1, isFirstPage: true);
  }

  Future<NotificationsState> _fetchPage(
    Dio api,
    int page, {
    required bool isFirstPage,
  }) async {
    final response = await api.get<dynamic>(
      '/notification',
      queryParameters: <String, dynamic>{
        'sort': '-created',
        'expand': 'author',
        'perPage': kNotificationsPerPage,
        'page': page,
      },
    );
    final data = response.data;
    final map = data is Map ? data : const <Object?, Object?>{};
    final rawItems = map['items'] is List
        ? map['items'] as List<dynamic>
        : const <dynamic>[];

    final parsed = rawItems
        .whereType<Map>()
        .map(
          (row) => AppNotification.fromJson(
            row is Map<String, dynamic> ? row : Map<String, dynamic>.from(row),
          ),
        )
        .toList(growable: false);

    if (isFirstPage) {
      _firstPageIds = parsed.map((n) => n.id).toSet();
    }

    final parsedPage = (map['page'] as num?)?.toInt() ?? page;
    final totalPages = math.max(1, (map['totalPages'] as num?)?.toInt() ?? 1);
    final totalItems = (map['totalItems'] as num?)?.toInt() ?? parsed.length;

    return NotificationsState(
      items: parsed,
      page: parsedPage,
      totalPages: totalPages,
      totalItems: totalItems,
    );
  }

  @override
  NotificationsState withLoadingMore(NotificationsState current, bool value) =>
      current.copyWith(isLoadingMore: value);

  @override
  Future<NotificationsState> appendPage(
    NotificationsState current,
    int nextPage,
  ) async {
    final api = ref.read(apiProvider);
    final fetched = await _fetchPage(api, nextPage, isFirstPage: false);
    final existingIds = current.items.map((n) => n.id).toSet();
    final merged = <AppNotification>[
      ...current.items,
      ...fetched.items.where((n) => !existingIds.contains(n.id)),
    ];
    return current.copyWith(
      items: merged,
      page: fetched.page,
      totalPages: fetched.totalPages,
      totalItems: fetched.totalItems,
    );
  }

  /// Loads the next page when [NotificationsState.hasMore] is true.
  Future<void> loadMore() => loadNextPage();

  /// Reloads page 1 from the server.
  Future<void> refresh() async {
    resetPaging();
    _seenGeneration++;
    _firstPageIds = const <String>{};
    _markingIds.clear();

    final user = ref.read(authProvider).value;
    if (user == null) {
      state = const AsyncData(NotificationsState());
      return;
    }
    final api = ref.read(apiProvider);
    state = await AsyncValue.guard(
      () => _fetchPage(api, 1, isFirstPage: true),
    );
  }

  /// Marks unseen rows from page 1 as seen (`POST /notification/{id}` with
  /// `{"seen": true}`), capped at 4 concurrent requests. Succeeded rows are
  /// updated locally and decremented from [unreadNotificationCountProvider];
  /// failed rows remain `seen: false` locally.
  Future<void> markFirstPageSeen() async {
    final current = state.value;
    if (current == null || current.items.isEmpty) return;

    final targets = current.items
        .where(
          (n) =>
              _firstPageIds.contains(n.id) &&
              !n.seen &&
              !_markingIds.contains(n.id),
        )
        .toList(growable: false);
    if (targets.isEmpty) return;

    final generation = _seenGeneration;
    for (final item in targets) {
      _markingIds.add(item.id);
    }

    final api = ref.read(apiProvider);
    final succeededIds = <String>{};
    var nextIndex = 0;
    final workerCount = math.min(_maxMarkSeenConcurrency, targets.length);

    Future<void> worker() async {
      while (nextIndex < targets.length) {
        final item = targets[nextIndex++];
        try {
          await api.post<dynamic>(
            '/notification/${item.id}',
            data: const <String, dynamic>{'seen': true},
          );
          succeededIds.add(item.id);
        } catch (_) {
          // Failed rows remain seen: false locally.
        } finally {
          _markingIds.remove(item.id);
        }
      }
    }

    await Future.wait(List<Future<void>>.generate(workerCount, (_) => worker()));

    if (!ref.mounted || generation != _seenGeneration || succeededIds.isEmpty) {
      return;
    }

    final latest = state.value;
    if (latest != null) {
      final updated = latest.items
          .map(
            (n) =>
                succeededIds.contains(n.id) && !n.seen
                    ? n.copyWith(seen: true)
                    : n,
          )
          .toList(growable: false);
      state = AsyncData(latest.copyWith(items: updated));
    }

    ref
        .read(unreadNotificationCountProvider.notifier)
        .decrement(succeededIds.length);
  }
}
