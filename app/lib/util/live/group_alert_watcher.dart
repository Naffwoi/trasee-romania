import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';

enum GroupAlertKind { behind, offTrail }

class GroupAlert {
  const GroupAlert({
    required this.kind,
    required this.memberId,
    required this.memberName,
    this.distanceM,
  });

  const GroupAlert.behind({
    required this.memberId,
    required this.memberName,
    required double this.distanceM,
  }) : kind = GroupAlertKind.behind;

  const GroupAlert.offTrail({
    required this.memberId,
    required this.memberName,
  }) : kind = GroupAlertKind.offTrail,
       distanceM = null;

  final GroupAlertKind kind;
  final String memberId;
  final String memberName;
  final double? distanceM;

  @override
  bool operator ==(Object other) =>
      other is GroupAlert &&
      other.kind == kind &&
      other.memberId == memberId &&
      other.memberName == memberName &&
      other.distanceM == distanceM;

  @override
  int get hashCode => Object.hash(kind, memberId, memberName, distanceM);

  @override
  String toString() =>
      'GroupAlert(kind: $kind, memberId: $memberId, memberName: $memberName, distanceM: $distanceM)';
}

/// Pure, clock-injectable watcher that detects group members who stay >= 1 km
/// behind for >= 2 minutes or go off-trail during active navigation, deduped
/// per `(memberId, kind)` for 30 minutes.
class GroupAlertWatcher {
  GroupAlertWatcher({
    DateTime Function()? clock,
    this.behindDwell = const Duration(minutes: 2),
    this.behindDistanceM = 1000.0,
    this.dedupeWindow = const Duration(minutes: 30),
  }) : _clock = clock ?? DateTime.now;

  final DateTime Function() _clock;
  final Duration behindDwell;
  final double behindDistanceM;
  final Duration dedupeWindow;

  final Map<String, DateTime> _behindSince = <String, DateTime>{};
  final Map<(String, GroupAlertKind), DateTime> _lastEmitted =
      <(String, GroupAlertKind), DateTime>{};

  void reset() {
    _behindSince.clear();
    _lastEmitted.clear();
  }

  List<GroupAlert> onSession(
    GroupSessionModel s, {
    double? selfAlongM,
    ml.Geographic? selfPos,
    DateTime? now,
  }) {
    if (!s.hasMembersSnapshot) return const <GroupAlert>[];
    final ts = (now ?? _clock()).toUtc();
    final alerts = <GroupAlert>[];
    final activeIds = <String>{};

    for (final member in s.members) {
      final id = member.memberId;
      if (id.isEmpty) continue;
      if (member.isSelf ||
          (s.selfMemberId.isNotEmpty && id == s.selfMemberId)) {
        continue;
      }
      if (!member.inNavigation) {
        _behindSince.remove(id);
        continue;
      }
      activeIds.add(id);

      if (member.offTrail) {
        if (_canEmit(id, GroupAlertKind.offTrail, ts)) {
          _lastEmitted[(id, GroupAlertKind.offTrail)] = ts;
          alerts.add(
            GroupAlert.offTrail(
              memberId: id,
              memberName: member.displayName,
            ),
          );
        }
      }

      final behindM = _computeBehindMeters(
        member: member,
        selfAlongM: selfAlongM,
        selfPos: selfPos,
      );
      if (behindM != null && behindM >= behindDistanceM) {
        final since = _behindSince.putIfAbsent(id, () => ts);
        if (ts.difference(since) >= behindDwell &&
            _canEmit(id, GroupAlertKind.behind, ts)) {
          _lastEmitted[(id, GroupAlertKind.behind)] = ts;
          alerts.add(
            GroupAlert.behind(
              memberId: id,
              memberName: member.displayName,
              distanceM: behindM,
            ),
          );
        }
      } else {
        _behindSince.remove(id);
      }
    }

    _behindSince.removeWhere((id, _) => !activeIds.contains(id));
    return alerts;
  }

  bool _canEmit(String memberId, GroupAlertKind kind, DateTime now) {
    final prev = _lastEmitted[(memberId, kind)];
    if (prev == null) return true;
    return now.difference(prev) >= dedupeWindow;
  }

  double? _computeBehindMeters({
    required GroupMemberModel member,
    double? selfAlongM,
    ml.Geographic? selfPos,
  }) {
    final memberAlong = member.alongTrackM;
    if (selfAlongM != null &&
        selfAlongM.isFinite &&
        memberAlong != null &&
        memberAlong.isFinite) {
      final diff = selfAlongM - memberAlong;
      return diff > 0.0 ? diff : null;
    }
    return null;
  }
}
