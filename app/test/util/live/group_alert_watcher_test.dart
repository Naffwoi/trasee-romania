import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/util/live/group_alert_watcher.dart';

void main() {
  GroupMemberModel makeMember({
    required String id,
    String name = 'Ana',
    double lat = 45.4000,
    double lon = 25.4600,
    double? alongTrackM,
    bool inNavigation = true,
    bool offTrail = false,
    bool isSelf = false,
  }) {
    return GroupMemberModel(
      memberId: id,
      displayName: name,
      lat: lat,
      lon: lon,
      alongTrackM: alongTrackM,
      inNavigation: inNavigation,
      offTrail: offTrail,
      isSelf: isSelf,
    );
  }

  GroupSessionModel makeSession(
    List<GroupMemberModel> members, {
    String selfMemberId = 'self-1',
    bool hasMembersSnapshot = true,
  }) {
    return GroupSessionModel(
      code: 'K7P42X9M',
      selfMemberId: selfMemberId,
      members: members,
      hasMembersSnapshot: hasMembersSnapshot,
    );
  }

  group('GroupAlertWatcher', () {
    test('emits behind alert only after member stays >= 1 km behind for >= 2 min', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      final session = makeSession([
        makeMember(id: 'self-1', name: 'Eu', alongTrackM: 3000, isSelf: true),
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 1800),
      ]);

      // First sighting at t=0: starts dwell timer, no alert yet.
      expect(watcher.onSession(session, selfAlongM: 3000, now: now), isEmpty);

      // Still < 2 min (1m59s): no alert.
      now = now.add(const Duration(minutes: 1, seconds: 59));
      expect(watcher.onSession(session, selfAlongM: 3000, now: now), isEmpty);

      // Reaches 2m00s: emits behind alert with 1200 m distance.
      now = now.add(const Duration(seconds: 1));
      final alerts = watcher.onSession(session, selfAlongM: 3000, now: now);
      expect(alerts, hasLength(1));
      expect(alerts.first.kind, GroupAlertKind.behind);
      expect(alerts.first.memberId, 'm-1');
      expect(alerts.first.memberName, 'Ana');
      expect(alerts.first.distanceM, closeTo(1200.0, 0.1));
    });

    test('resets 2 min dwell timer if member catches up within 1 km', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      final behindSession = makeSession([
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 1500),
      ]);
      final closeSession = makeSession([
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 2200),
      ]);

      expect(watcher.onSession(behindSession, selfAlongM: 3000, now: now), isEmpty);

      now = now.add(const Duration(minutes: 1, seconds: 30));
      // Catches up to 800 m behind -> dwell resets.
      expect(watcher.onSession(closeSession, selfAlongM: 3000, now: now), isEmpty);

      // Falls behind again at t=2m00s -> timer starts fresh.
      now = now.add(const Duration(seconds: 30));
      expect(watcher.onSession(behindSession, selfAlongM: 3000, now: now), isEmpty);

      // 1m59s later: still no alert.
      now = now.add(const Duration(minutes: 1, seconds: 59));
      expect(watcher.onSession(behindSession, selfAlongM: 3000, now: now), isEmpty);

      // 2m00s later: alert fires.
      now = now.add(const Duration(seconds: 1));
      final alerts = watcher.onSession(behindSession, selfAlongM: 3000, now: now);
      expect(alerts, hasLength(1));
      expect(alerts.first.kind, GroupAlertKind.behind);
    });

    test('does not emit behind alert when member is >= 1 km ahead', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      final aheadSession = makeSession([
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 4500),
      ]);

      expect(watcher.onSession(aheadSession, selfAlongM: 3000, now: now), isEmpty);
      now = now.add(const Duration(minutes: 5));
      expect(watcher.onSession(aheadSession, selfAlongM: 3000, now: now), isEmpty);
    });

    test('never reports behind from straight-line distance alone (teammate may be ahead)', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      const selfPos = ml.Geographic(lat: 45.4000, lon: 25.4600);
      // ~1.11 km north of selfPos (0.01 deg lat ≈ 1111 m).
      final session = makeSession([
        makeMember(id: 'm-2', name: 'Radu', lat: 45.4100, lon: 25.4600),
      ]);

      expect(watcher.onSession(session, selfPos: selfPos, now: now), isEmpty);
      now = now.add(const Duration(minutes: 2));
      final alerts = watcher.onSession(session, selfPos: selfPos, now: now);
      expect(alerts, isEmpty);
    });

    test('dedupes per (memberId, kind) for 30 min and re-emits after 30 min', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      final session = makeSession([
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 1000),
      ]);

      watcher.onSession(session, selfAlongM: 2500, now: now);
      now = now.add(const Duration(minutes: 2));
      expect(
        watcher.onSession(session, selfAlongM: 2500, now: now),
        hasLength(1),
      );

      // 29m59s later -> deduped.
      now = now.add(const Duration(minutes: 29, seconds: 59));
      expect(watcher.onSession(session, selfAlongM: 2500, now: now), isEmpty);

      // 30m00s later -> fires again.
      now = now.add(const Duration(seconds: 1));
      final again = watcher.onSession(session, selfAlongM: 2500, now: now);
      expect(again, hasLength(1));
      expect(again.first.kind, GroupAlertKind.behind);
    });

    test('emits offTrail alert immediately and dedupes independently of behind', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);

      final offTrailSession = makeSession([
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 1000, offTrail: true),
      ]);

      // t=0: offTrail fires immediately, behind starts dwelling.
      final first = watcher.onSession(offTrailSession, selfAlongM: 2500, now: now);
      expect(first, hasLength(1));
      expect(first.first.kind, GroupAlertKind.offTrail);
      expect(first.first.memberName, 'Ana');

      // t=2m: offTrail is deduped, behind fires independently!
      now = now.add(const Duration(minutes: 2));
      final second = watcher.onSession(offTrailSession, selfAlongM: 2500, now: now);
      expect(second, hasLength(1));
      expect(second.first.kind, GroupAlertKind.behind);

      // t=30m from t=0: offTrail can fire again.
      now = DateTime.utc(2026, 11, 20, 10, 30, 0);
      final third = watcher.onSession(offTrailSession, selfAlongM: 2500, now: now);
      expect(third, hasLength(1));
      expect(third.first.kind, GroupAlertKind.offTrail);
    });

    test('ignores self (isSelf or selfMemberId) and members not inNavigation', () {
      var now = DateTime.utc(2026, 11, 20, 10, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      final session = makeSession(
        [
          makeMember(
            id: 'self-flag',
            name: 'SelfFlag',
            alongTrackM: 100,
            isSelf: true,
            offTrail: true,
          ),
          makeMember(
            id: 'self-id',
            name: 'SelfId',
            alongTrackM: 100,
            isSelf: false,
            offTrail: true,
          ),
          makeMember(
            id: 'not-nav',
            name: 'Idle',
            alongTrackM: 100,
            inNavigation: false,
            offTrail: true,
          ),
        ],
        selfMemberId: 'self-id',
      );

      expect(watcher.onSession(session, selfAlongM: 3000, now: now), isEmpty);
      now = now.add(const Duration(minutes: 5));
      expect(watcher.onSession(session, selfAlongM: 3000, now: now), isEmpty);
    });

    test('uses injectable clock when now is omitted and ignores ack-only snapshots', () {
      var now = DateTime.utc(2026, 11, 20, 11, 0, 0);
      final watcher = GroupAlertWatcher(clock: () => now);
      final ackOnly = makeSession(
        [makeMember(id: 'm-1', name: 'Ana', offTrail: true)],
        hasMembersSnapshot: false,
      );
      expect(watcher.onSession(ackOnly), isEmpty);

      final real = makeSession([
        makeMember(id: 'm-1', name: 'Ana', alongTrackM: 500),
      ]);
      expect(watcher.onSession(real, selfAlongM: 2000), isEmpty);
      now = now.add(const Duration(minutes: 2));
      expect(watcher.onSession(real, selfAlongM: 2000), hasLength(1));
    });
  });
}
