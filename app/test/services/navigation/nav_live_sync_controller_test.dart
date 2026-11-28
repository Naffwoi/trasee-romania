import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/waze_report_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_de.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

class _FakeTrailLiveService extends TrailLiveService {
  _FakeTrailLiveService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1')),
        tokenLoader: () async => '0' * 64,
      );

  final List<StreamController<TrailLiveSseEvent>> streamControllers =
      <StreamController<TrailLiveSseEvent>>[];
  final List<String?> seenLastEventIds = <String?>[];
  final List<bool> seenPingAckOnly = <bool>[];
  final List<bool?> seenHeartbeatIsRo = <bool?>[];
  final List<Locale?> seenHeartbeatChosenLocale = <Locale?>[];
  final List<bool?> seenStreamIsRo = <bool?>[];
  final List<Locale?> seenStreamChosenLocale = <Locale?>[];
  bool throwOnReport = false;
  bool throwOnVote = false;
  bool throwOnHeartbeat = false;
  bool throwOnPingGroup = false;
  int heartbeatCalls = 0;
  int pingGroupCalls = 0;

  @override
  Future<TrailLiveSummary?> sendHeartbeat({
    String? trailId,
    required double lat,
    required double lon,
    double? ele,
    bool inNavigation = false,
    bool stationary = false,
    bool presence = true,
    String? stateHash,
    bool? isRo,
    Locale? chosenLocale,
  }) async {
    heartbeatCalls++;
    seenHeartbeatIsRo.add(isRo);
    seenHeartbeatChosenLocale.add(chosenLocale);
    if (throwOnHeartbeat) throw StateError('heartbeat network down');
    return TrailLiveSummary(
      trailId: trailId,
      activeHikers30m: 3,
      stateHash: 'hash-1',
    );
  }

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
    pingGroupCalls++;
    seenPingAckOnly.add(ackOnly);
    if (throwOnPingGroup) throw StateError('ping network down');
    return GroupSessionModel(
      code: code,
      selfMemberId: 'self-1',
      hasMembersSnapshot: !ackOnly,
    );
  }

  @override
  Stream<TrailLiveSseEvent> connectStream({
    required double lat,
    required double lon,
    String? trailId,
    String? groupCode,
    String? lastEventId,
    CancelToken? cancelToken,
    bool? isRo,
    Locale? chosenLocale,
  }) {
    seenLastEventIds.add(lastEventId);
    seenStreamIsRo.add(isRo);
    seenStreamChosenLocale.add(chosenLocale);
    final controller = StreamController<TrailLiveSseEvent>();
    streamControllers.add(controller);
    cancelToken?.whenCancel.then((_) {
      if (!controller.isClosed) {
        unawaited(controller.close());
      }
    });
    return controller.stream;
  }

  @override
  Future<TrailReportModel> createReport({
    String? trailId,
    required TrailReportCategory category,
    String? note,
    required double lat,
    required double lon,
    double? ele,
    double? alongTrackM,
    Uint8List? photoJpegBytes,
    bool photoVerified = false,
  }) async {
    if (throwOnReport) throw StateError('network down');
    return TrailReportModel(
      id: 'srv-report-1',
      trailId: trailId,
      category: category,
      kind: category.defaultKind,
      isPermanent: category.isPermanent,
      note: note ?? '',
      lat: lat,
      lon: lon,
      createdAt: DateTime.utc(2026, 11, 19, 12, 0),
      expiresAt: DateTime.utc(2026, 11, 19, 15, 0),
    );
  }

  @override
  Future<TrailReportModel> voteReport({
    required String reportId,
    required TrailReportVoteType vote,
  }) async {
    if (throwOnVote) throw StateError('network down');
    return TrailReportModel(
      id: reportId,
      category: TrailReportCategory.bear,
      kind: 'hazard',
      isPermanent: false,
      lat: 45.45,
      lon: 25.46,
      confirmCount: 2,
      createdAt: DateTime.utc(2026, 11, 19, 12, 0),
      expiresAt: DateTime.utc(2026, 11, 19, 15, 0),
    );
  }
}

void main() {
  group('NavLiveSyncController', () {
    test(
      'SSE report events update liveReports and forward SOS events via onSosEvent callback',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 19, 12, 0, 0);
          final fakeService = _FakeTrailLiveService();
          final forwardedSos = <SosAlertModel>[];
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (_) async => true,
            jitterFactor: 0.0,
          );

          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst:
                ({required reason, bool forceHeartbeat = false}) async {},
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {},
            onSummarySos: (_, _) {},
            onSosEvent: (sos, _) {
              forwardedSos.add(sos);
            },
            onSosCommunityFix: (_, _, _) {},
            clock: () => now,
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          ctrl.connectLiveSse(const ml.Geographic(lat: 45.4500, lon: 25.4600));
          expect(fakeService.streamControllers, hasLength(1));

          final report1 = TrailReportModel(
            id: 'rep-1',
            trailId: 'trail-live-1',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            note: 'Urs pe potecă',
            lat: 45.4502,
            lon: 25.4602,
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 3)),
          );
          fakeService.streamControllers.first.add(
            TrailLiveSseEvent(
              type: 'report_created',
              eventId: 'evt-10',
              report: report1,
            ),
          );
          async.flushMicrotasks();

          expect(ctrl.liveReports.value, hasLength(1));
          expect(ctrl.liveReports.value.single.id, 'rep-1');
          expect(ctrl.liveReports.value.single.note, 'Urs pe potecă');
          expect(ctrl.nearbyPromptReport.value?.report.id, 'rep-1');

          // SOS SSE event is delegated untouched to onSosEvent.
          const sosAlert = SosAlertModel(
            id: 'sos-99',
            clientSosId: 'abcdef0123456789',
            lat: 45.46,
            lon: 25.47,
          );
          fakeService.streamControllers.first.add(
            const TrailLiveSseEvent(
              type: 'sos_created',
              eventId: 'evt-11',
              sos: sosAlert,
            ),
          );
          async.flushMicrotasks();

          expect(forwardedSos, hasLength(1));
          expect(forwardedSos.single.id, 'sos-99');
          expect(ctrl.liveReports.value, hasLength(1));
        });
      },
    );

    test(
      'SSE error/disconnect increases reconnect backoff (3s -> 8s -> 20s) and resets after healthy eventId',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 19, 12, 0, 0);
          final fakeService = _FakeTrailLiveService();
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (_) async => true,
            jitterFactor: 0.0,
          );

          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst:
                ({required reason, bool forceHeartbeat = false}) async {},
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {},
            onSummarySos: (_, _) {},
            onSosEvent: (_, _) {},
            onSosCommunityFix: (_, _, _) {},
            clock: () => now,
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          // Initial connect (#1)
          ctrl.connectLiveSse(const ml.Geographic(lat: 45.4500, lon: 25.4600));
          expect(fakeService.streamControllers, hasLength(1));

          // Failure 1 -> backoff is 3s.
          fakeService.streamControllers[0].addError(StateError('drop 1'));
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 1);
          async.elapse(const Duration(milliseconds: 2900));
          expect(fakeService.streamControllers, hasLength(1));
          async.elapse(const Duration(milliseconds: 200));
          expect(fakeService.streamControllers, hasLength(2));

          // Failure 2 (disconnect/done) -> backoff increases to 8s.
          unawaited(fakeService.streamControllers[1].close());
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 2);
          async.elapse(const Duration(milliseconds: 7900));
          expect(fakeService.streamControllers, hasLength(2));
          async.elapse(const Duration(milliseconds: 200));
          expect(fakeService.streamControllers, hasLength(3));

          // Failure 3 -> backoff increases to 20s.
          fakeService.streamControllers[2].addError(StateError('drop 3'));
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 3);
          async.elapse(const Duration(milliseconds: 19900));
          expect(fakeService.streamControllers, hasLength(3));
          async.elapse(const Duration(milliseconds: 200));
          expect(fakeService.streamControllers, hasLength(4));

          // Healthy event with eventId resets failure count and passes Last-Event-ID on next connect.
          fakeService.streamControllers[3].add(
            const TrailLiveSseEvent(type: 'keepalive', eventId: 'evt-42'),
          );
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 0);

          unawaited(fakeService.streamControllers[3].close());
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 1);
          async.elapse(const Duration(seconds: 3));
          expect(fakeService.streamControllers, hasLength(5));
          expect(fakeService.seenLastEventIds.last, 'evt-42');
        });
      },
    );

    test(
      'submitWazeReport and submitReportVote queue in outbox and keep optimistic state on network failure',
      () async {
        final now = DateTime.utc(2026, 11, 19, 12, 0, 0);
        final fakeService = _FakeTrailLiveService()
          ..throwOnReport = true
          ..throwOnVote = true;
        var queuedReports = 0;
        var queuedVotes = 0;
        var toastCount = 0;

        final ctrl = NavLiveSyncController(
          trailId: 'trail-live-1',
          isRecording: false,
          liveService: () => fakeService,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isRo: () => true,
          isStationarySleep: () => false,
          currentGeoFix: () => const ml.Geographic(lat: 45.4500, lon: 25.4600),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 250.0,
          latestAccuracy: () => 8.0,
          latestRawLat: () => 45.4500,
          latestRawLon: () => 25.4600,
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

        await ctrl.submitWazeReport(
          submission: const WazeReportSubmission(
            category: TrailReportCategory.spring,
            note: 'Izvor rece',
          ),
          pos: const ml.Geographic(lat: 45.45, lon: 25.46),
          ele: 1400.0,
          alongTrackM: 250.0,
          enqueueInOutbox: () async {
            queuedReports++;
            return 'outbox-1';
          },
          onQueued: () => toastCount++,
        );

        expect(queuedReports, 1);
        expect(toastCount, 1);
        expect(ctrl.liveReports.value.single.id, 'queued-outbox-1');

        await ctrl.submitReportVote(
          report: ctrl.liveReports.value.single,
          vote: TrailReportVoteType.confirm,
          enqueueInOutbox: () async {
            queuedVotes++;
          },
          onQueued: () => toastCount++,
        );

        expect(queuedVotes, 1);
        expect(toastCount, 2);
        expect(ctrl.liveReports.value.single.confirmCount, 2);
      },
    );

    test(
      'Wave F D1: keepSseInBackground lets SSE connect and reconnect while the UI is hidden',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 19, 12, 0, 0);
          NavLiveSyncController build(
            _FakeTrailLiveService service, {
            bool Function()? keep,
          }) => NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => service,
            isActive: () => true,
            isUiVisible: () => false,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () => const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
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
            keepSseInBackground: keep,
            clock: () => now,
          );

          const pos = ml.Geographic(lat: 45.4500, lon: 25.4600);

          // Default: hidden UI refuses the stream, as before.
          final hiddenService = _FakeTrailLiveService();
          final hidden = build(hiddenService);
          hidden.connectLiveSse(pos);
          expect(hiddenService.streamControllers, isEmpty);
          hidden.dispose();

          // Navigation keeps the stream alive in background.
          final bgService = _FakeTrailLiveService();
          final bg = build(bgService, keep: () => true);
          bg.connectLiveSse(pos);
          expect(bgService.streamControllers, hasLength(1));
          bgService.streamControllers[0].addError(StateError('drop'));
          async.flushMicrotasks();
          async.elapse(const Duration(seconds: 3));
          expect(bgService.streamControllers, hasLength(2));
          bg.dispose();
        });
      },
    );

    test(
      'H3.5: failed heartbeat and group ping return false even when outbox flush succeeds, triggering RadioSyncScheduler backoff',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 10, 0, 0);
          final fakeService = _FakeTrailLiveService()
            ..throwOnHeartbeat = true
            ..throwOnPingGroup = true;
          var outboxFlushCalls = 0;

          late final NavLiveSyncController ctrl;
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (ctx) => ctrl.executeCoalescedRadioBurst(ctx),
            clock: () => now.add(async.elapsed),
            jitterFactor: 0.0,
          );
          ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst: scheduler.triggerImmediateBurst,
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {
              outboxFlushCalls++;
            },
            onSummarySos: (_, _) {},
            onSosEvent: (_, _) {},
            onSosCommunityFix: (_, _, _) {},
            clock: () => now.add(async.elapsed),
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          ctrl.groupSession.value = const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'self-1',
            isOfflineBleGroup: false,
          );

          bool? burstResult;
          unawaited(
            ctrl
                .executeCoalescedRadioBurst(
                  const RadioBurstContext(
                    reason: 'test',
                    isStationary: false,
                    sosActive: false,
                    includeHeartbeat: true,
                  ),
                )
                .then((ok) => burstResult = ok),
          );
          async.flushMicrotasks();

          expect(outboxFlushCalls, 1);
          expect(fakeService.heartbeatCalls, 1);
          expect(fakeService.pingGroupCalls, 1);
          expect(
            burstResult,
            isFalse,
            reason:
                'Noop/successful outbox flush must not mask failed network calls',
          );

          // Verify RadioSyncScheduler actually backs off: 15s -> 30s -> 60s.
          scheduler.updateState(
            isOnline: true,
            uiForeground: true,
            hasActiveGroup: true,
          );
          scheduler.start();
          // Initial tick at 15s (base interval with active group in foreground) -> failure #1 -> next in 15s.
          async.elapse(const Duration(seconds: 15));
          expect(fakeService.pingGroupCalls, 2);
          // Failure #2 at +15s -> backoff increases to 30s.
          async.elapse(const Duration(seconds: 15));
          expect(fakeService.pingGroupCalls, 3);
          // At +29s, must NOT have fired yet (proving backoff moved past 15s base interval).
          async.elapse(const Duration(seconds: 29));
          expect(fakeService.pingGroupCalls, 3);
          async.elapse(const Duration(seconds: 1));
          expect(fakeService.pingGroupCalls, 4);
        });
      },
    );

    test(
      'H3.5 / H.1-9c: burst returns true when either heartbeat or group ping succeeds, null when neither runs',
      () async {
        final now = DateTime.utc(2026, 11, 23, 10, 0, 0);
        final fakeService = _FakeTrailLiveService();
        final ctrl = NavLiveSyncController(
          trailId: 'trail-live-1',
          isRecording: false,
          liveService: () => fakeService,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isRo: () => true,
          isStationarySleep: () => false,
          currentGeoFix: () => const ml.Geographic(lat: 45.4500, lon: 25.4600),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 250.0,
          latestAccuracy: () => 8.0,
          latestRawLat: () => 45.4500,
          latestRawLon: () => 25.4600,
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

        // No group session and includeHeartbeat: false -> nothing attempted -> neutral null.
        expect(
          await ctrl.executeCoalescedRadioBurst(
            const RadioBurstContext(
              reason: 'noop',
              isStationary: false,
              sosActive: false,
              includeHeartbeat: false,
            ),
          ),
          isNull,
        );

        ctrl.groupSession.value = const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'self-1',
          isOfflineBleGroup: false,
        );

        // Heartbeat fails, group ping succeeds -> true.
        fakeService
          ..throwOnHeartbeat = true
          ..throwOnPingGroup = false;
        expect(
          await ctrl.executeCoalescedRadioBurst(
            const RadioBurstContext(
              reason: 'ping-ok',
              isStationary: false,
              sosActive: false,
              includeHeartbeat: true,
            ),
          ),
          isTrue,
        );

        // Heartbeat succeeds, group ping fails -> true.
        fakeService
          ..throwOnHeartbeat = false
          ..throwOnPingGroup = true;
        expect(
          await ctrl.executeCoalescedRadioBurst(
            const RadioBurstContext(
              reason: 'hb-ok',
              isStationary: false,
              sosActive: false,
              includeHeartbeat: true,
            ),
          ),
          isTrue,
        );
      },
    );

    test(
      'H3.4: TrailLiveSseEvent.keepalive resets the 90s silence watchdog and keeps SSE alive past 90s',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 10, 0, 0);
          final fakeService = _FakeTrailLiveService();
          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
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
            clock: () => now.add(async.elapsed),
          );
          addTearDown(ctrl.dispose);

          ctrl.groupSession.value = const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'self-1',
            isOfflineBleGroup: false,
          );

          ctrl.connectLiveSse(const ml.Geographic(lat: 45.4500, lon: 25.4600));
          expect(fakeService.streamControllers, hasLength(1));
          var cancelled = false;
          fakeService.streamControllers.first.onCancel = () {
            cancelled = true;
          };

          // Keepalives every 60s keep the stream alive well past the 90s timeout.
          async.elapse(const Duration(seconds: 60));
          fakeService.streamControllers.first.add(
            TrailLiveSseEvent.keepaliveEvent,
          );
          async.flushMicrotasks();

          async.elapse(const Duration(seconds: 60));
          fakeService.streamControllers.first.add(
            TrailLiveSseEvent.keepaliveEvent,
          );
          async.flushMicrotasks();

          async.elapse(const Duration(seconds: 60));
          expect(cancelled, isFalse);
          expect(fakeService.streamControllers, hasLength(1));
          expect(ctrl.sseFailureCount, 0);

          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'ping',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(fakeService.seenPingAckOnly, <bool>[true]);
        });
      },
    );

    test(
      'H3.4: 90s of silence cancels half-open SSE, requests full group snapshots (ackOnly: false), and reconnects',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 10, 0, 0);
          final fakeService = _FakeTrailLiveService();
          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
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
            clock: () => now.add(async.elapsed),
          );
          addTearDown(ctrl.dispose);

          ctrl.groupSession.value = const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'self-1',
            isOfflineBleGroup: false,
          );

          ctrl.connectLiveSse(const ml.Geographic(lat: 45.4500, lon: 25.4600));
          expect(fakeService.streamControllers, hasLength(1));
          var firstSubCancelled = false;
          fakeService.streamControllers[0].onCancel = () {
            firstSubCancelled = true;
          };

          // Before 90s: SSE is live -> ackOnly: true.
          async.elapse(const Duration(seconds: 10));
          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'before-timeout',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(fakeService.seenPingAckOnly.last, isTrue);

          // At 89s: still alive.
          async.elapse(const Duration(seconds: 79));
          expect(firstSubCancelled, isFalse);
          expect(fakeService.streamControllers, hasLength(1));

          // At 90s: silence watchdog cancels sub, nulls it, schedules reconnect.
          async.elapse(const Duration(seconds: 1));
          expect(
            firstSubCancelled,
            isTrue,
            reason: '90s silence watchdog must cancel the half-open stream',
          );
          expect(ctrl.sseFailureCount, 1);

          // While SSE is dead (during 3s reconnect backoff), group pings ask for full snapshots.
          async.elapse(const Duration(seconds: 1));
          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'while-dead',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(
            fakeService.seenPingAckOnly.last,
            isFalse,
            reason: 'Dead SSE must request full member snapshots (ackOnly: false)',
          );

          // After 3s reconnect delay (at t = 93s), a new stream is opened.
          async.elapse(const Duration(seconds: 2));
          expect(fakeService.streamControllers, hasLength(2));

          // Until the reconnected stream actually proves alive (keepalive/event),
          // group pings still request full snapshots.
          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'reconnected-unconfirmed',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(fakeService.seenPingAckOnly.last, isFalse);

          // Receiving keepalive confirms the new stream and restores ackOnly: true.
          fakeService.streamControllers[1].add(
            TrailLiveSseEvent.keepaliveEvent,
          );
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 0);
          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'reconnected-confirmed',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(fakeService.seenPingAckOnly.last, isTrue);
        });
      },
    );

    test(
      'H3.4: onError and onDone null _liveSseSub so pings send ackOnly: false during reconnect backoff',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 10, 0, 0);
          final fakeService = _FakeTrailLiveService();
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (_) async => true,
            jitterFactor: 0.0,
          );
          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst:
                ({required reason, bool forceHeartbeat = false}) async {},
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {},
            onSummarySos: (_, _) {},
            onSosEvent: (_, _) {},
            onSosCommunityFix: (_, _, _) {},
            clock: () => now.add(async.elapsed),
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          ctrl.groupSession.value = const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'self-1',
            isOfflineBleGroup: false,
          );

          ctrl.connectLiveSse(const ml.Geographic(lat: 45.4500, lon: 25.4600));
          expect(fakeService.streamControllers, hasLength(1));

          // Trigger onError -> _liveSseSub must be nulled -> ackOnly: false during 3s backoff.
          fakeService.streamControllers[0].addError(StateError('tcp reset'));
          async.flushMicrotasks();

          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'after-error',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(
            fakeService.seenPingAckOnly.last,
            isFalse,
            reason: 'onError must null _liveSseSub so pings request full snapshots',
          );

          // Reconnect after 3s -> back to ackOnly: true.
          async.elapse(const Duration(seconds: 3));
          expect(fakeService.streamControllers, hasLength(2));
          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'after-reconnect',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(fakeService.seenPingAckOnly.last, isTrue);

          // Trigger onDone -> _liveSseSub must be nulled -> ackOnly: false during 8s backoff.
          unawaited(fakeService.streamControllers[1].close());
          async.flushMicrotasks();
          unawaited(
            ctrl.executeCoalescedRadioBurst(
              const RadioBurstContext(
                reason: 'after-done',
                isStationary: false,
                sosActive: false,
                includeHeartbeat: false,
              ),
            ),
          );
          async.flushMicrotasks();
          expect(
            fakeService.seenPingAckOnly.last,
            isFalse,
            reason: 'onDone must null _liveSseSub so pings request full snapshots',
          );
          expect(ctrl.isLiveSseConnected, isFalse);
        });
      },
    );

    test(
      'H3.4: custom injectable sseSilenceTimeout overrides the default 90s watchdog',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 10, 0, 0);
          final fakeService = _FakeTrailLiveService();
          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () =>
                const ml.Geographic(lat: 45.4500, lon: 25.4600),
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => 45.4500,
            latestRawLon: () => 25.4600,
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
            sseSilenceTimeout: const Duration(seconds: 15),
            clock: () => now.add(async.elapsed),
          );
          addTearDown(ctrl.dispose);

          ctrl.connectLiveSse(const ml.Geographic(lat: 45.4500, lon: 25.4600));
          expect(ctrl.isLiveSseConnected, isTrue);

          // A real event at 10s resets the 15s watchdog.
          async.elapse(const Duration(seconds: 10));
          fakeService.streamControllers[0].add(
            const TrailLiveSseEvent(type: 'report_created', eventId: 'evt-1'),
          );
          async.flushMicrotasks();

          // Still alive 14s after that event (total 24s).
          async.elapse(const Duration(seconds: 14));
          expect(ctrl.isLiveSseConnected, isTrue);
          expect(fakeService.streamControllers, hasLength(1));

          // 15s after the event -> times out, marks disconnected, reconnects 3s later.
          async.elapse(const Duration(seconds: 1));
          expect(ctrl.isLiveSseConnected, isFalse);
          async.elapse(const Duration(seconds: 3));
          expect(fakeService.streamControllers, hasLength(2));
        });
      },
    );

    test(
      'H.1-9c: executeCoalescedRadioBurst returns null with no GPS fix (nothing sent) and false when an attempted call fails',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 12, 0, 0);
          final fakeService = _FakeTrailLiveService();
          ml.Geographic? currentFix;
          var outboxFlushCalls = 0;

          late final NavLiveSyncController ctrl;
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (ctx) => ctrl.executeCoalescedRadioBurst(ctx),
            clock: () => now.add(async.elapsed),
            jitterFactor: 0.0,
          );
          ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () => currentFix,
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => currentFix?.lat,
            latestRawLon: () => currentFix?.lon,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst: scheduler.triggerImmediateBurst,
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {
              outboxFlushCalls++;
            },
            onSummarySos: (_, _) {},
            onSosEvent: (_, _) {},
            onSosCommunityFix: (_, _, _) {},
            clock: () => now.add(async.elapsed),
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          ctrl.groupSession.value = const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'self-1',
            isOfflineBleGroup: false,
          );

          // 1. No GPS fix: nothing sent -> returns null (NOT false).
          Object? noFixResult = const Object();
          unawaited(
            ctrl
                .executeCoalescedRadioBurst(
                  const RadioBurstContext(
                    reason: 'no-fix',
                    isStationary: false,
                    sosActive: false,
                    includeHeartbeat: true,
                  ),
                )
                .then((res) => noFixResult = res),
          );
          async.flushMicrotasks();
          expect(outboxFlushCalls, 1);
          expect(fakeService.heartbeatCalls, 0);
          expect(fakeService.pingGroupCalls, 0);
          expect(
            noFixResult,
            isNull,
            reason: 'Empty burst with no GPS fix must return neutral null',
          );

          // 2. Repeated scheduler ticks with no GPS fix must NOT trigger backoff
          //    and must keep includeHeartbeat ready for when the fix arrives.
          scheduler.updateState(
            isOnline: true,
            uiForeground: true,
            hasActiveGroup: true,
          );
          scheduler.start();
          async.elapse(const Duration(seconds: 15));
          async.elapse(const Duration(seconds: 15));
          async.elapse(const Duration(seconds: 15));
          expect(fakeService.heartbeatCalls, 0);
          expect(fakeService.pingGroupCalls, 0);

          // Fix arrives -> next burst still fires at 15s (not backed off to 60s)
          // and sends both ping + heartbeat.
          currentFix = const ml.Geographic(lat: 45.4500, lon: 25.4600);
          async.elapse(const Duration(seconds: 15));
          expect(fakeService.pingGroupCalls, 1);
          expect(fakeService.heartbeatCalls, 1);

          // 3. When a network call IS attempted and fails -> returns false.
          fakeService
            ..throwOnHeartbeat = true
            ..throwOnPingGroup = true;
          Object? failedResult = const Object();
          unawaited(
            ctrl
                .executeCoalescedRadioBurst(
                  const RadioBurstContext(
                    reason: 'network-fail',
                    isStationary: false,
                    sosActive: false,
                    includeHeartbeat: true,
                  ),
                )
                .then((res) => failedResult = res),
          );
          async.flushMicrotasks();
          expect(failedResult, isFalse);
        });
      },
    );

    test(
      'H.1-9d: SSE reconnect reschedules when currentGeoFix is null and connects once a fix arrives',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 12, 30, 0);
          final fakeService = _FakeTrailLiveService();
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (_) async => true,
            jitterFactor: 0.0,
          );
          ml.Geographic? currentFix = const ml.Geographic(
            lat: 45.4500,
            lon: 25.4600,
          );

          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => true,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () => currentFix,
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => currentFix?.lat,
            latestRawLon: () => currentFix?.lon,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst:
                ({required reason, bool forceHeartbeat = false}) async {},
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {},
            onSummarySos: (_, _) {},
            onSosEvent: (_, _) {},
            onSosCommunityFix: (_, _, _) {},
            clock: () => now.add(async.elapsed),
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          // Initial SSE connection succeeds.
          ctrl.connectLiveSse(currentFix);
          expect(fakeService.streamControllers, hasLength(1));

          // Drop SSE and lose GPS fix before the 3s reconnect fires.
          currentFix = null;
          fakeService.streamControllers[0].addError(StateError('drop'));
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 1);

          // At t+3s: reconnect fires with no GPS fix -> must NOT connect,
          // MUST reschedule another reconnect (failure #2 -> 8s delay).
          async.elapse(const Duration(seconds: 3));
          expect(fakeService.streamControllers, hasLength(1));
          expect(ctrl.isLiveSseConnected, isFalse);
          expect(
            ctrl.sseFailureCount,
            2,
            reason:
                'Reconnect timer with null GPS fix must reschedule instead of dying',
          );

          // Still no fix at t+3s+8s -> reschedules again (failure #3 -> 20s).
          async.elapse(const Duration(seconds: 8));
          expect(fakeService.streamControllers, hasLength(1));
          expect(ctrl.sseFailureCount, 3);

          // Fix arrives before the next tick -> connects at +20s!
          currentFix = const ml.Geographic(lat: 45.4510, lon: 25.4610);
          async.elapse(const Duration(seconds: 19));
          expect(fakeService.streamControllers, hasLength(1));
          async.elapse(const Duration(seconds: 1));
          expect(
            fakeService.streamControllers,
            hasLength(2),
            reason: 'SSE must connect on the rescheduled tick once fix arrives',
          );
          expect(ctrl.isLiveSseConnected, isTrue);
        });
      },
    );

    test(
      'H.1-9d: SSE reconnect with null GPS fix does NOT reschedule when inactive or SSE disallowed',
      () {
        fakeAsync((async) {
          final now = DateTime.utc(2026, 11, 23, 12, 30, 0);
          final fakeService = _FakeTrailLiveService();
          final scheduler = RadioSyncScheduler(
            onCoalescedBurst: (_) async => true,
            jitterFactor: 0.0,
          );
          var active = true;
          ml.Geographic? currentFix = const ml.Geographic(
            lat: 45.4500,
            lon: 25.4600,
          );

          final ctrl = NavLiveSyncController(
            trailId: 'trail-live-1',
            isRecording: false,
            liveService: () => fakeService,
            isActive: () => active,
            isUiVisible: () => true,
            isOnline: () => true,
            isRo: () => true,
            isStationarySleep: () => false,
            currentGeoFix: () => currentFix,
            userAltitudeM: () => 1400.0,
            alongTrackM: () => 250.0,
            latestAccuracy: () => 8.0,
            latestRawLat: () => currentFix?.lat,
            latestRawLon: () => currentFix?.lon,
            latestHeading: () => 90.0,
            latestSpeed: () => 1.2,
            selfGroupDisplayName: () => 'Drumeț',
            isBleSupported: () => false,
            publishBleGroupPosition: (_) async {},
            trackMatcher: () => null,
            triggerImmediateBurst:
                ({required reason, bool forceHeartbeat = false}) async {},
            nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
            flushSosOutboxAndRelay: () async {},
            onSummarySos: (_, _) {},
            onSosEvent: (_, _) {},
            onSosCommunityFix: (_, _, _) {},
            clock: () => now.add(async.elapsed),
          );
          addTearDown(() {
            ctrl.dispose();
            scheduler.dispose();
          });

          ctrl.connectLiveSse(currentFix);
          fakeService.streamControllers[0].addError(StateError('drop'));
          async.flushMicrotasks();
          expect(ctrl.sseFailureCount, 1);

          // Nav becomes inactive + fix is null before timer fires -> must stop.
          active = false;
          currentFix = null;
          async.elapse(const Duration(seconds: 3));
          expect(ctrl.sseFailureCount, 1);
          expect(fakeService.streamControllers, hasLength(1));

          // Even later, no timer keeps firing.
          async.elapse(const Duration(seconds: 60));
          expect(ctrl.sseFailureCount, 1);
          expect(fakeService.streamControllers, hasLength(1));
        });
      },
    );

    test(
      'H.3-1: NavLiveSyncController stops passing legacy isRo and chosen de on en_US device yields German SOS notification via nav heartbeat and SSE',
      () async {
        IncomingSosBus.instance = IncomingSosBus();
        resetLocalNotificationsInitForTest();
        addTearDown(() {
          IncomingSosBus.instance = IncomingSosBus();
          resetLocalNotificationsInitForTest();
        });

        // 1. Verify NavLiveSyncController passes null isRo (no binary collapse)
        //    to both sendHeartbeat and connectStream.
        final spyService = _FakeTrailLiveService();
        final spyCtrl = NavLiveSyncController(
          trailId: 'trail-live-1',
          isRecording: false,
          liveService: () => spyService,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isRo: () => false,
          isStationarySleep: () => false,
          currentGeoFix: () => const ml.Geographic(lat: 45.47, lon: 25.59129),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 250.0,
          latestAccuracy: () => 8.0,
          latestRawLat: () => 45.47,
          latestRawLon: () => 25.59129,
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
        );
        addTearDown(spyCtrl.dispose);

        await spyCtrl.executeCoalescedRadioBurst(
          const RadioBurstContext(
            reason: 'locale-check',
            isStationary: false,
            sosActive: false,
            includeHeartbeat: true,
          ),
        );
        spyCtrl.connectLiveSse(const ml.Geographic(lat: 45.47, lon: 25.59129));
        expect(spyService.seenHeartbeatIsRo, [isNull]);
        expect(spyService.seenStreamIsRo, [isNull]);
        expect(spyService.seenHeartbeatChosenLocale, [isNull]);
        expect(spyService.seenStreamChosenLocale, [isNull]);

        // Also verify optional chosenLocale callback is forwarded when supplied.
        final spyService2 = _FakeTrailLiveService();
        final spyCtrl2 = NavLiveSyncController(
          trailId: 'trail-live-1',
          isRecording: false,
          liveService: () => spyService2,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          chosenLocale: () => const Locale('de'),
          isStationarySleep: () => false,
          currentGeoFix: () => const ml.Geographic(lat: 45.47, lon: 25.59129),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 250.0,
          latestAccuracy: () => 8.0,
          latestRawLat: () => 45.47,
          latestRawLon: () => 25.59129,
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
        );
        addTearDown(spyCtrl2.dispose);
        await spyCtrl2.executeCoalescedRadioBurst(
          const RadioBurstContext(
            reason: 'locale-callback-check',
            isStationary: false,
            sosActive: false,
            includeHeartbeat: true,
          ),
        );
        spyCtrl2.connectLiveSse(const ml.Geographic(lat: 45.47, lon: 25.59129));
        expect(spyService2.seenHeartbeatChosenLocale, [const Locale('de')]);
        expect(spyService2.seenStreamChosenLocale, [const Locale('de')]);

        // 2. End-to-end with real TrailLiveService: chosen 'de' on en_US device
        //    through BOTH nav heartbeat and nav SSE yields AppLocalizationsDe
        //    with German decimal comma ('1,6 km'), even though isRo: () => false.
        final expectedDe = lookupAppLocalizations(const Locale('de'));
        final alertHb = SosAlertModel(
          id: 'srv-nav-hb',
          clientSosId: '0123456789abcdef',
          trailId: 'trail-live-1',
          requesterName: 'Ana',
          reason: SosReason.injury,
          message: 'glezna',
          lat: 45.48395,
          lon: 25.59129,
          createdAt: DateTime.utc(2026, 11, 21, 10),
          status: 'active',
        );
        final alertSse = alertHb.copyWith(
          id: 'srv-nav-sse',
          clientSosId: 'fedcba9876543210',
        );

        final capturedL10n = <AppLocalizations>[];
        final shownBodies = <String>[];
        final shownTitles = <String>[];
        final fakePlugin = _NavSosCapturePlugin(shownTitles, shownBodies);

        final dio = Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
          ..httpClientAdapter = _NavLiveLocaleAdapter(
            heartbeatSos: alertHb,
            sseSos: alertSse,
          );
        final liveService = TrailLiveService(
          dio: dio,
          tokenLoader: () async => 'c' * 64,
          notifiedStoreFile: () async => null,
          deviceLocale: () => const Locale('en', 'US'),
          notificationHelper: SosLocalNotificationHelper(
            plugin: fakePlugin,
            ensureInitializedOverride: () async => true,
            isAndroidOverride: false,
            quietAfter: const Duration(hours: 1),
            deviceLocale: () => const Locale('en', 'US'),
            l10nLookup: (loc) {
              final l = lookupAppLocalizations(loc);
              capturedL10n.add(l);
              return l;
            },
          ),
        )..setChosenLocale(const Locale('de'));

        final ctrl = NavLiveSyncController(
          trailId: 'trail-live-1',
          isRecording: false,
          liveService: () => liveService,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isRo: () => false,
          isStationarySleep: () => false,
          currentGeoFix: () => const ml.Geographic(lat: 45.47, lon: 25.59129),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 250.0,
          latestAccuracy: () => 8.0,
          latestRawLat: () => 45.47,
          latestRawLon: () => 25.59129,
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
        );
        addTearDown(ctrl.dispose);

        await ctrl.executeCoalescedRadioBurst(
          const RadioBurstContext(
            reason: 'nav-hb-de',
            isStationary: false,
            sosActive: false,
            includeHeartbeat: true,
          ),
        );
        expect(capturedL10n, hasLength(1));
        expect(capturedL10n.last, isA<AppLocalizationsDe>());
        expect(shownTitles.last, expectedDe.incoming_sos_title('Ana'));
        expect(shownBodies.last, contains('1,6 km'));

        ctrl.connectLiveSse(const ml.Geographic(lat: 45.47, lon: 25.59129));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(capturedL10n, hasLength(2));
        expect(capturedL10n.last, isA<AppLocalizationsDe>());
        expect(shownTitles.last, expectedDe.incoming_sos_title('Ana'));
        expect(shownBodies.last, contains('1,6 km'));

        // 3. Also verify device locale de_DE with chosenLocale: null does NOT
        //    collapse to English through NavLiveSyncController.
        IncomingSosBus.instance = IncomingSosBus();
        final capturedDeviceDe = <AppLocalizations>[];
        final deviceDeBodies = <String>[];
        final deviceDeDio =
            Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
              ..httpClientAdapter = _NavLiveLocaleAdapter(
                heartbeatSos: alertHb,
                sseSos: alertSse,
              );
        final deviceDeService = TrailLiveService(
          dio: deviceDeDio,
          tokenLoader: () async => 'c' * 64,
          notifiedStoreFile: () async => null,
          deviceLocale: () => const Locale('de', 'DE'),
          notificationHelper: SosLocalNotificationHelper(
            plugin: _NavSosCapturePlugin(<String>[], deviceDeBodies),
            ensureInitializedOverride: () async => true,
            isAndroidOverride: false,
            quietAfter: const Duration(hours: 1),
            deviceLocale: () => const Locale('de', 'DE'),
            l10nLookup: (loc) {
              final l = lookupAppLocalizations(loc);
              capturedDeviceDe.add(l);
              return l;
            },
          ),
        );
        final ctrlDeviceDe = NavLiveSyncController(
          trailId: 'trail-live-1',
          isRecording: false,
          liveService: () => deviceDeService,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isRo: () => false,
          isStationarySleep: () => false,
          currentGeoFix: () => const ml.Geographic(lat: 45.47, lon: 25.59129),
          userAltitudeM: () => 1400.0,
          alongTrackM: () => 250.0,
          latestAccuracy: () => 8.0,
          latestRawLat: () => 45.47,
          latestRawLon: () => 25.59129,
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
        );
        addTearDown(ctrlDeviceDe.dispose);

        await ctrlDeviceDe.executeCoalescedRadioBurst(
          const RadioBurstContext(
            reason: 'nav-hb-device-de',
            isStationary: false,
            sosActive: false,
            includeHeartbeat: true,
          ),
        );
        ctrlDeviceDe.connectLiveSse(
          const ml.Geographic(lat: 45.47, lon: 25.59129),
        );
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(capturedDeviceDe, hasLength(2));
        expect(capturedDeviceDe[0], isA<AppLocalizationsDe>());
        expect(capturedDeviceDe[1], isA<AppLocalizationsDe>());
        expect(deviceDeBodies[0], contains('1,6 km'));
        expect(deviceDeBodies[1], contains('1,6 km'));
      },
    );

    group('S0-16 nearby prompt filter (hazard category + ahead-on-route)', () {
      // Straight northbound trail: 45.0000 -> 45.0100 (~1113 m), lon 25.0000.
      TrackPositionMatcher buildLinearMatcher() {
        final shape = <ml.Geographic>[
          for (var i = 0; i <= 10; i++)
            ml.Geographic(lat: 45.0 + i * 0.001, lon: 25.0),
        ];
        final cum = <double>[0.0];
        for (var i = 1; i < shape.length; i++) {
          cum.add(
            cum.last +
                ml.SphericalGreatCircle(shape[i - 1]).distanceTo(shape[i]),
          );
        }
        return TrackPositionMatcher(shape: shape, cumulativeMeters: cum);
      }

      NavLiveSyncController buildController({
        required ml.Geographic fix,
        required double? alongM,
        required TrackPositionMatcher? matcher,
        required DateTime now,
      }) {
        final scheduler = RadioSyncScheduler(
          onCoalescedBurst: (_) async => true,
          jitterFactor: 0.0,
        );
        addTearDown(scheduler.dispose);
        final ctrl = NavLiveSyncController(
          trailId: 'trail-s016',
          isRecording: false,
          liveService: () => null,
          isActive: () => true,
          isUiVisible: () => true,
          isOnline: () => true,
          isStationarySleep: () => false,
          currentGeoFix: () => fix,
          userAltitudeM: () => 1200.0,
          alongTrackM: () => alongM,
          latestAccuracy: () => 6.0,
          latestRawLat: () => fix.lat,
          latestRawLon: () => fix.lon,
          latestHeading: () => 0.0,
          latestSpeed: () => 1.2,
          selfGroupDisplayName: () => 'Drumeț',
          isBleSupported: () => false,
          publishBleGroupPosition: (_) async {},
          trackMatcher: () => matcher,
          triggerImmediateBurst:
              ({required reason, bool forceHeartbeat = false}) async {},
          nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
          flushSosOutboxAndRelay: () async {},
          onSummarySos: (_, _) {},
          onSosEvent: (_, _) {},
          onSosCommunityFix: (_, _, _) {},
          clock: () => now,
        );
        addTearDown(ctrl.dispose);
        return ctrl;
      }

      test(
        'ignores non-hazard categories (spring, viewpoint, shelter, deer) even ahead within 150 m',
        () {
          final now = DateTime.utc(2026, 11, 26, 10, 0);
          final matcher = buildLinearMatcher();
          // Hiker is at lat 45.0050 (~556 m along trail).
          const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
          final userAlong = matcher.projectAlongTrack(userFix)!;
          final ctrl = buildController(
            fix: userFix,
            alongM: userAlong,
            matcher: matcher,
            now: now,
          );

          // All 4 non-hazard reports are 60 m ahead of hiker on the trail.
          final nonHazards = <TrailReportModel>[
            for (final cat in const <TrailReportCategory>[
              TrailReportCategory.spring,
              TrailReportCategory.viewpoint,
              TrailReportCategory.shelter,
              TrailReportCategory.deer,
            ])
              TrailReportModel(
                id: 'rep-${cat.apiValue}',
                trailId: 'trail-s016',
                category: cat,
                kind: cat.defaultKind,
                isPermanent: cat.isPermanent,
                lat: 45.0055,
                lon: 25.0,
                createdAt: now,
                expiresAt: cat.isPermanent
                    ? null
                    : now.add(const Duration(hours: 3)),
              ),
          ];

          ctrl.liveReports.value = nonHazards;
          ctrl.refreshNearbyWazePrompt(userFix);

          expect(
            ctrl.nearbyPromptReport.value,
            isNull,
            reason:
                'springs, viewpoints, shelters, and deer must never trigger the nearby hazard prompt',
          );
        },
      );

      test(
        'ignores hazards already passed behind the hiker on the route',
        () {
          final now = DateTime.utc(2026, 11, 26, 10, 0);
          final matcher = buildLinearMatcher();
          // Hiker is at lat 45.0050 (~556 m along trail).
          const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
          final userAlong = matcher.projectAlongTrack(userFix)!;
          final ctrl = buildController(
            fix: userFix,
            alongM: userAlong,
            matcher: matcher,
            now: now,
          );

          // Bear report at lat 45.0045 (~55 m BEHIND hiker on the trail).
          final behindBear = TrailReportModel(
            id: 'rep-bear-behind',
            trailId: 'trail-s016',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.0045,
            lon: 25.0,
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 3)),
          );

          ctrl.liveReports.value = <TrailReportModel>[behindBear];
          ctrl.refreshNearbyWazePrompt(userFix);

          expect(
            ctrl.nearbyPromptReport.value,
            isNull,
            reason: 'a hazard already passed behind the hiker must not fire',
          );
        },
      );

      test(
        'triggers for hazard ahead on route within 150 m and picks closest ahead hazard',
        () {
          final now = DateTime.utc(2026, 11, 26, 10, 0);
          final matcher = buildLinearMatcher();
          const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
          final userAlong = matcher.projectAlongTrack(userFix)!;
          final ctrl = buildController(
            fix: userFix,
            alongM: userAlong,
            matcher: matcher,
            now: now,
          );

          final closerSpring = TrailReportModel(
            id: 'rep-spring-closer',
            trailId: 'trail-s016',
            category: TrailReportCategory.spring,
            kind: 'landmark_permanent',
            isPermanent: true,
            lat: 45.0052, // ~22 m ahead
            lon: 25.0,
            createdAt: now,
          );
          final behindBear = TrailReportModel(
            id: 'rep-bear-behind',
            trailId: 'trail-s016',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.0048, // ~22 m behind
            lon: 25.0,
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 3)),
          );
          final aheadDogs = TrailReportModel(
            id: 'rep-dogs-ahead',
            trailId: 'trail-s016',
            category: TrailReportCategory.shepherdDogs,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.0059, // ~100 m ahead
            lon: 25.0,
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 12)),
          );

          ctrl.liveReports.value = <TrailReportModel>[
            closerSpring,
            behindBear,
            aheadDogs,
          ];
          ctrl.refreshNearbyWazePrompt(userFix);

          expect(ctrl.nearbyPromptReport.value?.report.id, 'rep-dogs-ahead');
        },
      );

      test(
        'isAheadHazardForNotification rejects pinned non-hazard and behind hazard',
        () {
          final now = DateTime.utc(2026, 11, 26, 10, 0);
          final matcher = buildLinearMatcher();
          const userFix = ml.Geographic(lat: 45.0050, lon: 25.0);
          final userAlong = matcher.projectAlongTrack(userFix)!;
          final ctrl = buildController(
            fix: userFix,
            alongM: userAlong,
            matcher: matcher,
            now: now,
          );

          final spring = TrailReportModel(
            id: 'rep-spring',
            trailId: 'trail-s016',
            category: TrailReportCategory.spring,
            kind: 'landmark_permanent',
            isPermanent: true,
            lat: 45.0055,
            lon: 25.0,
            createdAt: now,
          );
          final behindBear = TrailReportModel(
            id: 'rep-bear-behind',
            trailId: 'trail-s016',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.0045,
            lon: 25.0,
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 3)),
          );
          final aheadBear = TrailReportModel(
            id: 'rep-bear-ahead',
            trailId: 'trail-s016',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.0055,
            lon: 25.0,
            createdAt: now,
            expiresAt: now.add(const Duration(hours: 3)),
          );

          // User manually taps a spring marker: prompt pins for on-screen inspection,
          // but background hazard notification MUST NOT fire.
          ctrl.liveReports.value = <TrailReportModel>[spring, behindBear, aheadBear];
          ctrl.onReportMarkerTapped(spring);
          expect(ctrl.nearbyPromptReport.value?.report.id, 'rep-spring');
          expect(ctrl.isAheadHazardForNotification(spring), isFalse);
          expect(ctrl.isAheadHazardForNotification(behindBear), isFalse);
          expect(ctrl.isAheadHazardForNotification(aheadBear), isTrue);
        },
      );
    });

    group('S0-17 live env_hazard_alert SSE frames', () {
      test(
        'applies env_hazard_alert SSE frames to liveEnvHazards, drops expired, and supports dismiss',
        () {
          fakeAsync((async) {
            final now = DateTime.utc(2026, 11, 26, 12, 0, 0);
            final fakeService = _FakeTrailLiveService();
            final scheduler = RadioSyncScheduler(
              onCoalescedBurst: (_) async => true,
              jitterFactor: 0.0,
            );
            final ctrl = NavLiveSyncController(
              trailId: 'trail-env-1',
              isRecording: false,
              liveService: () => fakeService,
              isActive: () => true,
              isUiVisible: () => true,
              isOnline: () => true,
              isStationarySleep: () => false,
              currentGeoFix: () =>
                  const ml.Geographic(lat: 45.4500, lon: 25.4600),
              userAltitudeM: () => 1400.0,
              alongTrackM: () => 250.0,
              latestAccuracy: () => 8.0,
              latestRawLat: () => 45.4500,
              latestRawLon: () => 25.4600,
              latestHeading: () => 90.0,
              latestSpeed: () => 1.2,
              selfGroupDisplayName: () => 'Drumeț',
              isBleSupported: () => false,
              publishBleGroupPosition: (_) async {},
              trackMatcher: () => null,
              triggerImmediateBurst:
                  ({required reason, bool forceHeartbeat = false}) async {},
              nextSseReconnectDelay: scheduler.nextSseReconnectDelay,
              flushSosOutboxAndRelay: () async {},
              onSummarySos: (_, _) {},
              onSosEvent: (_, _) {},
              onSosCommunityFix: (_, _, _) {},
              clock: () => now,
            );
            addTearDown(() {
              ctrl.dispose();
              scheduler.dispose();
            });

            ctrl.connectLiveSse(
              const ml.Geographic(lat: 45.4500, lon: 25.4600),
            );
            final wildfire = TrailEnvHazardModel(
              id: 'hz-wildfire-1',
              source: 'nasa_firms',
              hazardType: 'wildfire',
              severity: 'danger',
              title: 'Incendiu activ lângă potecă',
              lat: 45.451,
              lon: 25.461,
              expiresAt: now.add(const Duration(hours: 6)),
            );
            fakeService.streamControllers.first.add(
              TrailLiveSseEvent(
                type: TrailLiveSseEvent.envHazardAlert,
                eventId: 'evt-hz-1',
                envHazard: wildfire,
              ),
            );
            async.flushMicrotasks();

            expect(ctrl.liveEnvHazards.value, hasLength(1));
            expect(ctrl.liveEnvHazards.value.single.id, 'hz-wildfire-1');

            // Update with expired hazard removes it.
            fakeService.streamControllers.first.add(
              TrailLiveSseEvent(
                type: TrailLiveSseEvent.envHazardAlert,
                eventId: 'evt-hz-2',
                envHazard: TrailEnvHazardModel(
                  id: 'hz-wildfire-1',
                  hazardType: 'wildfire',
                  severity: 'danger',
                  expiresAt: now.subtract(const Duration(minutes: 1)),
                ),
              ),
            );
            async.flushMicrotasks();
            expect(ctrl.liveEnvHazards.value, isEmpty);

            // Forest disturbance arrives and can be dismissed.
            final dist = TrailEnvHazardModel(
              id: 'hz-dist-1',
              source: 'gfw_dist_alert',
              hazardType: 'forest_disturbance',
              severity: 'warning',
              title: 'Doborâturi de vânt',
              expiresAt: now.add(const Duration(hours: 12)),
            );
            fakeService.streamControllers.first.add(
              TrailLiveSseEvent(
                type: TrailLiveSseEvent.envHazardAlert,
                eventId: 'evt-hz-3',
                envHazard: dist,
              ),
            );
            async.flushMicrotasks();
            expect(ctrl.liveEnvHazards.value, hasLength(1));

            ctrl.dismissEnvHazard('hz-dist-1');
            expect(ctrl.liveEnvHazards.value, isEmpty);
          });
        },
      );
    });
  });
}

class _NavSosCapturePlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  _NavSosCapturePlugin(this.titles, this.bodies);
  final List<String> titles;
  final List<String> bodies;

  @override
  Future<void> show(
    int id,
    String? title,
    String? body,
    NotificationDetails? notificationDetails, {
    String? payload,
  }) async {
    if (title != null) titles.add(title);
    if (body != null) bodies.add(body);
  }
}

class _NavLiveLocaleAdapter implements HttpClientAdapter {
  _NavLiveLocaleAdapter({required this.heartbeatSos, required this.sseSos});
  final SosAlertModel heartbeatSos;
  final SosAlertModel sseSos;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.path.endsWith('/live/stream')) {
      final sseBody =
          'id: 1\nevent: sos_alert\ndata: ${jsonEncode(<String, Object?>{'sos': sseSos.toJson()})}\n\n';
      return ResponseBody(
        Stream<Uint8List>.value(Uint8List.fromList(utf8.encode(sseBody))),
        200,
        headers: const <String, List<String>>{
          Headers.contentTypeHeader: <String>['text/event-stream'],
        },
      );
    }
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'activeHikers30m': 1,
        'sosAlerts': <Object?>[heartbeatSos.toJson()],
      }),
      200,
      headers: const <String, List<String>>{
        Headers.contentTypeHeader: <String>['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}
