import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/live/group_alert_watcher.dart';

class _RecordingGroupLiveService extends TrailLiveService {
  _RecordingGroupLiveService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1')),
        tokenLoader: () async => '0' * 64,
      );

  final List<bool> seenOffTrailFlags = <bool>[];
  List<GroupMemberModel> returnedMembers = const <GroupMemberModel>[];

  @override
  Future<GroupSessionModel> pingGroup({
    required String code,
    required double lat,
    required double lon,
    double? ele,
    required double accuracy,
    double? heading,
    double? speed,
    double? alongTrackM,
    bool inNavigation = true,
    bool stationary = false,
    bool offTrail = false,
    bool ackOnly = false,
  }) async {
    seenOffTrailFlags.add(offTrail);
    return GroupSessionModel(
      code: code,
      selfMemberId: 'self-1',
      members: returnedMembers,
      hasMembersSnapshot: true,
    );
  }
}

class _SpyGroupAlertWatcher extends GroupAlertWatcher {
  final List<GroupSessionModel> observedSessions = <GroupSessionModel>[];

  @override
  List<GroupAlert> onSession(
    GroupSessionModel s, {
    double? selfAlongM,
    ml.Geographic? selfPos,
    DateTime? now,
  }) {
    observedSessions.add(s);
    return super.onSession(
      s,
      selfAlongM: selfAlongM,
      selfPos: selfPos,
      now: now,
    );
  }
}

void main() {
  group('NavLiveSyncController offTrail ping & GroupAlertWatcher', () {
    test(
      'pingGroup receives offTrail: true while alerting and feeds online sessions to GroupAlertWatcher',
      () async {
        final now = DateTime.utc(2026, 11, 20, 10, 0, 0);
        final fakeService = _RecordingGroupLiveService();
        final watcher = _SpyGroupAlertWatcher();
        final surfacedAlerts = <GroupAlert>[];
        var alerting = false;

        final ctrl = NavLiveSyncController(
          trailId: 'trail-1',
          isRecording: false,
          liveService: () => fakeService,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isRo: () => true,
          isStationarySleep: () => false,
          isOffTrailAlerting: () => alerting,
          groupAlertWatcher: watcher,
          onGroupAlert: surfacedAlerts.add,
          currentGeoFix: () => const ml.Geographic(lat: 45.45, lon: 25.46),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 500.0,
          latestAccuracy: () => 6.0,
          latestRawLat: () => 45.45,
          latestRawLon: () => 25.46,
          latestHeading: () => 90.0,
          latestSpeed: () => 1.2,
          selfGroupDisplayName: () => 'Drumeț',
          isBleSupported: () => false,
          publishBleGroupPosition: (_) async {},
          trackMatcher: () => null,
          triggerImmediateBurst:
              ({required reason, bool forceHeartbeat = false}) async {},
          nextSseReconnectDelay: (_) => const Duration(seconds: 3),
          flushSosOutboxAndRelay: () async {},
          onSummarySos: (_, _) {},
          onSosEvent: (_, _) {},
          onSosCommunityFix: (_, _, _) {},
          clock: () => now,
        );
        addTearDown(ctrl.dispose);

        ctrl.groupSession.value = const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'self-1',
          isOfflineBleGroup: false,
          members: <GroupMemberModel>[
            GroupMemberModel(
              memberId: 'self-1',
              displayName: 'Eu',
              colorHex: '#16A34A',
              lat: 45.45,
              lon: 25.46,
              isSelf: true,
            ),
          ],
        );

        fakeService.returnedMembers = const <GroupMemberModel>[
          GroupMemberModel(
            memberId: 'self-1',
            displayName: 'Eu',
            colorHex: '#16A34A',
            lat: 45.45,
            lon: 25.46,
            isSelf: true,
          ),
          GroupMemberModel(
            memberId: 'peer-2',
            displayName: 'Andrei',
            colorHex: '#2563EB',
            lat: 45.44,
            lon: 25.45,
            inNavigation: true,
            offTrail: false,
          ),
        ];

        const burstCtx = RadioBurstContext(
          reason: 'tick',
          includeHeartbeat: false,
          isStationary: false,
          sosActive: false,
        );

        // 1. Not alerting -> offTrail: false.
        await ctrl.executeCoalescedRadioBurst(burstCtx);
        expect(fakeService.seenOffTrailFlags, <bool>[false]);
        expect(watcher.observedSessions, hasLength(1));
        expect(surfacedAlerts, isEmpty);

        // 2. Alerting -> offTrail: true, and peer goes offTrail -> GroupAlert.offTrail emitted!
        alerting = true;
        fakeService.returnedMembers = const <GroupMemberModel>[
          GroupMemberModel(
            memberId: 'self-1',
            displayName: 'Eu',
            colorHex: '#16A34A',
            lat: 45.45,
            lon: 25.46,
            isSelf: true,
          ),
          GroupMemberModel(
            memberId: 'peer-2',
            displayName: 'Andrei',
            colorHex: '#2563EB',
            lat: 45.44,
            lon: 25.45,
            inNavigation: true,
            offTrail: true,
          ),
        ];
        await ctrl.executeCoalescedRadioBurst(burstCtx);

        expect(fakeService.seenOffTrailFlags, <bool>[false, true]);
        expect(watcher.observedSessions, hasLength(2));
        expect(surfacedAlerts, hasLength(1));
        expect(surfacedAlerts.single.kind, GroupAlertKind.offTrail);
        expect(surfacedAlerts.single.memberName, 'Andrei');
      },
    );
  });
}
