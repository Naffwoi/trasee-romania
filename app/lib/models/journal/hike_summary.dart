import 'dart:collection';

/// Origin of a hike included in the Eu / Jurnal stats.
enum HikeSource { device, trail, summitLog }

/// A hike or recorded summit log summarized for local stats, peaks, and massifs.
class HikeSummary {
  const HikeSummary({
    required this.key,
    this.trailId,
    required this.name,
    required this.date,
    required this.distanceM,
    required this.elevationGainM,
    this.durationS,
    required this.track,
    required this.source,
    required this.updated,
  });

  final String key;
  final String? trailId;
  final String name;
  final DateTime date;
  final double distanceM;
  final double elevationGainM;
  final double? durationS;
  final List<(double lat, double lon, double? ele)> track;
  final HikeSource source;
  final DateTime updated;
}

/// A peak detected along a recorded track or trail polyline.
class ClimbedPeak {
  const ClimbedPeak({
    required this.name,
    required this.lat,
    required this.lon,
    required this.ele,
    required this.firstDate,
  });

  final String name;
  final double lat;
  final double lon;
  final int ele;
  final DateTime firstDate;
}

/// Anchor peak within a Romanian mountain massif.
class MassifAnchor {
  const MassifAnchor({
    required this.peak,
    required this.lat,
    required this.lon,
    this.ele,
  });

  final String peak;
  final double lat;
  final double lon;
  final int? ele;

  factory MassifAnchor.fromJson(Map<String, dynamic> json) => MassifAnchor(
    peak: json['peak'] as String,
    lat: (json['lat'] as num).toDouble(),
    lon: (json['lon'] as num).toDouble(),
    ele: (json['ele'] as num?)?.toInt(),
  );
}

/// A Romanian mountain massif from `ro_massifs_v1.json`.
class Massif {
  const Massif({required this.id, required this.name, required this.anchors});

  final String id;
  final String name;
  final List<MassifAnchor> anchors;

  factory Massif.fromJson(Map<String, dynamic> json) => Massif(
    id: json['id'] as String,
    name: json['name'] as String,
    anchors: (json['anchors'] as List<dynamic>)
        .map((e) => MassifAnchor.fromJson(e as Map<String, dynamic>))
        .toList(growable: false),
  );
}

/// One cell in the 7-month strip centered on the current month.
class MonthCell {
  const MonthCell({
    required this.month,
    required this.hasHike,
    required this.isFuture,
  });

  final DateTime month;
  final bool hasHike;
  final bool isFuture;
}

/// Aggregated statistics displayed on the Eu tab and Jurnalul meu screen.
class JournalStats {
  const JournalStats({
    required this.year,
    required this.hikesThisYear,
    required this.kmThisYear,
    required this.gainThisYear,
    required this.kmByYear,
    required this.months,
    required this.monthStreak,
    required this.peaks,
    required this.massifIdsDone,
    required this.totalMassifs,
    required this.partial,
  });

  final int year;
  final int hikesThisYear;
  final double kmThisYear;
  final double gainThisYear;
  final SplayTreeMap<int, double> kmByYear;
  final List<MonthCell> months;
  final int monthStreak;
  final List<ClimbedPeak> peaks;
  final Set<String> massifIdsDone;
  final int totalMassifs;
  final bool partial;
}
