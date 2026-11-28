enum LeaderboardPeriod { month, all, friends }

class LeaderboardActor {
  final String id;
  final String username;
  final String preferredUsername;
  final String? domain;
  final String? icon;

  const LeaderboardActor({
    required this.id,
    required this.username,
    required this.preferredUsername,
    this.domain,
    this.icon,
  });

  factory LeaderboardActor.fromJson(Map<String, dynamic> j) => LeaderboardActor(
        id: (j['id'] as String?) ?? '',
        username: (j['username'] as String?) ?? '',
        preferredUsername: (j['preferred_username'] as String?) ?? '',
        domain: j['domain'] as String?,
        icon: j['icon'] as String?,
      );
}

class LeaderboardRow {
  final int rank;
  final LeaderboardActor actor;
  final String summitLogId;
  final String date;
  final int ascentSeconds;

  const LeaderboardRow({
    required this.rank,
    required this.actor,
    required this.summitLogId,
    required this.date,
    required this.ascentSeconds,
  });

  factory LeaderboardRow.fromJson(Map<String, dynamic> j) => LeaderboardRow(
        rank: (j['rank'] as num?)?.toInt() ?? 0,
        actor: LeaderboardActor.fromJson(
          (j['actor'] as Map<String, dynamic>?) ?? const {},
        ),
        summitLogId: (j['summit_log'] as String?) ?? '',
        date: (j['date'] as String?) ?? '',
        ascentSeconds: (j['ascent_seconds'] as num?)?.toInt() ?? 0,
      );
}

class LeaderboardMe {
  final int rank;
  final int total;
  final int bestSeconds;
  final int? lastSeconds;
  final int? previousSeconds;

  const LeaderboardMe({
    required this.rank,
    required this.total,
    required this.bestSeconds,
    this.lastSeconds,
    this.previousSeconds,
  });

  factory LeaderboardMe.fromJson(Map<String, dynamic> j) => LeaderboardMe(
        rank: (j['rank'] as num?)?.toInt() ?? 0,
        total: (j['total'] as num?)?.toInt() ?? 0,
        bestSeconds: (j['best_seconds'] as num?)?.toInt() ?? 0,
        lastSeconds: (j['last_seconds'] as num?)?.toInt(),
        previousSeconds: (j['previous_seconds'] as num?)?.toInt(),
      );
}

class LeaderboardSummit {
  final double lat;
  final double lon;
  final double ele;

  const LeaderboardSummit({
    required this.lat,
    required this.lon,
    required this.ele,
  });

  factory LeaderboardSummit.fromJson(Map<String, dynamic> j) =>
      LeaderboardSummit(
        lat: (j['lat'] as num?)?.toDouble() ?? 0,
        lon: (j['lon'] as num?)?.toDouble() ?? 0,
        ele: (j['ele'] as num?)?.toDouble() ?? 0,
      );
}

class TrailLeaderboard {
  final String trailId;
  final LeaderboardPeriod period;
  final int totalAscents;
  final LeaderboardSummit? summit;
  final List<LeaderboardRow> rows;
  final LeaderboardMe? me;

  const TrailLeaderboard({
    required this.trailId,
    required this.period,
    required this.totalAscents,
    this.summit,
    this.rows = const [],
    this.me,
  });

  factory TrailLeaderboard.fromJson(Map<String, dynamic> j) {
    final periodStr = (j['period'] as String?) ?? 'month';
    final period = LeaderboardPeriod.values.firstWhere(
      (p) => p.name == periodStr,
      orElse: () => LeaderboardPeriod.month,
    );
    return TrailLeaderboard(
      trailId: (j['trail'] as String?) ?? '',
      period: period,
      totalAscents: (j['total_ascents'] as num?)?.toInt() ?? 0,
      summit: j['summit'] is Map<String, dynamic>
          ? LeaderboardSummit.fromJson(j['summit'] as Map<String, dynamic>)
          : null,
      rows: (j['rows'] as List? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(LeaderboardRow.fromJson)
          .toList(),
      me: j['me'] is Map<String, dynamic>
          ? LeaderboardMe.fromJson(j['me'] as Map<String, dynamic>)
          : null,
    );
  }
}
