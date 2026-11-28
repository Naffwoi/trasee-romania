import 'package:hiiko/models/live/trail_live_models.dart';

class TrailConditions {
  const TrailConditions({
    this.mudCount = 0,
    this.treeCount = 0,
    this.snowCount = 0,
    this.waterCount = 0,
    this.hikerCount = 0,
  });

  final int mudCount;
  final int treeCount;
  final int snowCount;
  final int waterCount;
  final int hikerCount;

  bool get hasAny =>
      mudCount > 0 || treeCount > 0 || snowCount > 0 || waterCount > 0;
}

/// Summarizes recent (24h) live trail conditions from [reports] at [now]:
/// - `ice_mud` -> [TrailConditions.mudCount]
/// - `fallen_tree_terrain` -> [TrailConditions.treeCount]
/// - `snow` -> [TrailConditions.snowCount]
/// - `spring` (active / confirmed `seasonal_ok`, not `dry_or_closed`) -> [TrailConditions.waterCount]
TrailConditions summarizeTrailConditions(
  List<TrailReportModel> reports,
  DateTime now,
) {
  final nowUtc = now.toUtc();
  final cutoff = nowUtc.subtract(const Duration(hours: 24));

  var mud = 0;
  var tree = 0;
  var snow = 0;
  var water = 0;
  final contributors = <String>{};

  for (final report in reports) {
    if (!report.isVisibleAt(nowUtc)) continue;
    final anchor = (report.lastConfirmedAt ?? report.createdAt)?.toUtc();
    if (anchor == null || anchor.isBefore(cutoff)) continue;

    switch (report.category) {
      case TrailReportCategory.iceMud:
        mud++;
        contributors.add(report.id.isNotEmpty ? report.id : 'mud:$mud');
      case TrailReportCategory.fallenTreeTerrain:
        tree++;
        contributors.add(report.id.isNotEmpty ? report.id : 'tree:$tree');
      case TrailReportCategory.snow:
        snow++;
        contributors.add(report.id.isNotEmpty ? report.id : 'snow:$snow');
      case TrailReportCategory.spring:
        if (!report.isDryOrClosed) {
          water++;
          contributors.add(report.id.isNotEmpty ? report.id : 'water:$water');
        }
      case TrailReportCategory.bear:
      case TrailReportCategory.deer:
      case TrailReportCategory.shepherdDogs:
      case TrailReportCategory.viewpoint:
      case TrailReportCategory.shelter:
        break;
    }
  }

  return TrailConditions(
    mudCount: mud,
    treeCount: tree,
    snowCount: snow,
    waterCount: water,
    hikerCount: contributors.length,
  );
}
