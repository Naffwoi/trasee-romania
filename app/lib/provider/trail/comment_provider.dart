import 'dart:math' as math;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/list_result.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';

part 'comment_provider.g.dart';

/// Covers both the 72h `tallyConditions` window and the 14d `summarizeTrailToday`
/// window so server-side condition counts are never truncated at page 1 (30 items).
const Duration kRecentConditionsWindow = Duration(days: 14);

/// Maximum pages auto-fetched during initial load when paging through a dense
/// burst of recent condition reports.
const int _kMaxAutoRecentPages = 20;

/// Injectable clock for testing recent-conditions pagination cutoff.
final commentClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

@immutable
class CommentPaginationState {
  const CommentPaginationState({
    this.page = 1,
    this.totalPages = 1,
    this.totalItems = 0,
    this.isLoadingMore = false,
  });

  final int page;
  final int totalPages;
  final int totalItems;
  final bool isLoadingMore;

  bool get hasMore => page < totalPages;

  CommentPaginationState copyWith({
    int? page,
    int? totalPages,
    int? totalItems,
    bool? isLoadingMore,
  }) {
    return CommentPaginationState(
      page: page ?? this.page,
      totalPages: totalPages ?? this.totalPages,
      totalItems: totalItems ?? this.totalItems,
      isLoadingMore: isLoadingMore ?? this.isLoadingMore,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CommentPaginationState &&
          other.page == page &&
          other.totalPages == totalPages &&
          other.totalItems == totalItems &&
          other.isLoadingMore == isLoadingMore;

  @override
  int get hashCode => Object.hash(page, totalPages, totalItems, isLoadingMore);
}

@riverpod
class CommentNotifier extends _$CommentNotifier {
  final ValueNotifier<CommentPaginationState> _pagination =
      ValueNotifier<CommentPaginationState>(const CommentPaginationState());
  bool _inFlight = false;
  int _generation = 0;

  ValueListenable<CommentPaginationState> get paginationListenable =>
      _pagination;

  CommentPaginationState get pagination => _pagination.value;

  bool get hasMore => _pagination.value.hasMore;

  bool get isLoadingMore => _pagination.value.isLoadingMore;

  Future<ListResult<Comment>> _fetchPage(
    Dio api,
    String id,
    int page,
  ) async {
    final queryParams = <String, dynamic>{
      'expand': 'author',
      'sort': '-created',
      if (page > 1) 'page': '$page',
    };
    final response = await api.get(
      '/trail/$id/comment',
      queryParameters: queryParams,
    );

    if (response.data == null) {
      throw Exception('No comment data received from server');
    }

    return ListResult.fromJson(
      response.data,
      (json) => Comment.fromJson(json as Map<String, dynamic>),
    );
  }

  @override
  FutureOr<List<Comment>> build(String trailId) async {
    final generation = ++_generation;
    _inFlight = false;
    _pagination.value = const CommentPaginationState();

    // E4: mock (skeleton), local-only and empty ids have no server comments.
    if (!isLiveSummaryTrailId(trailId)) return const <Comment>[];

    try {
      final api = ref.watch(apiProvider);
      final nowUtc = ref.read(commentClockProvider)().toUtc();
      final cutoff = nowUtc.subtract(kRecentConditionsWindow);

      var lastResult = await _fetchPage(api, trailId, 1);
      final merged = <Comment>[...lastResult.items];
      final seenIds = <String>{for (final item in merged) item.id};

      var currentPage = math.max(1, lastResult.page);
      var totalPages = math.max(1, lastResult.totalPages);

      // Because `/trail/:id/comment` sorts by `-created`, every comment inside
      // the conditions tally window lives in a contiguous prefix of pages. Keep
      // paging while the oldest item on the page is still inside the window so
      // `tallyConditions` / `summarizeTrailToday` count all server conditions.
      while (currentPage < totalPages &&
          currentPage < _kMaxAutoRecentPages &&
          lastResult.items.isNotEmpty &&
          !lastResult.items.last.created.toUtc().isBefore(cutoff)) {
        final nextResult = await _fetchPage(api, trailId, currentPage + 1);
        if (generation != _generation) return merged;
        for (final item in nextResult.items) {
          if (seenIds.add(item.id)) {
            merged.add(item);
          }
        }
        lastResult = nextResult;
        currentPage = math.max(currentPage + 1, nextResult.page);
        totalPages = math.max(1, nextResult.totalPages);
      }

      if (generation == _generation) {
        _pagination.value = CommentPaginationState(
          page: currentPage,
          totalPages: totalPages,
          totalItems: lastResult.totalItems,
          isLoadingMore: false,
        );
      }

      return merged;
    } catch (e) {
      throw Exception('Failed to fetch comments: $e');
    }
  }

  Future<void> loadMore() async {
    final current = state.value;
    if (current == null ||
        _inFlight ||
        state.isLoading ||
        !hasMore ||
        !isLiveSummaryTrailId(trailId)) {
      return;
    }

    final generation = _generation;
    final nextPage = _pagination.value.page + 1;
    _inFlight = true;
    _pagination.value = _pagination.value.copyWith(isLoadingMore: true);

    try {
      final api = ref.read(apiProvider);
      final fetched = await _fetchPage(api, trailId, nextPage);
      if (generation != _generation) return;

      final existingIds = <String>{for (final c in current) c.id};
      final merged = <Comment>[
        ...current,
        for (final c in fetched.items)
          if (existingIds.add(c.id)) c,
      ];

      _pagination.value = CommentPaginationState(
        page: math.max(nextPage, fetched.page),
        totalPages: math.max(1, fetched.totalPages),
        totalItems: fetched.totalItems,
        isLoadingMore: false,
      );
      state = AsyncData(merged);
    } catch (_) {
      if (generation == _generation) {
        _pagination.value = _pagination.value.copyWith(isLoadingMore: false);
      }
    } finally {
      if (generation == _generation) {
        _inFlight = false;
      }
    }
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}
