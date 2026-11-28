import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/models/trail_condition.dart';

typedef TrailConditionsTally = ({
  List<(TrailCondition, int)> chips,
  List<TrailReportModel> located,
  int hikers,
});

bool _hasReportLocation(TrailReportModel report) {
  final along = report.alongTrackM;
  if (along != null && along.isFinite && along >= 0) return true;
  return report.lat.isFinite &&
      report.lon.isFinite &&
      (report.lat != 0.0 || report.lon != 0.0);
}

TrailCondition? _fallbackConditionForReport(TrailReportModel report) {
  switch (report.category) {
    case TrailReportCategory.fallenTreeTerrain:
      return TrailCondition.fallenTree;
    case TrailReportCategory.spring:
      return report.isDryOrClosed ? null : TrailCondition.springFlows;
    case TrailReportCategory.snow:
      return TrailCondition.snow;
    case TrailReportCategory.bear:
    case TrailReportCategory.deer:
    case TrailReportCategory.shepherdDogs:
    case TrailReportCategory.iceMud:
    case TrailReportCategory.viewpoint:
    case TrailReportCategory.shelter:
      return null;
  }
}

TrailConditionsTally tallyConditions(
  List<Comment> comments,
  List<TrailReportModel> reports,
  DateTime now, {
  Duration window = const Duration(hours: 72),
}) {
  final nowUtc = now.toUtc();
  final cutoff = nowUtc.subtract(window);

  final counts = <TrailCondition, int>{};
  final contributors = <String>{};

  for (final comment in comments) {
    if (comment.created.toUtc().isBefore(cutoff)) continue;
    final parsed = <TrailCondition>{};
    for (final raw in comment.conditions) {
      final cond = TrailCondition.fromWire(raw);
      if (cond != null) parsed.add(cond);
    }
    if (parsed.isEmpty) continue;

    for (final cond in parsed) {
      counts[cond] = (counts[cond] ?? 0) + 1;
    }
    final key = comment.author.isNotEmpty
        ? 'author:${comment.author}'
        : 'comment:${comment.id}';
    contributors.add(key);
  }

  final located = <TrailReportModel>[];
  for (final report in reports) {
    if (!report.isVisibleAt(nowUtc)) continue;
    final anchor = (report.lastConfirmedAt ?? report.createdAt)?.toUtc();
    if (anchor == null || anchor.isBefore(cutoff)) continue;

    if (_hasReportLocation(report)) {
      located.add(report);
      contributors.add('report:${report.id}');
    } else {
      final mapped = _fallbackConditionForReport(report);
      if (mapped != null) {
        counts[mapped] = (counts[mapped] ?? 0) + 1;
        contributors.add('report:${report.id}');
      }
    }
  }

  final chips = counts.entries
      .map((e) => (e.key, e.value))
      .toList()
    ..sort((a, b) {
      final byCount = b.$2.compareTo(a.$2);
      if (byCount != 0) return byCount;
      return a.$1.index.compareTo(b.$1.index);
    });

  located.sort((a, b) {
    final aTs = (a.lastConfirmedAt ?? a.createdAt)?.toUtc();
    final bTs = (b.lastConfirmedAt ?? b.createdAt)?.toUtc();
    if (aTs != null && bTs != null) {
      final byTime = bTs.compareTo(aTs);
      if (byTime != 0) return byTime;
    }
    return a.id.compareTo(b.id);
  });

  return (chips: chips, located: located, hikers: contributors.length);
}
