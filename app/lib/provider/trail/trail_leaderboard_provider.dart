import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:hiiko/models/trail_leaderboard.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';

part 'trail_leaderboard_provider.g.dart';

@riverpod
Future<TrailLeaderboard> trailLeaderboard(
  Ref ref,
  String trailId,
  LeaderboardPeriod period,
) async {
  // E4: mock (skeleton), local-only and empty ids have no server board.
  if (!isLiveSummaryTrailId(trailId)) {
    return TrailLeaderboard(trailId: trailId, period: period, totalAscents: 0);
  }
  final api = ref.watch(apiProvider);
  final response = await api.get(
    '/live/trail/$trailId/leaderboard',
    queryParameters: {'period': period.name, 'limit': 20},
  );
  final data = response.data;
  if (data is! Map) {
    throw Exception('Invalid trail leaderboard payload from server');
  }
  return TrailLeaderboard.fromJson(Map<String, dynamic>.from(data));
}
