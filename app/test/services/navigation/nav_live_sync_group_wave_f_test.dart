import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

const _code = 'K7P42X9M';
const _selfId = 'a1b2c3d4e5f6';
const _peerId = 'b1b2c3d4e5f6';

DioException _http(int status) {
  final ro = RequestOptions(path: '/live/groups/$_code/ping');
  return DioException(
    requestOptions: ro,
    type: DioExceptionType.badResponse,
    response: Response<Object?>(requestOptions: ro, statusCode: status),
  );
}

class _GroupService extends TrailLiveService {
  _GroupService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://example.test/api/v1')),
        tokenLoader: () async => '0' * 64,
      );

  Object? pingError;
  Object? joinError;
  int joinCalls = 0;
  final List<double> pingedAccuracy = <double>[];
  List<GroupMemberModel> members = const <GroupMemberModel>[];
  Duration? offset;

  @override
  Duration? get serverClockOffset => offset;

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
    pingedAccuracy.add(accuracy);
    final e = pingError;
    if (e != null) throw e;
    return GroupSessionModel(
      code: code,
      selfMemberId: _selfId,
      members: members,
    );
  }

  @override
  Future<GroupSessionModel> joinGroup({
    required String code,
    required String displayName,
  }) async {
    joinCalls++;
    final e = joinError;
    if (e != null) throw e;
    return GroupSessionModel(
      code: code,
      selfMemberId: _selfId,
      expiresAt: DateTime.utc(2026, 11, 22, 0),
      members: members,
    );
  }
}

class _Harness {
  _Harness({
    required this.service,
    required DateTime Function() clock,
    this.bleSupported = false,
    this.expedition = false,
    this.stationarySleep = false,
    DateTime? Function()? fixTime,
    double accuracy = 8.0,
    TrackPositionMatcher? Function()? trackMatcher,
  }) {
    ctrl = NavLiveSyncController(
      trailId: 'trail-1',
      isRecording: false,
      liveService: () => service,
      isActive: () => true,
      isUiVisible: () => false,
      isOnline: () => true,
      isRo: () => true,
      isStationarySleep: () => stationarySleep,
      currentGeoFix: () => const ml.Geographic(lat: 45.4400, lon: 25.5500),
      userAltitudeM: () => 1450.0,
      alongTrackM: () => 1000.0,
      latestAccuracy: () => accuracy,
      latestRawLat: () => 45.4400,
      latestRawLon: () => 25.5500,
      latestHeading: () => null,
      latestSpeed: () => 0.0,
      selfGroupDisplayName: () => 'Grigore',
      isBleSupported: () => bleSupported,
      publishBleGroupPosition: (pkt) async => published.add(pkt),
      trackMatcher: trackMatcher ?? (() => null),
      triggerImmediateBurst:
          ({required reason, bool forceHeartbeat = false}) async {},
      nextSseReconnectDelay: (_) => const Duration(seconds: 3),
      flushSosOutboxAndRelay: () async {},
      onSummarySos: (_, _) {},
      onSosEvent: (_, _) {},
      onSosCommunityFix: (_, _, _) {},
      clock: clock,
      latestFixTime: fixTime,
      isExpeditionMode: () => expedition,
    );
  }

  final _GroupService service;
  final bool bleSupported;
  bool expedition;
  bool stationarySleep;
  final List<BleGroupPosPacket> published = <BleGroupPosPacket>[];
  late final NavLiveSyncController ctrl;

  Future<bool?> burst() => ctrl.executeCoalescedRadioBurst(
    const RadioBurstContext(
      reason: 'test',
      isStationary: false,
      sosActive: false,
      includeHeartbeat: false,
    ),
  );
}

GroupSessionModel _session({List<GroupMemberModel> members = const []}) =>
    GroupSessionModel(code: _code, selfMemberId: _selfId, members: members);

Future<void> _settle() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  final t0 = DateTime.utc(2026, 11, 21, 12, 10);

  group('NavLiveSyncController group 404 (B2)', () {
    test('ping 404 → one rejoin; rejoin 404 → group cleared and reported', () async {
      final service = _GroupService()
        ..pingError = _http(404)
        ..joinError = _http(404);
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();

      expect(service.joinCalls, 1);
      expect(h.ctrl.groupSession.value, isNull);
      expect(h.ctrl.groupExpiredCode.value, _code);
    });

    test('ping 404 then rejoin 200 keeps the group', () async {
      final service = _GroupService()..pingError = _http(404);
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();

      expect(service.joinCalls, 1);
      expect(h.ctrl.groupSession.value?.code, _code);
      expect(h.ctrl.groupSession.value?.expiresAt, DateTime.utc(2026, 11, 22));
      expect(h.ctrl.groupExpiredCode.value, isNull);
    });

    test('ping network error keeps the group and does not rejoin', () async {
      final service = _GroupService()
        ..pingError = DioException(
          requestOptions: RequestOptions(path: '/x'),
          type: DioExceptionType.connectionError,
        );
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();

      expect(service.joinCalls, 0);
      expect(h.ctrl.groupSession.value?.code, _code);
    });
  });

  group('NavLiveSyncController members (B3)', () {
    test('a member the server stopped listing is kept, then dropped after 2 h', () async {
      var now = t0;
      final service = _GroupService()
        ..members = <GroupMemberModel>[
          const GroupMemberModel(
            memberId: _selfId,
            displayName: 'Eu',
            lat: 45.44,
            lon: 25.55,
            isSelf: true,
          ),
        ];
      final h = _Harness(service: service, clock: () => now);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session(
        members: <GroupMemberModel>[
          GroupMemberModel(
            memberId: _peerId,
            displayName: 'Maria',
            lat: 45.4401,
            lon: 25.55,
            updatedAt: t0.subtract(const Duration(minutes: 11)),
          ),
        ],
      );

      await h.burst();
      await _settle();
      expect(
        h.ctrl.groupSession.value!.members.map((m) => m.memberId),
        containsAll(<String>[_selfId, _peerId]),
      );

      now = t0.add(const Duration(hours: 2));
      await h.burst();
      await _settle();
      expect(
        h.ctrl.groupSession.value!.members.map((m) => m.memberId),
        isNot(contains(_peerId)),
      );
    });

    test('server timestamps are moved to the phone clock', () async {
      final service = _GroupService()
        ..offset = const Duration(minutes: 2) // server is 2 min ahead
        ..members = <GroupMemberModel>[
          GroupMemberModel(
            memberId: _peerId,
            displayName: 'Maria',
            lat: 45.4401,
            lon: 25.55,
            updatedAt: t0.add(const Duration(minutes: 2)),
          ),
        ];
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      await h.burst();
      await _settle();
      final peer = h.ctrl.groupSession.value!.members.firstWhere(
        (m) => m.memberId == _peerId,
      );
      expect(peer.updatedAt, t0);
    });

    test('an SSE member without timestamp stays without timestamp', () async {
      final service = _GroupService();
      final h = _Harness(service: service, clock: () => t0);
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();

      h.ctrl.handleLiveSseEvent(
        const TrailLiveSseEvent(
          type: TrailLiveSseEvent.groupMemberUpdate,
          groupCode: _code,
          groupMember: GroupMemberModel(
            memberId: _peerId,
            displayName: 'Maria',
            lat: 45.4401,
            lon: 25.55,
          ),
        ),
      );
      final peer = h.ctrl.groupSession.value!.members.firstWhere(
        (m) => m.memberId == _peerId,
      );
      expect(peer.updatedAt, isNull);
    });
  });

  group('NavLiveSyncController freshness (B4)', () {
    test('a fix older than 60 s is pinged as stale (99 m)', () async {
      final service = _GroupService();
      final h = _Harness(
        service: service,
        clock: () => t0,
        fixTime: () => t0.subtract(const Duration(seconds: 70)),
      );
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();
      await h.burst();
      await _settle();
      expect(service.pingedAccuracy, <double>[99.0]);
    });

    test('a fresh fix is pinged with its own accuracy', () async {
      final service = _GroupService();
      final h = _Harness(
        service: service,
        clock: () => t0,
        fixTime: () => t0.subtract(const Duration(seconds: 3)),
      );
      addTearDown(h.ctrl.dispose);
      h.ctrl.groupSession.value = _session();
      await h.burst();
      await _settle();
      expect(service.pingedAccuracy, <double>[8.0]);
    });

    test('BLE beacon every 5 s while standing still', () {
      fakeAsync((async) {
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0.add(async.elapsed),
          bleSupported: true,
          fixTime: () => t0.add(async.elapsed),
        );
        h.ctrl.groupSession.value = _session();
        async.elapse(const Duration(seconds: 25));
        expect(h.published, hasLength(5));
        final ts = h.published.map((p) => p.timestampSec).toList();
        for (var i = 1; i < ts.length; i++) {
          expect(ts[i], greaterThan(ts[i - 1]));
        }
        h.ctrl.groupSession.value = null;
        async.elapse(const Duration(seconds: 20));
        expect(h.published, hasLength(5), reason: 'timer stops without group');
        h.ctrl.dispose();
      });
    });

    test('expedition + stationary: BLE every 120 s', () {
      fakeAsync((async) {
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0.add(async.elapsed),
          bleSupported: true,
          expedition: true,
          stationarySleep: true,
        );
        h.ctrl.groupSession.value = _session();
        async.elapse(const Duration(seconds: 125));
        expect(h.published, hasLength(2));
        h.ctrl.dispose();
      });
    });

    test('BLE packet carries 99 m once the own fix is older than 60 s', () {
      fakeAsync((async) {
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0.add(async.elapsed),
          bleSupported: true,
          fixTime: () => t0,
        );
        h.ctrl.groupSession.value = _session();
        async.elapse(const Duration(seconds: 5));
        expect(h.published.last.accuracyM, 8);
        async.elapse(const Duration(seconds: 65));
        expect(h.published.last.accuracyM, 99);
        h.ctrl.dispose();
      });
    });
  });

  group('NavLiveSyncController peer BLE projection isolation (H3.3)', () {
    TrackPositionMatcher buildNorthTrack() {
      // ~1 km straight north-south track along lon 25.5500.
      const shape = <ml.Geographic>[
        ml.Geographic(lat: 45.4400, lon: 25.5500),
        ml.Geographic(lat: 45.4450, lon: 25.5500),
        ml.Geographic(lat: 45.4500, lon: 25.5500),
      ];
      final d1 = ml.SphericalGreatCircle(shape[0]).distanceTo(shape[1]);
      final d2 = d1 + ml.SphericalGreatCircle(shape[1]).distanceTo(shape[2]);
      return TrackPositionMatcher(
        shape: shape,
        cumulativeMeters: <double>[0.0, d1, d2],
      );
    }

    TrackPositionMatcher buildOutAndBackTrack() {
      // Overlapping out-and-back: 0 -> ~1113 m north, then ~1113 -> ~2226 m south.
      const shape = <ml.Geographic>[
        ml.Geographic(lat: 45.4400, lon: 25.5500),
        ml.Geographic(lat: 45.4450, lon: 25.5500),
        ml.Geographic(lat: 45.4500, lon: 25.5500),
        ml.Geographic(lat: 45.4450, lon: 25.5500),
        ml.Geographic(lat: 45.4400, lon: 25.5500),
      ];
      final cumulative = <double>[0.0];
      for (var i = 1; i < shape.length; i++) {
        cumulative.add(
          cumulative.last +
              ml.SphericalGreatCircle(shape[i - 1]).distanceTo(shape[i]),
        );
      }
      return TrackPositionMatcher(shape: shape, cumulativeMeters: cumulative);
    }

    test(
      'feeding off-trail and distant peer BLE positions leaves local TrackPositionMatcher along-track and off-trail state unchanged',
      () {
        final localMatcher = buildNorthTrack();
        final controlMatcher = buildNorthTrack();
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0,
          trackMatcher: () => localMatcher,
        );
        addTearDown(h.ctrl.dispose);
        h.ctrl.groupSession.value = _session();

        // Establish my own on-trail position near ~200 m.
        const myFix1 = ml.Geographic(lat: 45.4418, lon: 25.5500);
        final local1 = localMatcher.matchDetailed(myFix1, accuracy: 8.0)!;
        final control1 = controlMatcher.matchDetailed(myFix1, accuracy: 8.0)!;
        expect(local1.isOffTrail, isFalse);
        expect(local1.consecutiveOffTrailFixes, 0);
        expect(local1.alongTrackMeters, closeTo(control1.alongTrackMeters, 1e-9));

        // Peer sends 4 BLE packets 250 m off-trail (east) near ~800 m along-track.
        // Calling matchDetailed on the local matcher would trip its 3-fix off-trail
        // hysteresis and move its corridor / HMM state.
        for (var i = 0; i < 4; i++) {
          h.ctrl.onBleGroupPosReceived(
            BleGroupPosPacket(
              memberIdHex: _peerId,
              lat: 45.4472,
              lon: 25.5532, // ~250 m east of lon 25.5500
              eleM: 1480,
              accuracyM: 8,
              inNavigation: true,
              displayName: 'Maria',
              timestampSec: 1700000000 + i * 5,
            ),
          );
        }

        // Peer still gets a sensible projected along-track distance (~800 m).
        final peer = h.ctrl.groupSession.value!.members.firstWhere(
          (m) => m.memberId == _peerId,
        );
        expect(peer.alongTrackM, isNotNull);
        expect(peer.alongTrackM!, closeTo(800.0, 25.0));

        // My next fix is 28 m east (between rejoin 22 m and entry 35 m):
        // an untouched on-trail matcher stays on-trail (isOffTrail == false),
        // whereas a corrupted off-trail matcher stays stuck off-trail!
        const myFix2 = ml.Geographic(lat: 45.4419, lon: 25.55036);
        final local2 = localMatcher.matchDetailed(myFix2, accuracy: 8.0)!;
        final control2 = controlMatcher.matchDetailed(myFix2, accuracy: 8.0)!;
        expect(local2.isOffTrail, isFalse);
        expect(local2.isOffTrail, control2.isOffTrail);
        expect(
          local2.consecutiveOffTrailFixes,
          control2.consecutiveOffTrailFixes,
        );
        expect(
          local2.alongTrackMeters,
          closeTo(control2.alongTrackMeters, 1e-9),
        );
        expect(local2.segmentIndex, control2.segmentIndex);

        // One off-trail fix from me (60 m east) must count as 1, not 4+.
        const myFix3 = ml.Geographic(lat: 45.4420, lon: 25.55078);
        final local3 = localMatcher.matchDetailed(myFix3, accuracy: 8.0)!;
        final control3 = controlMatcher.matchDetailed(myFix3, accuracy: 8.0)!;
        expect(local3.isOffTrail, control3.isOffTrail);
        expect(local3.consecutiveOffTrailFixes, 1);
        expect(
          local3.consecutiveOffTrailFixes,
          control3.consecutiveOffTrailFixes,
        );
        expect(
          local3.alongTrackMeters,
          closeTo(control3.alongTrackMeters, 1e-9),
        );
      },
    );

    test(
      'peer BLE positions on an out-and-back trail do not perturb local HMM leg tracking',
      () {
        final localMatcher = buildOutAndBackTrack();
        final controlMatcher = buildOutAndBackTrack();
        final h = _Harness(
          service: _GroupService(),
          clock: () => t0,
          trackMatcher: () => localMatcher,
        );
        addTearDown(h.ctrl.dispose);
        h.ctrl.groupSession.value = _session();

        // Walk north on outbound leg (0 -> ~220 m).
        for (final lat in const <double>[45.4405, 45.4410, 45.4415, 45.4420]) {
          final fix = ml.Geographic(lat: lat, lon: 25.5500);
          localMatcher.matchDetailed(fix, heading: 0.0, speed: 1.4, accuracy: 6.0);
          controlMatcher.matchDetailed(
            fix,
            heading: 0.0,
            speed: 1.4,
            accuracy: 6.0,
          );
        }

        // Peer BLE positions arrive far ahead at the turnaround (~1050 m).
        for (var i = 0; i < 4; i++) {
          h.ctrl.onBleGroupPosReceived(
            BleGroupPosPacket(
              memberIdHex: _peerId,
              lat: 45.4495,
              lon: 25.5500,
              eleM: 1550,
              accuracyM: 6,
              inNavigation: true,
              displayName: 'Maria',
              timestampSec: 1700000100 + i * 5,
            ),
          );
        }

        // Next own fix continues north at ~278 m: must match controlMatcher bit-for-bit.
        const myNext = ml.Geographic(lat: 45.4425, lon: 25.5500);
        final localNext = localMatcher.matchDetailed(
          myNext,
          heading: 0.0,
          speed: 1.4,
          accuracy: 6.0,
        )!;
        final controlNext = controlMatcher.matchDetailed(
          myNext,
          heading: 0.0,
          speed: 1.4,
          accuracy: 6.0,
        )!;
        expect(
          localNext.alongTrackMeters,
          closeTo(controlNext.alongTrackMeters, 1e-9),
        );
        expect(localNext.segmentIndex, controlNext.segmentIndex);
        expect(localNext.isOffTrail, controlNext.isOffTrail);

        // Empty/short track returns null safely without throwing.
        final emptyMatcher = TrackPositionMatcher(
          shape: const <ml.Geographic>[],
          cumulativeMeters: const <double>[],
        );
        expect(emptyMatcher.projectAlongTrack(myNext), isNull);
      },
    );
  });
}
