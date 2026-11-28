import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:geolocator/geolocator.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';
import 'package:hiiko/provider/journal/journal_providers.dart';
import 'package:hiiko/provider/map_camera_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/journal/my_hikes_repository.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/journal/massifs.dart';
import 'package:hiiko/util/pb_filter.dart';

/// Tabs shown at the top of the Comunitate screen.
enum CommunityTab { friends, nearby, country }

/// Fallback map center (geographic center of Romania) used when neither GPS
/// nor a saved map camera center is available.
const Geographic kDefaultCommunityCenter = Geographic(
  lat: 45.9432,
  lon: 24.9668,
);

const int _kCommunityPerPage = 10;
const int _kNearbyRadiusMeters = 50000;

/// Checks the last known GPS position WITHOUT ever prompting for location
/// permission. Returns `null` if permission is denied/unavailable or no fix
/// is cached. Overrideable in tests.
final lastKnownPositionProvider = FutureProvider.autoDispose<Geographic?>((
  ref,
) async {
  try {
    final permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever ||
        permission == LocationPermission.unableToDetermine) {
      return null;
    }
    final pos = await Geolocator.getLastKnownPosition();
    if (pos == null) return null;
    return Geographic(lat: pos.latitude, lon: pos.longitude);
  } catch (_) {
    return null;
  }
});

/// Resolves the massif name for an encoded [polyline] via D4-J's massif index.
final communityMassifNameProvider = FutureProvider.family<String?, String>((
  ref,
  polyline,
) async {
  if (polyline.isEmpty) return null;
  final track = decodePolylineTrack(polyline, maxPoints: 80);
  if (track.isEmpty) return null;
  List<Massif> massifs;
  try {
    massifs = await ref.watch(journalMassifsProvider.future);
  } catch (_) {
    massifs = kDefaultRomaniaMassifs;
  }
  return massifForTrack(track, massifs: massifs)?.name;
});

/// Comment count for a trail, fetched via PocketBase `GET /comment` with
/// `perPage=1&fields=id` so only `totalItems` is read.
final commentCountProvider = FutureProvider.autoDispose.family<int, String>(
  (ref, trailId) async {
    if (trailId.isEmpty) return 0;
    if (!ref.watch(onlineStatusProvider)) return 0;
    final api = ref.watch(apiProvider);
    final response = await api.get<dynamic>(
      '/comment',
      queryParameters: {
        'filter': "trail='${escapePbFilterValue(trailId)}'",
        'perPage': 1,
        'fields': 'id',
      },
    );
    final data = response.data;
    if (data is Map) {
      final total = data['totalItems'];
      if (total is num) return total.toInt();
    }
    return 0;
  },
);

/// Paginated state for one Comunitate feed tab.
class CommunityFeedState {
  const CommunityFeedState({
    required this.items,
    required this.page,
    required this.totalPages,
    this.isLoadingMore = false,
    this.isGuest = false,
    this.usedMapFallback = false,
    this.isOffline = false,
  });

  final List<CommunityPost> items;
  final int page;
  final int totalPages;
  final bool isLoadingMore;
  final bool isGuest;
  final bool usedMapFallback;
  final bool isOffline;

  bool get hasMore => page < totalPages;

  CommunityFeedState copyWith({
    List<CommunityPost>? items,
    int? page,
    int? totalPages,
    bool? isLoadingMore,
    bool? isGuest,
    bool? usedMapFallback,
    bool? isOffline,
  }) {
    return CommunityFeedState(
      items: items ?? this.items,
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isGuest: isGuest ?? this.isGuest,
      usedMapFallback: usedMapFallback ?? this.usedMapFallback,
      isOffline: isOffline ?? this.isOffline,
    );
  }
}

final communityFeedProvider = AsyncNotifierProvider.autoDispose
    .family<CommunityFeedNotifier, CommunityFeedState, CommunityTab>(
      CommunityFeedNotifier.new,
    );

class CommunityFeedNotifier extends AsyncNotifier<CommunityFeedState> {
  CommunityFeedNotifier(this.tab);

  final CommunityTab tab;
  Geographic? _nearbyCenter;
  bool _nearbyFallback = false;

  String _serverBaseUrl() {
    final base = ref.read(apiProvider).options.baseUrl;
    if (base.isEmpty) return kDefaultServerUrl;
    const apiSuffix = '/api/v1';
    return base.endsWith(apiSuffix)
        ? base.substring(0, base.length - apiSuffix.length)
        : base;
  }

  @override
  Future<CommunityFeedState> build() async {
    final user = ref.watch(authProvider).value;
    final isOnline = ref.watch(onlineStatusProvider);

    if (!isOnline) {
      return const CommunityFeedState(
        items: [],
        page: 1,
        totalPages: 1,
        isOffline: true,
      );
    }

    if (tab == CommunityTab.friends && user == null) {
      return const CommunityFeedState(
        items: [],
        page: 1,
        totalPages: 1,
        isGuest: true,
      );
    }

    if (tab == CommunityTab.nearby) {
      final gps = await ref.watch(lastKnownPositionProvider.future);
      if (gps != null) {
        _nearbyCenter = gps;
        _nearbyFallback = false;
      } else {
        final cam = ref.read(mapCameraProvider);
        _nearbyCenter = cam?.center ?? kDefaultCommunityCenter;
        _nearbyFallback = true;
      }
    }

    return _fetchPage(page: 1, myActorId: user?.actorId);
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null ||
        current.isLoadingMore ||
        !current.hasMore ||
        current.isGuest ||
        current.isOffline ||
        !ref.read(onlineStatusProvider)) {
      return;
    }

    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      final myActorId = ref.read(authProvider).value?.actorId;
      final next = await _fetchPage(
        page: current.page + 1,
        myActorId: myActorId,
      );
      if (!ref.mounted) return;
      state = AsyncData(
        current.copyWith(
          items: [...current.items, ...next.items],
          page: next.page,
          totalPages: next.totalPages,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  void updatePostLike({
    required String trailId,
    required bool likedByMe,
    required int likeCount,
  }) {
    final current = state.asData?.value;
    if (current == null) return;
    final updated = current.items
        .map(
          (p) => (p.kind == CommunityPostKind.trail && p.trailId == trailId)
              ? p.copyWith(likedByMe: likedByMe, likeCount: likeCount)
              : p,
        )
        .toList(growable: false);
    state = AsyncData(current.copyWith(items: updated));
  }

  /// Optimistically removes all posts by [actorId] from this tab's feed.
  void hideAuthor(String actorId) {
    final current = state.asData?.value;
    if (current == null || actorId.isEmpty) return;
    final updated = current.items
        .where((p) => p.authorId != actorId)
        .toList(growable: false);
    state = AsyncData(current.copyWith(items: updated));
  }

  /// Optimistically removes a single reported post from this tab's feed.
  void hidePost(CommunityPostKind kind, String postId) {
    final current = state.asData?.value;
    if (current == null || postId.isEmpty) return;
    final updated = current.items
        .where((p) => !(p.kind == kind && p.id == postId))
        .toList(growable: false);
    state = AsyncData(current.copyWith(items: updated));
  }

  List<CommunityPost> _filterModerated(List<CommunityPost> posts) {
    if (!ref.mounted) return posts;
    final mod = ref.read(moderationProvider);
    if (mod.blockedActorIds.isEmpty && mod.hiddenTargets.isEmpty) {
      return posts;
    }
    return posts
        .where(
          (p) =>
              !mod.isAuthorBlocked(p.authorId) &&
              !mod.isTargetHidden(
                ContentReportTargetType.fromPostKind(p.kind),
                p.id,
              ),
        )
        .toList(growable: false);
  }

  Future<CommunityFeedState> _fetchPage({
    required int page,
    required String? myActorId,
  }) async {
    final api = ref.read(apiProvider);
    final baseUrl = _serverBaseUrl();

    switch (tab) {
      case CommunityTab.friends:
        final actorId = myActorId;
        if (actorId == null || actorId.isEmpty) {
          return const CommunityFeedState(
            items: [],
            page: 1,
            totalPages: 1,
            isGuest: true,
          );
        }
        final response = await api.get<dynamic>(
          '/feed',
          queryParameters: {
            'sort': '-created',
            'perPage': _kCommunityPerPage,
            'page': page,
            'filter': "author!='$actorId'",
            'expand': 'author',
          },
        );
        final data = response.data is Map
            ? Map<String, dynamic>.from(response.data as Map)
            : const <String, dynamic>{};
        final rawItems = data['items'] is List
            ? data['items'] as List<dynamic>
            : const <dynamic>[];
        final posts = <CommunityPost>[];
        for (final entry in rawItems) {
          if (entry is Map) {
            final post = CommunityPost.fromFeedRow(
              Map<String, dynamic>.from(entry),
              myActorId: actorId,
              baseUrl: baseUrl,
            );
            if (post != null) posts.add(post);
          }
        }
        return CommunityFeedState(
          items: _filterModerated(posts),
          page: (data['page'] as num?)?.toInt() ?? page,
          totalPages: (data['totalPages'] as num?)?.toInt() ?? 1,
        );

      case CommunityTab.nearby:
        final center = _nearbyCenter ?? kDefaultCommunityCenter;
        final filter =
            'public = true AND _geoRadius(${center.lat}, ${center.lon}, $_kNearbyRadiusMeters)';
        return _fetchSearchPage(
          filter: filter,
          page: page,
          myActorId: myActorId,
          baseUrl: baseUrl,
          usedMapFallback: _nearbyFallback,
        );

      case CommunityTab.country:
        return _fetchSearchPage(
          filter: 'public = true',
          page: page,
          myActorId: myActorId,
          baseUrl: baseUrl,
          usedMapFallback: false,
        );
    }
  }

  Future<CommunityFeedState> _fetchSearchPage({
    required String filter,
    required int page,
    required String? myActorId,
    required String baseUrl,
    required bool usedMapFallback,
  }) async {
    final api = ref.read(apiProvider);
    final response = await api.post<dynamic>(
      '/search/trails',
      data: <String, dynamic>{
        'q': '',
        'options': <String, dynamic>{
          'filter': [filter],
          'sort': ['created:desc'],
          'hitsPerPage': _kCommunityPerPage,
          'page': page,
        },
      },
    );

    final data = response.data is Map
        ? Map<String, dynamic>.from(response.data as Map)
        : const <String, dynamic>{};
    final rawHits = data['hits'] is List
        ? data['hits'] as List<dynamic>
        : const <dynamic>[];

    final posts = <CommunityPost>[];
    for (final entry in rawHits) {
      if (entry is Map) {
        try {
          final hit = TrailSearchResult.fromJson(
            Map<String, dynamic>.from(entry),
          );
          posts.add(
            CommunityPost.fromSearchHit(
              hit,
              myActorId: myActorId,
              baseUrl: baseUrl,
            ),
          );
        } catch (_) {
          // Skip malformed hits rather than breaking the whole feed.
        }
      }
    }

    final resolvedPage = (data['page'] as num?)?.toInt() ?? page;
    final totalPages =
        (data['totalPages'] as num?)?.toInt() ??
        (posts.length >= _kCommunityPerPage ? resolvedPage + 1 : resolvedPage);

    return CommunityFeedState(
      items: _filterModerated(posts),
      page: resolvedPage,
      totalPages: totalPages,
      usedMapFallback: usedMapFallback,
    );
  }
}

const int kCommunityReelsLimit = 20;

const Object _kUnsetCursor = Object();

/// Paginated state for one vertical Reels Comunitate feed tab (`E7`).
class CommunityReelsState {
  const CommunityReelsState({
    required this.items,
    this.nextCursor,
    this.hasMore = false,
    this.isLoadingMore = false,
    this.isGuest = false,
    this.usedMapFallback = false,
    this.isOffline = false,
    this.usedLegacyFallback = false,
  });

  final List<CommunityReelItem> items;
  final String? nextCursor;
  final bool hasMore;
  final bool isLoadingMore;
  final bool isGuest;
  final bool usedMapFallback;
  final bool isOffline;
  final bool usedLegacyFallback;

  CommunityReelsState copyWith({
    List<CommunityReelItem>? items,
    Object? nextCursor = _kUnsetCursor,
    bool? hasMore,
    bool? isLoadingMore,
    bool? isGuest,
    bool? usedMapFallback,
    bool? isOffline,
    bool? usedLegacyFallback,
  }) {
    return CommunityReelsState(
      items: items ?? this.items,
      nextCursor: identical(nextCursor, _kUnsetCursor)
          ? this.nextCursor
          : nextCursor as String?,
      hasMore: hasMore ?? this.hasMore,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
      isGuest: isGuest ?? this.isGuest,
      usedMapFallback: usedMapFallback ?? this.usedMapFallback,
      isOffline: isOffline ?? this.isOffline,
      usedLegacyFallback: usedLegacyFallback ?? this.usedLegacyFallback,
    );
  }
}

final communityReelsProvider = AsyncNotifierProvider.autoDispose
    .family<CommunityReelsNotifier, CommunityReelsState, CommunityTab>(
      CommunityReelsNotifier.new,
    );

class CommunityReelsNotifier extends AsyncNotifier<CommunityReelsState> {
  CommunityReelsNotifier(this.tab);

  final CommunityTab tab;
  Geographic? _nearbyCenter;
  bool _nearbyFallback = false;

  String _serverBaseUrl() {
    final base = ref.read(apiProvider).options.baseUrl;
    if (base.isEmpty) return kDefaultServerUrl;
    const apiSuffix = '/api/v1';
    return base.endsWith(apiSuffix)
        ? base.substring(0, base.length - apiSuffix.length)
        : base;
  }

  String get _tabWireValue => switch (tab) {
    CommunityTab.friends => 'friends',
    CommunityTab.nearby => 'nearby',
    CommunityTab.country => 'country',
  };

  @override
  Future<CommunityReelsState> build() async {
    final user = ref.watch(authProvider).value;
    final isOnline = ref.watch(onlineStatusProvider);

    if (!isOnline) {
      return const CommunityReelsState(items: [], isOffline: true);
    }

    if (tab == CommunityTab.friends && user == null) {
      return const CommunityReelsState(items: [], isGuest: true);
    }

    if (tab == CommunityTab.nearby) {
      final gps = await ref.watch(lastKnownPositionProvider.future);
      if (gps != null) {
        _nearbyCenter = gps;
        _nearbyFallback = false;
      } else {
        final cam = ref.read(mapCameraProvider);
        _nearbyCenter = cam?.center ?? kDefaultCommunityCenter;
        _nearbyFallback = true;
      }
    }

    final link = ref.keepAlive();
    try {
      return await _fetchReelsPage(cursor: null);
    } finally {
      link.close();
    }
  }

  Future<void> refresh() async {
    final wasFallback = state.asData?.value.usedLegacyFallback ?? false;
    if (wasFallback) {
      ref.invalidate(communityFeedProvider(tab));
    }
    ref.invalidateSelf();
    await future;
  }

  Future<void> loadMore() async {
    final current = state.asData?.value;
    if (current == null ||
        current.isLoadingMore ||
        !current.hasMore ||
        current.isGuest ||
        current.isOffline ||
        !ref.read(onlineStatusProvider)) {
      return;
    }

    state = AsyncData(current.copyWith(isLoadingMore: true));
    try {
      if (current.usedLegacyFallback) {
        await ref.read(communityFeedProvider(tab).notifier).loadMore();
        if (!ref.mounted) return;
        final feed = ref.read(communityFeedProvider(tab)).asData?.value;
        if (feed == null) {
          state = AsyncData(current.copyWith(isLoadingMore: false));
          return;
        }
        final flattened = _filterModerated([
          for (final post in feed.items)
            ...CommunityReelItem.flattenFromPost(post),
        ]);
        state = AsyncData(
          current.copyWith(
            items: flattened,
            hasMore: feed.hasMore,
            isLoadingMore: false,
            usedMapFallback: feed.usedMapFallback,
          ),
        );
        return;
      }

      final next = await _fetchReelsPage(cursor: current.nextCursor);
      if (!ref.mounted) return;
      final seen = <String>{for (final e in current.items) e.id};
      final merged = <CommunityReelItem>[
        ...current.items,
        for (final item in next.items)
          if (seen.add(item.id)) item,
      ];
      state = AsyncData(
        current.copyWith(
          items: merged,
          nextCursor: next.nextCursor,
          hasMore: next.hasMore,
          isLoadingMore: false,
        ),
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = AsyncData(current.copyWith(isLoadingMore: false));
    }
  }

  /// Optimistically toggles like on [item] (and all slides sharing its
  /// `summitLogId` or fallback `trailId`). Returns `true` on success.
  Future<bool> toggleLike(CommunityReelItem item) async {
    final current = state.asData?.value;
    if (current == null) return false;

    final user = ref.read(authProvider).value;
    if (user == null) return false;

    final isSummitLog = item.isSummitLog;
    final trailId = item.trailId;
    if (!isSummitLog && (trailId == null || trailId.isEmpty)) {
      return false;
    }

    final prevItems = current.items;
    final nextLiked = !item.likedByMe;
    final nextCount = nextLiked
        ? item.likeCount + 1
        : (item.likeCount > 0 ? item.likeCount - 1 : 0);

    bool matches(CommunityReelItem candidate) {
      if (isSummitLog) {
        return candidate.summitLogId == item.summitLogId;
      }
      return !candidate.isSummitLog && candidate.trailId == trailId;
    }

    state = AsyncData(
      current.copyWith(
        items: prevItems
            .map(
              (e) => matches(e)
                  ? e.copyWith(likedByMe: nextLiked, likeCount: nextCount)
                  : e,
            )
            .toList(growable: false),
      ),
    );

    try {
      final api = ref.read(apiProvider);
      if (isSummitLog) {
        final payload = <String, dynamic>{
          'summitLogId': item.summitLogId,
          'summit_log': item.summitLogId,
        };
        final response = nextLiked
            ? await api.put<dynamic>(
                '/community/summit-log-like',
                data: payload,
              )
            : await api.post<dynamic>(
                '/community/summit-log-like/delete',
                data: payload,
              );
        if (!ref.mounted) return true;
        final data = response.data;
        if (data is Map) {
          final serverLiked = data['likedByMe'] ?? data['liked_by_me'];
          final serverCount = data['likeCount'] ?? data['like_count'];
          final resolvedLiked = serverLiked is bool ? serverLiked : nextLiked;
          final resolvedCount = serverCount is num
              ? serverCount.toInt()
              : nextCount;
          final latest = state.asData?.value;
          if (latest != null) {
            state = AsyncData(
              latest.copyWith(
                items: latest.items
                    .map(
                      (e) => matches(e)
                          ? e.copyWith(
                              likedByMe: resolvedLiked,
                              likeCount: resolvedCount,
                            )
                          : e,
                    )
                    .toList(growable: false),
              ),
            );
          }
        }
      } else {
        final actorId = user.actorId;
        if (nextLiked) {
          await api.put<dynamic>(
            '/trail-like',
            data: {'actor': actorId, 'trail': trailId},
          );
        } else {
          await api.post<dynamic>(
            '/trail-like/delete',
            data: {'actor': actorId, 'trail': trailId},
          );
        }
      }
      return true;
    } catch (_) {
      if (!ref.mounted) return false;
      final latest = state.asData?.value;
      if (latest != null) {
        state = AsyncData(latest.copyWith(items: prevItems));
      }
      return false;
    }
  }

  /// Optimistically removes all reels by [actorId] from this tab.
  void hideAuthor(String actorId) {
    final current = state.asData?.value;
    if (current == null || actorId.isEmpty) return;
    final updated = current.items
        .where((item) => item.authorId != actorId)
        .toList(growable: false);
    state = AsyncData(current.copyWith(items: updated));
  }

  /// Optimistically removes all reels belonging to post/summit-log [id].
  void hidePost(String id) {
    final current = state.asData?.value;
    if (current == null || id.isEmpty) return;
    final updated = current.items
        .where(
          (item) =>
              item.id != id &&
              item.summitLogId != id &&
              item.sourcePostId != id &&
              item.moderationTargetId != id,
        )
        .toList(growable: false);
    state = AsyncData(current.copyWith(items: updated));
  }

  List<CommunityReelItem> _filterModerated(List<CommunityReelItem> items) {
    if (!ref.mounted) return items;
    final mod = ref.read(moderationProvider);
    if (mod.blockedActorIds.isEmpty && mod.hiddenTargets.isEmpty) {
      return items;
    }
    return items
        .where(
          (item) =>
              !mod.isAuthorBlocked(item.authorId) &&
              !mod.isTargetHidden(
                item.moderationTargetType,
                item.moderationTargetId,
              ),
        )
        .toList(growable: false);
  }

  Future<CommunityReelsState> _fetchReelsPage({required String? cursor}) async {
    final api = ref.read(apiProvider);
    final baseUrl = _serverBaseUrl();
    final query = <String, dynamic>{
      'tab': _tabWireValue,
      'limit': kCommunityReelsLimit,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (tab == CommunityTab.nearby) ...{
        'lat': (_nearbyCenter ?? kDefaultCommunityCenter).lat,
        'lon': (_nearbyCenter ?? kDefaultCommunityCenter).lon,
      },
    };

    try {
      final response = await api.get<dynamic>(
        '/community/reels',
        queryParameters: query,
      );
      final raw = response.data;
      if (raw is! Map || raw['items'] is! List) {
        if (cursor == null) {
          return await _fallbackFromLegacyFeed();
        }
        return const CommunityReelsState(items: [], hasMore: false);
      }

      final data = Map<String, dynamic>.from(raw);
      final rawItems = data['items'] as List<dynamic>;
      final parsed = <CommunityReelItem>[];
      for (final entry in rawItems) {
        if (entry is Map) {
          final reel = CommunityReelItem.fromJson(
            Map<String, dynamic>.from(entry),
            baseUrl: baseUrl,
          );
          if (reel != null) parsed.add(reel);
        }
      }

      final rawNext =
          data['nextCursor'] ?? data['next_cursor'] ?? data['cursor'];
      final nextCursor = rawNext is String && rawNext.trim().isNotEmpty
          ? rawNext.trim()
          : null;
      final hasMoreField = data['hasMore'] ?? data['has_more'];
      final hasMore = hasMoreField is bool
          ? hasMoreField
          : (nextCursor != null && nextCursor.isNotEmpty);

      return CommunityReelsState(
        items: _filterModerated(parsed),
        nextCursor: nextCursor,
        hasMore: hasMore,
        usedMapFallback: tab == CommunityTab.nearby && _nearbyFallback,
      );
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (cursor == null &&
          (status == 404 || status == 405 || status == 501)) {
        return _fallbackFromLegacyFeed();
      }
      rethrow;
    }
  }

  Future<CommunityReelsState> _fallbackFromLegacyFeed() async {
    if (!ref.mounted) return const CommunityReelsState(items: []);
    final feed = await ref.read(communityFeedProvider(tab).future);
    final flattened = <CommunityReelItem>[
      for (final post in feed.items) ...CommunityReelItem.flattenFromPost(post),
    ];
    return CommunityReelsState(
      items: _filterModerated(flattened),
      hasMore: feed.hasMore,
      isGuest: feed.isGuest,
      isOffline: feed.isOffline,
      usedMapFallback: feed.usedMapFallback,
      usedLegacyFallback: true,
    );
  }
}
