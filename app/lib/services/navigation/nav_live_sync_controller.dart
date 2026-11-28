// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:ui' show Locale;

import 'package:collection/collection.dart';
import 'package:dio/dio.dart' show CancelToken, Dio, Options;
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/waze_report_sheet.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/group_session_store.dart'
    show GroupErrorKind, classifyGroupError;
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/live/group_alert_watcher.dart';
import 'package:hiiko/util/live/hazard_ahead.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart'
    show groupWireAccuracy;
import 'package:hiiko/util/navigation/move_or_elapsed_gate.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';
import 'package:hiiko/util/route/track_position_matcher.dart';

/// Members not heard from for this long are removed (server GC window).
const Duration kGroupMemberDropAfter = Duration(hours: 2);

/// Owns live trail summary fetching, coalesced radio bursts (heartbeat + group
/// ping), SSE streaming & reconnect backoff, BLE/server group member merging,
/// nearby Waze prompt selection, and report/vote send + outbox orchestration.
///
/// SOS branches are never handled here — they are delegated back to
/// `navigation_screen.dart` via [onSummarySos], [onSosEvent], and
/// [onSosCommunityFix].
class NavLiveSyncController {
  NavLiveSyncController({
    required this.trailId,
    required this.isRecording,
    required TrailLiveService? Function() liveService,
    required bool Function() isActive,
    required bool Function() isUiVisible,
    required bool Function() isOnline,
    bool Function()? isRo, // Ignored; kept for caller compatibility.
    Locale? Function()? chosenLocale,
    required bool Function() isStationarySleep,
    required ml.Geographic? Function() currentGeoFix,
    required double? Function() userAltitudeM,
    required double? Function() alongTrackM,
    required double? Function() latestAccuracy,
    required double? Function() latestRawLat,
    required double? Function() latestRawLon,
    required double? Function() latestHeading,
    required double? Function() latestSpeed,
    required String Function() selfGroupDisplayName,
    required bool Function() isBleSupported,
    required Future<void> Function(BleGroupPosPacket pkt)
    publishBleGroupPosition,
    required TrackPositionMatcher? Function() trackMatcher,
    required Future<void> Function({
      required String reason,
      bool forceHeartbeat,
    })
    triggerImmediateBurst,
    required Duration Function(int failureCount) nextSseReconnectDelay,
    required Future<void> Function() flushSosOutboxAndRelay,
    required void Function(TrailLiveSummary summary, DateTime now) onSummarySos,
    required void Function(SosAlertModel incomingSos, DateTime now) onSosEvent,
    required void Function(ml.Geographic fix, double? usableAlt, DateTime now)
    onSosCommunityFix,
    bool Function()? isOffTrailAlerting,
    GroupAlertWatcher? groupAlertWatcher,
    void Function(GroupAlert alert)? onGroupAlert,
    DateTime? Function()? latestFixTime,
    bool Function()? isExpeditionMode,
    bool Function()? keepSseInBackground,
    Future<void> Function({
      required String code,
      required DateTime etaAt,
      required int extendMinutes,
    })?
    sendWatchEtaExtend,
    Dio? Function()? liveDio,
    Future<String> Function()? deviceTokenLoader,
    this.sseSilenceTimeout = kDefaultSseSilenceTimeout,
    DateTime Function()? clock,
  }) : _liveService = liveService,
       _isActive = isActive,
       _isUiVisible = isUiVisible,
       _isOnline = isOnline,
       _chosenLocale = chosenLocale,
       _isStationarySleep = isStationarySleep,
       _currentGeoFix = currentGeoFix,
       _userAltitudeM = userAltitudeM,
       _alongTrackM = alongTrackM,
       _latestAccuracy = latestAccuracy,
       _latestRawLat = latestRawLat,
       _latestRawLon = latestRawLon,
       _latestHeading = latestHeading,
       _latestSpeed = latestSpeed,
       _selfGroupDisplayName = selfGroupDisplayName,
       _isBleSupported = isBleSupported,
       _publishBleGroupPosition = publishBleGroupPosition,
       _trackMatcher = trackMatcher,
       _triggerImmediateBurst = triggerImmediateBurst,
       _nextSseReconnectDelay = nextSseReconnectDelay,
       _flushSosOutboxAndRelay = flushSosOutboxAndRelay,
       _onSummarySos = onSummarySos,
       _onSosEvent = onSosEvent,
       _onSosCommunityFix = onSosCommunityFix,
       _isOffTrailAlerting = isOffTrailAlerting ?? (() => false),
       _groupAlertWatcher =
           groupAlertWatcher ?? GroupAlertWatcher(clock: clock ?? DateTime.now),
       _onGroupAlert = onGroupAlert,
       _latestFixTime = latestFixTime ?? (() => null),
       _isExpeditionMode = isExpeditionMode ?? (() => false),
       _keepSseInBackground = keepSseInBackground ?? (() => false),
       _sendWatchEtaExtend = sendWatchEtaExtend,
       _liveDio = liveDio,
       _deviceTokenLoader =
           deviceTokenLoader ?? LiveDeviceTokenStore.getOrCreateToken,
       _clock = clock ?? DateTime.now {
    groupSession.addListener(_onGroupSessionChanged);
  }

  /// Maximum cumulative ETA extension (`+240 min` = 4 hours) matching backend.
  static const int maxWatchExtendMinutes = 240;

  String trailId;
  final bool isRecording;
  final TrailLiveService? Function() _liveService;
  final bool Function() _isActive;
  final bool Function() _isUiVisible;

  /// Wave F D1: SOS alerts must arrive while the phone is in a pocket during
  /// navigation, so the live stream may stay open in background.
  final bool Function() _keepSseInBackground;
  final Future<void> Function({
    required String code,
    required DateTime etaAt,
    required int extendMinutes,
  })?
  _sendWatchEtaExtend;
  final Dio? Function()? _liveDio;
  final Future<String> Function() _deviceTokenLoader;

  bool get _sseAllowed => _isUiVisible() || _keepSseInBackground();
  final bool Function() _isOnline;
  final Locale? Function()? _chosenLocale;
  final bool Function() _isStationarySleep;
  final ml.Geographic? Function() _currentGeoFix;
  final double? Function() _userAltitudeM;
  final double? Function() _alongTrackM;
  final double? Function() _latestAccuracy;
  final double? Function() _latestRawLat;
  final double? Function() _latestRawLon;
  final double? Function() _latestHeading;
  final double? Function() _latestSpeed;
  final String Function() _selfGroupDisplayName;
  final bool Function() _isBleSupported;
  final Future<void> Function(BleGroupPosPacket pkt) _publishBleGroupPosition;
  final TrackPositionMatcher? Function() _trackMatcher;
  final Future<void> Function({required String reason, bool forceHeartbeat})
  _triggerImmediateBurst;
  final Duration Function(int failureCount) _nextSseReconnectDelay;
  final Future<void> Function() _flushSosOutboxAndRelay;
  final void Function(TrailLiveSummary summary, DateTime now) _onSummarySos;
  final void Function(SosAlertModel incomingSos, DateTime now) _onSosEvent;
  final void Function(ml.Geographic fix, double? usableAlt, DateTime now)
  _onSosCommunityFix;
  final bool Function() _isOffTrailAlerting;
  final GroupAlertWatcher _groupAlertWatcher;
  final void Function(GroupAlert alert)? _onGroupAlert;
  final DateTime Function() _clock;

  /// Time of the own fix the pings/BLE packets carry; null = unknown.
  final DateTime? Function() _latestFixTime;
  final bool Function() _isExpeditionMode;

  final ValueNotifier<GroupSessionModel?> groupSession =
      ValueNotifier<GroupSessionModel?>(null);
  final ValueNotifier<GroupMemberModel?> selectedGroupMember =
      ValueNotifier<GroupMemberModel?>(null);
  final ValueNotifier<int?> activeHikers30m = ValueNotifier<int?>(null);
  final ValueNotifier<List<TrailReportModel>> liveReports =
      ValueNotifier<List<TrailReportModel>>(const <TrailReportModel>[]);
  final ValueNotifier<List<TrailEnvHazardModel>> liveEnvHazards =
      ValueNotifier<List<TrailEnvHazardModel>>(const <TrailEnvHazardModel>[]);
  final ValueNotifier<({TrailReportModel report, double? distanceM})?>
  nearbyPromptReport =
      ValueNotifier<({TrailReportModel report, double? distanceM})?>(null);
  final ValueNotifier<bool> liveActionBusy = ValueNotifier<bool>(false);

  /// Set to the group code when the server said twice that it has ended.
  final ValueNotifier<String?> groupExpiredCode = ValueNotifier<String?>(null);

  /// Active family-watch estimated arrival time (`I3-3`), updated locally on
  /// `+30 min ETA` taps and flushed on the next coalesced radio burst.
  final ValueNotifier<DateTime?> watchEtaAt = ValueNotifier<DateTime?>(null);

  /// Cumulative ETA extension in minutes (`0..240`).
  final ValueNotifier<int> watchExtendedMinutes = ValueNotifier<int>(0);
  int _pendingWatchExtendMinutes = 0;
  String? _lastWatchGroupCode;
  bool _lastWatchActive = false;

  int get pendingWatchExtendMinutes => _pendingWatchExtendMinutes;
  bool _rejoinInFlight = false;

  final Map<String, GroupMemberModel> _bleGroupPeers =
      <String, GroupMemberModel>{};
  final Set<String> _snoozedOrVotedReportIds = <String>{};
  final Set<String> _dismissedEnvHazardIds = <String>{};
  final MoveOrElapsedGate _bleGroupBroadcastGate = MoveOrElapsedGate(
    minDistanceMeters: 5.0,
    minElapsed: const Duration(seconds: 3),
    requireBoth: true,
  );

  /// BLE group beacon period (B4): keeps peers fresh while standing still.
  static const Duration kBleBeaconTick = Duration(seconds: 5);

  /// Default silence window after which an SSE stream with no events or
  /// `: keepalive` comments is assumed half-open and torn down (server sends
  /// `: keepalive` every ~20 s).
  static const Duration kDefaultSseSilenceTimeout = Duration(seconds: 90);

  final Duration sseSilenceTimeout;
  Timer? _bleBeaconTimer;
  int _lastBleTimestampSec = 0;

  String? _pinnedPromptReportId;
  StreamSubscription<TrailLiveSseEvent>? _liveSseSub;
  CancelToken? _liveSseCancelToken;
  Timer? _liveSseReconnectTimer;
  Timer? _liveSseSilenceTimer;
  int _liveSseGeneration = 0;
  bool _liveSseTimedOut = false;
  bool _firstHeartbeatSent = false;
  String? _lastHeartbeatStateHash;
  bool _alongTrackSuppressed = false;
  String? _lastLiveSseEventId;
  int _sseFailureCount = 0;

  String? get effectiveTrailId =>
      isRecording || trailId.isEmpty ? null : trailId;
  bool get firstHeartbeatSent => _firstHeartbeatSent;
  int get sseFailureCount => _sseFailureCount;
  String? get lastLiveSseEventId => _lastLiveSseEventId;
  bool get isLiveSseConnected => _liveSseSub != null && !_liveSseTimedOut;

  void fetchInitialTrailLiveSummary() {
    final service = _liveService();
    if (service == null || !service.isConfigured || trailId.isEmpty) return;
    unawaited(
      service
          .fetchTrailSummary(trailId)
          .then((summary) {
            if (!_isActive() || summary == null) return;
            applyLiveSummary(summary);
          })
          .catchError((Object _) {}),
    );
  }

  /// G6.4: the hike continues on another trail. Reports and hikers of the
  /// old trail are dropped and the new trail's summary is fetched; the
  /// group is untouched (the server keeps the group's own trail).
  void retargetTrail(String newTrailId) {
    if (isRecording || newTrailId.isEmpty || newTrailId == trailId) return;
    trailId = newTrailId;
    // Along-track metres are now measured on another line than the group's:
    // never compare them (pings and „X is behind” alerts get null).
    _alongTrackSuppressed = true;
    _lastHeartbeatStateHash = null;
    _lastLiveSseEventId = null;
    _sseFailureCount = 0;
    liveReports.value = const <TrailReportModel>[];
    liveEnvHazards.value = const <TrailEnvHazardModel>[];
    nearbyPromptReport.value = null;
    _pinnedPromptReportId = null;
    activeHikers30m.value = null;
    fetchInitialTrailLiveSummary();
  }

  double? _selfAlongM() => _alongTrackSuppressed ? null : _alongTrackM();

  void onLiveCommunityFix(ml.Geographic fix, double? usableAlt) {
    if (!_firstHeartbeatSent) {
      _firstHeartbeatSent = true;
      unawaited(
        _triggerImmediateBurst(reason: 'first_fix', forceHeartbeat: true),
      );
      if (_isUiVisible()) {
        connectLiveSse(fix);
      }
    }

    refreshNearbyWazePrompt(fix);

    final now = _clock();
    final activeGroup = groupSession.value;
    _syncBleBeaconTimer();
    _maybeBroadcastBleGroupPosition(fix, usableAlt, now);

    if (activeGroup != null && !activeGroup.isOfflineBleGroup) {
      _evaluateGroupAlerts(activeGroup, now: now);
    }

    _onSosCommunityFix(fix, usableAlt, now);
  }

  void _onGroupSessionChanged() {
    final session = groupSession.value;
    final nextCode = session?.code;
    final nextWatchActive = session?.watchActive ?? false;
    if (session == null ||
        (_lastWatchGroupCode != null && nextCode != _lastWatchGroupCode) ||
        (_lastWatchActive && !nextWatchActive)) {
      resetWatchEta();
    }
    _lastWatchGroupCode = nextCode;
    _lastWatchActive = nextWatchActive;
    _syncBleBeaconTimer();
  }

  void _syncBleBeaconTimer() {
    final want = groupSession.value != null && _isBleSupported();
    if (want) {
      _bleBeaconTimer ??= Timer.periodic(
        kBleBeaconTick,
        (_) => _onBleBeaconTick(),
      );
    } else {
      _bleBeaconTimer?.cancel();
      _bleBeaconTimer = null;
    }
  }

  void _onBleBeaconTick() {
    if (!_isActive()) return;
    final pos = _currentGeoFix();
    if (pos == null) return;
    _maybeBroadcastBleGroupPosition(pos, null, _clock());
  }

  Duration _bleMaxElapsed() {
    if (_isExpeditionMode()) {
      return Duration(milliseconds: _isStationarySleep() ? 120000 : 15000);
    }
    // Just under the 5 s tick so every tick may fire.
    return const Duration(milliseconds: 4500);
  }

  int? _fixAgeS(DateTime now) {
    final t = _latestFixTime();
    if (t == null) return null;
    return now.difference(t).inSeconds;
  }

  void _maybeBroadcastBleGroupPosition(
    ml.Geographic fix,
    double? usableAlt,
    DateTime now,
  ) {
    final activeGroup = groupSession.value;
    if (activeGroup == null || !_isBleSupported()) return;
    // timestampSec is the receivers' dedupe key: strictly increasing.
    final tsSec = now.toUtc().millisecondsSinceEpoch ~/ 1000;
    if (tsSec <= _lastBleTimestampSec) return;
    if (!_bleGroupBroadcastGate.checkAndRecord(
      fix,
      now,
      maxElapsedOverride: _bleMaxElapsed(),
    )) {
      return;
    }
    _lastBleTimestampSec = tsSec;
    final accM = groupWireAccuracy(
      _latestAccuracy() ?? 15.0,
      _fixAgeS(now),
    ).round().clamp(1, 255);
    final eleM = (usableAlt ?? _userAltitudeM() ?? 0.0).round();
    final pkt = BleGroupPosPacket(
      memberIdHex: activeGroup.selfMemberId,
      lat: fix.lat,
      lon: fix.lon,
      eleM: eleM,
      accuracyM: accM,
      inNavigation: true,
      headingDeg: _latestHeading(),
      speedMps: _latestSpeed(),
      displayName: _selfGroupDisplayName(),
      timestampSec: tsSec,
    );
    unawaited(_publishBleGroupPosition(pkt));
  }

  void _evaluateGroupAlerts(GroupSessionModel session, {DateTime? now}) {
    if (session.isOfflineBleGroup) return;
    final alerts = _groupAlertWatcher.onSession(
      session,
      selfAlongM: _selfAlongM(),
      selfPos: _currentGeoFix(),
      now: now ?? _clock(),
    );
    if (alerts.isEmpty) return;
    for (final alert in alerts) {
      _onGroupAlert?.call(alert);
    }
  }

  /// The server answered 404 for [lost]: try one rejoin (a group header can
  /// outlive a server restart), then give up and report it.
  Future<void> _handleGroupNotFound(GroupSessionModel lost) async {
    if (_rejoinInFlight) return;
    final service = _liveService();
    if (service == null || !service.isConfigured) return;
    _rejoinInFlight = true;
    try {
      final rejoined = await service.joinGroup(
        code: lost.code,
        displayName: _selfGroupDisplayName(),
      );
      if (!_isActive()) return;
      final cur = groupSession.value;
      if (cur == null || cur.code != lost.code) return;
      final nextSelfId = rejoined.selfMemberId.isNotEmpty
          ? rejoined.selfMemberId
          : cur.selfMemberId;
      groupSession.value = cur.copyWith(
        selfMemberId: nextSelfId,
        expiresAt: rejoined.expiresAt ?? cur.expiresAt,
        watchActive: rejoined.watchActive,
        members: mergeGroupMembersWithBle(
          serverMembers: _toPhoneClock(rejoined.members),
          selfMemberId: nextSelfId,
          previousMembers: cur.members,
        ),
      );
    } catch (e) {
      if (!_isActive()) return;
      if (classifyGroupError(e) != GroupErrorKind.expired) return;
      final cur = groupSession.value;
      if (cur == null || cur.code != lost.code) return;
      clearBleGroupPeers();
      selectedGroupMember.value = null;
      resetWatchEta();
      // Order matters: listeners of groupExpiredCode read a null session.
      groupSession.value = null;
      groupExpiredCode.value = lost.code;
      NavTrace.instance.event('group', {
        'action': 'expired',
        'code': lost.code,
      });
    } finally {
      _rejoinInFlight = false;
    }
  }

  /// Extends the active family-watch ETA by `+30 min` locally right away
  /// (capped at `+240 min` cumulative) and queues the delta for the next
  /// coalesced radio burst (including temporary offline outbox buffering).
  bool extendWatchEtaBy30m({DateTime? baselineEta}) {
    if (watchExtendedMinutes.value + 30 > maxWatchExtendMinutes) {
      return false;
    }
    final base =
        watchEtaAt.value ??
        baselineEta ??
        _clock().toUtc().add(const Duration(hours: 2));
    watchEtaAt.value = base.toUtc().add(const Duration(minutes: 30));
    watchExtendedMinutes.value += 30;
    _pendingWatchExtendMinutes = (_pendingWatchExtendMinutes + 30).clamp(
      0,
      maxWatchExtendMinutes,
    );
    unawaited(
      _triggerImmediateBurst(reason: 'extend_watch_eta', forceHeartbeat: false),
    );
    return true;
  }

  /// Clears local watch ETA extension state when a watch link is revoked or
  /// the group session ends.
  void resetWatchEta() {
    watchEtaAt.value = null;
    watchExtendedMinutes.value = 0;
    _pendingWatchExtendMinutes = 0;
  }

  Future<void> _flushPendingWatchEta(GroupSessionModel session) async {
    final delta = _pendingWatchExtendMinutes;
    if (delta <= 0) return;
    final targetEta =
        watchEtaAt.value ?? _clock().toUtc().add(Duration(minutes: delta));
    _pendingWatchExtendMinutes -= delta;
    try {
      if (_sendWatchEtaExtend != null) {
        await _sendWatchEtaExtend(
          code: session.code,
          etaAt: targetEta,
          extendMinutes: delta,
        );
        return;
      }
      final dio = _liveDio?.call();
      if (dio != null) {
        final token = await _deviceTokenLoader();
        await dio.post<Object?>(
          '/live/groups/${Uri.encodeComponent(session.code.trim().toUpperCase())}/watch',
          data: <String, Object?>{
            'extendMinutes': delta,
            'eta_at': targetEta.toUtc().toIso8601String(),
          },
          options: Options(
            headers: <String, dynamic>{'X-Device-Token': token},
          ),
        );
        return;
      }
      _pendingWatchExtendMinutes = (_pendingWatchExtendMinutes + delta).clamp(
        0,
        maxWatchExtendMinutes,
      );
    } catch (_) {
      _pendingWatchExtendMinutes = (_pendingWatchExtendMinutes + delta).clamp(
        0,
        maxWatchExtendMinutes,
      );
      rethrow;
    }
  }

  Future<bool?> executeCoalescedRadioBurst(RadioBurstContext ctx) async {
    _expireStaleMembers(_clock());
    final service = _liveService();
    final hasService = service != null && service.isConfigured;
    final hasWatchSender =
        _sendWatchEtaExtend != null || _liveDio?.call() != null;
    if (!hasService && !hasWatchSender) return false;
    if (!_isOnline() && !ctx.sosActive) return false;

    var anyAttempted = false;
    var anySucceeded = false;
    final tasks = <Future<void>>[];

    tasks.add(_flushSosOutboxAndRelay().catchError((Object _) {}));

    final session = groupSession.value;
    final pos = _currentGeoFix();
    if (_isOnline() &&
        _pendingWatchExtendMinutes > 0 &&
        session != null &&
        !session.isOfflineBleGroup &&
        session.watchActive &&
        hasWatchSender) {
      anyAttempted = true;
      tasks.add(
        _flushPendingWatchEta(session)
            .then((_) {
              anySucceeded = true;
            })
            .catchError((Object _) {}),
      );
    }

    if (hasService &&
        session != null &&
        !session.isOfflineBleGroup &&
        pos != null) {
      anyAttempted = true;
      final rawAcc = _latestAccuracy();
      final acc = groupWireAccuracy(
        (rawAcc != null && rawAcc > 0) ? rawAcc : 15.0,
        _fixAgeS(_clock()),
      );
      final sseLive = isLiveSseConnected && _isUiVisible();
      tasks.add(
        service
            .pingGroup(
              code: session.code,
              lat: _latestRawLat() ?? pos.lat,
              lon: _latestRawLon() ?? pos.lon,
              ele: _userAltitudeM(),
              accuracy: acc,
              heading: _latestHeading(),
              speed: _latestSpeed(),
              alongTrackM: _selfAlongM(),
              inNavigation: true,
              stationary: ctx.isStationary,
              offTrail: _isOffTrailAlerting(),
              ackOnly: sseLive,
            )
            .then((updated) {
              anySucceeded = true;
              if (!_isActive()) return;
              final cur = groupSession.value;
              if (cur == null || cur.code != updated.code) return;
              if (!updated.hasMembersSnapshot) return; // ?ack=1 fast 200 OK
              final nextSelfId = updated.selfMemberId.isNotEmpty
                  ? updated.selfMemberId
                  : cur.selfMemberId;
              final nextSession = cur.copyWith(
                selfMemberId: nextSelfId,
                expiresAt: updated.expiresAt ?? cur.expiresAt,
                watchActive: updated.watchActive,
                members: mergeGroupMembersWithBle(
                  serverMembers: _toPhoneClock(updated.members),
                  selfMemberId: nextSelfId,
                  previousMembers: cur.members,
                ),
              );
              groupSession.value = nextSession;
              _evaluateGroupAlerts(nextSession);
            })
            .catchError((Object e) {
              if (classifyGroupError(e) == GroupErrorKind.expired) {
                unawaited(_handleGroupNotFound(session));
              }
            }),
      );
    }

    if (hasService && ctx.includeHeartbeat && pos != null) {
      anyAttempted = true;
      tasks.add(
        service
            .sendHeartbeat(
              trailId: effectiveTrailId,
              lat: pos.lat,
              lon: pos.lon,
              ele: _userAltitudeM(),
              inNavigation: true,
              stationary: ctx.isStationary,
              stateHash: _lastHeartbeatStateHash,
              chosenLocale: _chosenLocale?.call(),
            )
            .then((summary) {
              if (summary == null) return;
              anySucceeded = true;
              if (!_isActive()) return;
              if (summary.stateHash != null && summary.stateHash!.isNotEmpty) {
                _lastHeartbeatStateHash = summary.stateHash;
              }
              if (summary.unchanged) {
                activeHikers30m.value = summary.activeHikers30m;
              } else {
                applyLiveSummary(summary);
              }
            })
            .catchError((Object _) {}),
      );
    }

    await Future.wait(tasks);
    if (!anyAttempted) return null;
    return anySucceeded;
  }

  void connectLiveSse(ml.Geographic pos) {
    final service = _liveService();
    if (service == null || !service.isConfigured || !_sseAllowed) return;
    if (!_isOnline()) return;
    _disconnectLiveSseStream(cancelReconnect: true);
    unawaited(_flushSosOutboxAndRelay());
    final gen = ++_liveSseGeneration;
    final cancelToken = CancelToken();
    _liveSseCancelToken = cancelToken;
    _liveSseSub = service
        .connectStream(
          lat: pos.lat,
          lon: pos.lon,
          trailId: effectiveTrailId,
          groupCode: groupSession.value?.code,
          lastEventId: _lastLiveSseEventId,
          cancelToken: cancelToken,
          chosenLocale: _chosenLocale?.call(),
        )
        .listen(
          (event) {
            if (gen != _liveSseGeneration) return;
            handleLiveSseEvent(event);
          },
          onError: (Object _) {
            if (gen != _liveSseGeneration) return;
            _handleLiveSseClosed();
          },
          onDone: () {
            if (gen != _liveSseGeneration) return;
            _handleLiveSseClosed();
          },
        );
    _resetLiveSseSilenceWatchdog();
  }

  void disconnectLiveSse() {
    _liveSseTimedOut = false;
    _disconnectLiveSseStream(cancelReconnect: true);
  }

  void _disconnectLiveSseStream({required bool cancelReconnect}) {
    _liveSseGeneration++;
    _liveSseSilenceTimer?.cancel();
    _liveSseSilenceTimer = null;
    if (cancelReconnect) {
      _liveSseReconnectTimer?.cancel();
      _liveSseReconnectTimer = null;
    }
    final sub = _liveSseSub;
    _liveSseSub = null;
    if (sub != null) {
      unawaited(sub.cancel());
    }
    final token = _liveSseCancelToken;
    _liveSseCancelToken = null;
    if (token != null && !token.isCancelled) {
      token.cancel('disconnect');
    }
  }

  void _resetLiveSseSilenceWatchdog() {
    _liveSseSilenceTimer?.cancel();
    _liveSseSilenceTimer = null;
    if (_liveSseSub == null || !_isActive()) return;
    final gen = _liveSseGeneration;
    _liveSseSilenceTimer = Timer(sseSilenceTimeout, () {
      if (gen != _liveSseGeneration) return;
      _onLiveSseSilenceTimeout();
    });
  }

  void _onLiveSseSilenceTimeout() {
    _liveSseTimedOut = true;
    _disconnectLiveSseStream(cancelReconnect: false);
    scheduleLiveSseReconnect();
  }

  void _handleLiveSseClosed() {
    _disconnectLiveSseStream(cancelReconnect: false);
    scheduleLiveSseReconnect();
  }

  void scheduleLiveSseReconnect() {
    if (!_isActive() || !_sseAllowed) return;
    if (!_isOnline()) return;
    if (_liveSseReconnectTimer?.isActive ?? false) return;
    final delay = _nextSseReconnectDelay(++_sseFailureCount);
    _liveSseReconnectTimer = Timer(delay, () {
      _liveSseReconnectTimer = null;
      if (!_isActive() || !_sseAllowed) return;
      final pos = _currentGeoFix();
      if (pos == null) {
        scheduleLiveSseReconnect();
        return;
      }
      connectLiveSse(pos);
    });
  }

  void applyLiveSummary(TrailLiveSummary summary) {
    final now = _clock();
    activeHikers30m.value = summary.activeHikers30m;
    liveReports.value = summary.visibleReports(now: now);
    liveEnvHazards.value = summary.envHazards
        .where(
          (h) => h.isVisibleAt(now) && !_dismissedEnvHazardIds.contains(h.id),
        )
        .toList(growable: false);

    _onSummarySos(summary, now);

    final fix = _currentGeoFix();
    if (fix != null) {
      refreshNearbyWazePrompt(fix);
    }
  }

  void handleLiveSseEvent(TrailLiveSseEvent event) {
    if (!_isActive()) return;
    _liveSseTimedOut = false;
    _resetLiveSseSilenceWatchdog();
    if (event.eventId != null && event.eventId!.isNotEmpty) {
      _lastLiveSseEventId = event.eventId;
      _sseFailureCount = 0;
    }
    if (event.isKeepalive) {
      _sseFailureCount = 0;
      return;
    }
    if (event.type == TrailLiveSseEvent.resyncRequired) {
      _lastHeartbeatStateHash = null;
      unawaited(
        _triggerImmediateBurst(reason: 'sse_resync', forceHeartbeat: true),
      );
      final session = groupSession.value;
      final service = _liveService();
      if (session != null &&
          !session.isOfflineBleGroup &&
          service != null &&
          service.isConfigured) {
        unawaited(
          service
              .getGroup(session.code)
              .then((fresh) {
                if (!_isActive()) return;
                final cur = groupSession.value;
                if (cur == null || cur.code != fresh.code) return;
                final nextSession = cur.copyWith(
                  watchActive: fresh.watchActive,
                  members: mergeGroupMembersWithBle(
                    serverMembers: _toPhoneClock(fresh.members),
                    selfMemberId: cur.selfMemberId,
                    previousMembers: cur.members,
                  ),
                );
                groupSession.value = nextSession;
                _evaluateGroupAlerts(nextSession);
              })
              .catchError((Object e) {
                if (classifyGroupError(e) == GroupErrorKind.expired) {
                  unawaited(_handleGroupNotFound(session));
                }
              }),
        );
      }
      return;
    }

    final now = _clock();
    final incomingReport = event.report;
    if (incomingReport != null) {
      final next = List<TrailReportModel>.of(liveReports.value);
      final idx = next.indexWhere((r) => r.id == incomingReport.id);
      if (!incomingReport.isVisibleAt(now)) {
        if (idx >= 0) next.removeAt(idx);
      } else if (idx >= 0) {
        next[idx] = incomingReport;
      } else {
        next.insert(0, incomingReport);
      }
      liveReports.value = next;
      final fix = _currentGeoFix();
      if (fix != null) refreshNearbyWazePrompt(fix);
    }

    final incomingSos = event.sos;
    if (incomingSos != null) {
      _onSosEvent(incomingSos, now);
    }

    final incomingEnvHazard = event.envHazard;
    if (incomingEnvHazard != null) {
      final next = List<TrailEnvHazardModel>.of(liveEnvHazards.value);
      final idx = next.indexWhere((h) => h.id == incomingEnvHazard.id);
      if (!incomingEnvHazard.isVisibleAt(now) ||
          _dismissedEnvHazardIds.contains(incomingEnvHazard.id)) {
        if (idx >= 0) next.removeAt(idx);
      } else if (idx >= 0) {
        next[idx] = incomingEnvHazard;
      } else {
        next.insert(0, incomingEnvHazard);
      }
      liveEnvHazards.value = next;
    }

    final sseMember = event.groupMember;
    if (event.type == TrailLiveSseEvent.groupMemberUpdate &&
        sseMember != null) {
      final session = groupSession.value;
      if (session != null &&
          (event.groupCode == null || event.groupCode == session.code)) {
        final incoming = _memberToPhoneClock(
          sseMember,
          _liveService()?.serverClockOffset,
        ).copyWith(isSelf: sseMember.memberId == session.selfMemberId);
        final nextMembers = mergeGroupMembersWithBle(
          serverMembers: <GroupMemberModel>[
            for (final m in session.members)
              if (m.memberId == incoming.memberId) incoming else m,
            if (!session.members.any((m) => m.memberId == incoming.memberId))
              incoming,
          ],
          selfMemberId: session.selfMemberId,
        );
        final nextSession = session.copyWith(members: nextMembers);
        groupSession.value = nextSession;
        _evaluateGroupAlerts(nextSession, now: now);
        if (selectedGroupMember.value?.memberId == incoming.memberId) {
          selectedGroupMember.value = incoming;
        }
      }
    } else if (event.type == TrailLiveSseEvent.groupMemberLeft &&
        event.leftMemberId != null) {
      final leftId = event.leftMemberId!;
      final session = groupSession.value;
      if (session != null &&
          (event.groupCode == null || event.groupCode == session.code)) {
        _bleGroupPeers.remove(leftId);
        final nextMembers = session.members
            .where((m) => m.memberId != leftId)
            .toList(growable: false);
        groupSession.value = session.copyWith(members: nextMembers);
        if (selectedGroupMember.value?.memberId == leftId) {
          selectedGroupMember.value = null;
        }
      }
    }
  }

  void clearBleGroupPeers() {
    _bleGroupPeers.clear();
  }

  List<GroupMemberModel> mergeGroupMembersWithBle({
    required List<GroupMemberModel> serverMembers,
    required String selfMemberId,
    List<GroupMemberModel> previousMembers = const <GroupMemberModel>[],
  }) {
    final nowUtc = _clock().toUtc();
    _bleGroupPeers.removeWhere((_, peer) {
      final ts = peer.updatedAt;
      return ts != null && nowUtc.difference(ts).inSeconds > 120;
    });

    final byId = <String, GroupMemberModel>{};
    for (final m in serverMembers) {
      byId[m.memberId] = m.memberId == selfMemberId
          ? m.copyWith(isSelf: true)
          : m;
    }

    for (final blePeer in _bleGroupPeers.values) {
      if (blePeer.memberId == selfMemberId) continue;
      final existing = byId[blePeer.memberId];
      if (existing == null) {
        byId[blePeer.memberId] = blePeer;
      } else {
        final existingTs = existing.updatedAt;
        final bleTs = blePeer.updatedAt;
        final preferBleCoords =
            bleTs != null && (existingTs == null || bleTs.isAfter(existingTs));
        byId[blePeer.memberId] = preferBleCoords
            ? blePeer.copyWith(
                alongTrackM: blePeer.alongTrackM ?? existing.alongTrackM,
              )
            : existing.copyWith(
                viaBluetooth: true,
                bleHopCount: blePeer.bleHopCount,
              );
      }
    }

    // B3: the server lists only members seen in the last 10 min; keep the
    // others (the sheet greys them) until they are 2 h old.
    for (final prev in previousMembers) {
      if (byId.containsKey(prev.memberId)) continue;
      if (prev.isSelf || prev.memberId == selfMemberId) continue;
      final ts = prev.updatedAt;
      if (ts == null || nowUtc.difference(ts) > kGroupMemberDropAfter) {
        continue;
      }
      byId[prev.memberId] = prev;
    }
    byId.removeWhere((id, m) {
      if (m.isSelf || id == selfMemberId) return false;
      final ts = m.updatedAt;
      return ts != null && nowUtc.difference(ts) > kGroupMemberDropAfter;
    });

    return byId.values.toList(growable: false);
  }

  /// Server `updatedAt` is server time; fusion and the sheet compare with
  /// the phone clock.
  List<GroupMemberModel> _toPhoneClock(List<GroupMemberModel> members) {
    final offset = _liveService()?.serverClockOffset;
    if (offset == null || offset == Duration.zero) return members;
    return <GroupMemberModel>[
      for (final m in members) _memberToPhoneClock(m, offset),
    ];
  }

  GroupMemberModel _memberToPhoneClock(GroupMemberModel m, Duration? offset) {
    final ts = m.updatedAt;
    if (offset == null || ts == null) return m;
    return m.copyWith(updatedAt: ts.subtract(offset));
  }

  /// Drops members older than [kGroupMemberDropAfter] even when no server
  /// snapshot arrives (ack-only pings while SSE is connected).
  void _expireStaleMembers(DateTime now) {
    final session = groupSession.value;
    if (session == null) return;
    final nowUtc = now.toUtc();
    final kept = session.members
        .where((m) {
          if (m.isSelf || m.memberId == session.selfMemberId) return true;
          final ts = m.updatedAt;
          return ts == null || nowUtc.difference(ts) <= kGroupMemberDropAfter;
        })
        .toList(growable: false);
    if (kept.length == session.members.length) return;
    groupSession.value = session.copyWith(members: kept);
    final sel = selectedGroupMember.value;
    if (sel != null && !kept.any((m) => m.memberId == sel.memberId)) {
      selectedGroupMember.value = null;
    }
  }

  void onBleGroupPosReceived(BleGroupPosPacket pkt) {
    if (!_isActive()) return;
    final session = groupSession.value;
    if (session == null) return;
    if (pkt.memberIdHex == session.selfMemberId) return;

    if (pkt.memberLeft) {
      _bleGroupPeers.remove(pkt.memberIdHex);
      final remaining = session.members
          .where((m) => m.memberId != pkt.memberIdHex)
          .toList(growable: false);
      groupSession.value = session.copyWith(members: remaining);
      if (selectedGroupMember.value?.memberId == pkt.memberIdHex) {
        selectedGroupMember.value = null;
      }
      return;
    }

    final matcher = _trackMatcher();
    final matchedAlong = matcher?.projectAlongTrack(
      ml.Geographic(lat: pkt.lat, lon: pkt.lon),
    );

    final member = GroupMemberModel(
      memberId: pkt.memberIdHex,
      displayName: pkt.displayName.isNotEmpty
          ? pkt.displayName
          : _selfGroupDisplayName(),
      colorHex: pkt.colorHex,
      lat: pkt.lat,
      lon: pkt.lon,
      ele: pkt.eleM.toDouble(),
      accuracy: pkt.accuracyM.toDouble(),
      heading: pkt.headingDeg,
      speed: pkt.speedMps,
      alongTrackM: matchedAlong,
      inNavigation: pkt.inNavigation,
      isSelf: false,
      viaBluetooth: true,
      bleHopCount: pkt.hopCount,
      updatedAt: _clock().toUtc(),
    );

    _bleGroupPeers[member.memberId] = member;
    final nextMembers = mergeGroupMembersWithBle(
      serverMembers: session.members,
      selfMemberId: session.selfMemberId,
    );
    groupSession.value = session.copyWith(members: nextMembers);
    if (selectedGroupMember.value?.memberId == member.memberId) {
      selectedGroupMember.value = member;
    }
  }

  /// True iff [report] is an actual hazard located ahead on the active route
  /// within the RD11-2 lookahead window (`<= 500 m` along-route / `<= 60 m`
  /// corridor), eligible for the high-priority background hazard notification
  /// (id 44).
  bool isAheadHazardForNotification(TrailReportModel report) {
    if (!report.category.isHazard) return false;
    final fix = _currentGeoFix();
    if (fix == null) return false;
    return findNearestHazardAhead(
          reports: <TrailReportModel>[report],
          userFix: fix,
          now: _clock(),
          trackMatcher: _trackMatcher(),
          userAlongM: _alongTrackM(),
          dismissedIds: _snoozedOrVotedReportIds,
        ) !=
        null;
  }

  void dismissEnvHazard(String hazardId) {
    _dismissedEnvHazardIds.add(hazardId);
    final next = liveEnvHazards.value
        .where((h) => h.id != hazardId)
        .toList(growable: false);
    if (next.length != liveEnvHazards.value.length) {
      liveEnvHazards.value = next;
    }
  }

  void refreshNearbyWazePrompt(ml.Geographic fix) {
    final now = _clock();
    final reports = liveReports.value;
    if (reports.isEmpty) {
      if (nearbyPromptReport.value != null) {
        nearbyPromptReport.value = null;
        _pinnedPromptReportId = null;
      }
      return;
    }

    if (_pinnedPromptReportId != null) {
      final pinned = reports.firstWhereOrNull(
        (r) => r.id == _pinnedPromptReportId,
      );
      if (pinned != null && pinned.isVisibleAt(now)) {
        final d = ml.SphericalGreatCircle(fix)
            .distanceTo(ml.Geographic(lat: pinned.lat, lon: pinned.lon));
        nearbyPromptReport.value = (report: pinned, distanceM: d);
        return;
      }
      _pinnedPromptReportId = null;
    }

    final closest = findNearestHazardAhead(
      reports: reports,
      userFix: fix,
      now: now,
      trackMatcher: _trackMatcher(),
      userAlongM: _alongTrackM(),
      dismissedIds: _snoozedOrVotedReportIds,
    );

    if (closest == null) {
      if (nearbyPromptReport.value != null) {
        nearbyPromptReport.value = null;
      }
    } else {
      final prev = nearbyPromptReport.value;
      if (prev == null ||
          prev.report.id != closest.report.id ||
          ((prev.distanceM ?? 0) - closest.distanceM).abs() >= 5.0) {
        nearbyPromptReport.value = (
          report: closest.report,
          distanceM: closest.distanceM,
        );
      }
    }
  }

  void onReportMarkerTapped(TrailReportModel report) {
    _pinnedPromptReportId = report.id;
    final fix = _currentGeoFix();
    final d = fix == null
        ? null
        : ml.SphericalGreatCircle(fix)
              .distanceTo(ml.Geographic(lat: report.lat, lon: report.lon));
    nearbyPromptReport.value = (report: report, distanceM: d);
  }

  void dismissPromptReport(TrailReportModel report) {
    _snoozedOrVotedReportIds.add(report.id);
    if (_pinnedPromptReportId == report.id) {
      _pinnedPromptReportId = null;
    }
    nearbyPromptReport.value = null;
  }

  Future<void> submitWazeReport({
    required WazeReportSubmission submission,
    required ml.Geographic pos,
    required double? ele,
    required double? alongTrackM,
    required Future<String> Function() enqueueInOutbox,
    required void Function() onQueued,
  }) async {
    final targetTrailId = effectiveTrailId;
    final service = _liveService();
    final online = _isOnline();

    Future<void> queueReportOptimistically() async {
      final queuedId = await enqueueInOutbox();
      if (!_isActive()) return;
      final now = _clock().toUtc();
      final ttl = submission.category.defaultTtl;
      final optimistic = TrailReportModel(
        id: 'queued-$queuedId',
        trailId: targetTrailId,
        category: submission.category,
        kind: submission.category.defaultKind,
        isPermanent: submission.category.isPermanent,
        note: submission.note.trim(),
        lat: pos.lat,
        lon: pos.lon,
        ele: ele ?? 0.0,
        alongTrackM: alongTrackM,
        photoVerified: submission.photoVerified,
        createdAt: now,
        lastConfirmedAt: now,
        expiresAt: ttl == null ? null : now.add(ttl),
      );
      _snoozedOrVotedReportIds.add(optimistic.id);
      liveReports.value = <TrailReportModel>[
        optimistic,
        for (final r in liveReports.value)
          if (r.id != optimistic.id) r,
      ];
      onQueued();
    }

    liveActionBusy.value = true;
    try {
      if (!online || service == null || !service.isConfigured) {
        await queueReportOptimistically();
        return;
      }
      final created = await service.createReport(
        trailId: targetTrailId,
        category: submission.category,
        note: submission.note,
        lat: pos.lat,
        lon: pos.lon,
        ele: ele,
        alongTrackM: alongTrackM,
        photoJpegBytes: submission.photoJpegBytes,
        photoVerified: submission.photoVerified,
      );
      if (!_isActive()) return;
      _snoozedOrVotedReportIds.add(created.id);
      liveReports.value = <TrailReportModel>[
        created,
        for (final r in liveReports.value)
          if (r.id != created.id) r,
      ];
    } catch (_) {
      await queueReportOptimistically();
    } finally {
      if (_isActive()) liveActionBusy.value = false;
    }
  }

  Future<void> submitReportVote({
    required TrailReportModel report,
    required TrailReportVoteType vote,
    required Future<void> Function() enqueueInOutbox,
    required void Function() onQueued,
  }) async {
    _snoozedOrVotedReportIds.add(report.id);
    if (_pinnedPromptReportId == report.id) {
      _pinnedPromptReportId = null;
    }

    // Optimistic local update (extends expiresAt immediately on confirm!).
    final optimistic = report.applyLocalVote(vote);
    final now = _clock();
    final optimisticList = <TrailReportModel>[];
    for (final r in liveReports.value) {
      if (r.id == report.id) {
        if (optimistic.isVisibleAt(now)) {
          optimisticList.add(optimistic);
        }
      } else {
        optimisticList.add(r);
      }
    }
    liveReports.value = optimisticList;
    nearbyPromptReport.value = null;

    final service = _liveService();
    final online = _isOnline();

    Future<void> queueVote() async {
      await enqueueInOutbox();
      if (!_isActive()) return;
      onQueued();
    }

    liveActionBusy.value = true;
    try {
      if (!online || service == null || !service.isConfigured) {
        await queueVote();
        return;
      }
      final updated = await service.voteReport(reportId: report.id, vote: vote);
      if (!_isActive()) return;
      final syncNow = _clock();
      final synced = <TrailReportModel>[];
      for (final r in liveReports.value) {
        if (r.id == updated.id) {
          if (updated.isVisibleAt(syncNow)) {
            synced.add(updated);
          }
        } else {
          synced.add(r);
        }
      }
      liveReports.value = synced;
    } catch (_) {
      await queueVote();
    } finally {
      if (_isActive()) liveActionBusy.value = false;
    }
  }

  void dispose() {
    groupSession.removeListener(_onGroupSessionChanged);
    _bleBeaconTimer?.cancel();
    _bleBeaconTimer = null;
    disconnectLiveSse();
    groupExpiredCode.dispose();
    watchEtaAt.dispose();
    watchExtendedMinutes.dispose();
    groupSession.dispose();
    selectedGroupMember.dispose();
    activeHikers30m.dispose();
    liveReports.dispose();
    liveEnvHazards.dispose();
    nearbyPromptReport.dispose();
    liveActionBusy.dispose();
  }
}
