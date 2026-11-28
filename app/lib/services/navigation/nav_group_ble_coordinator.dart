import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/group_session_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/group_session_store.dart';
import 'package:hiiko/services/navigation/nav_camera_follow_controller.dart';
import 'package:hiiko/services/navigation/nav_live_sync_controller.dart';
import 'package:hiiko/services/navigation/nav_sos_coordinator.dart';
import 'package:hiiko/services/navigation/nav_sos_responder_coordinator.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart';
import 'package:hiiko/services/navigation/offline_group_upgrade.dart';
import 'package:hiiko/services/power/radio_sync_scheduler.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/sos_relay_flush.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/map/safe_camera.dart';
import 'package:hiiko/util/navigation/cooperative_gps_fusion.dart';
import 'package:maplibre/maplibre.dart' as ml;

class NavGroupBleCoordinator {
  NavGroupBleCoordinator({
    required this._ref,
    required BuildContext Function() contextGetter,
    required this._isMounted,
    required this._trailId,
    required this._isRecording,
    required this._activeTrailId,
    required this._uiVisible,
    required this._ro,
    required this._cachedL10n,
    required this._currentGeoFix,
    required this._lastKnownAltitudeM,
    required this._lastRawSelfFix,
    required this._lastRawHeading,
    required this._lastRawSpeed,
    required this._mapController,
    required this._liveService,
    required this._liveSync,
    required this._trackProgress,
    required this._cameraFollow,
    required this._radioScheduler,
    required this._bleMeshEngine,
    required this._sosOutboxStore,
    required this._relayFlusher,
    required this._sosCoordinator,
  }) : _context = contextGetter;

  final WidgetRef _ref;
  final BuildContext Function() _context;
  final bool Function() _isMounted;
  final String _trailId;
  final bool _isRecording;
  final String Function() _activeTrailId;
  final bool Function() _uiVisible;
  final bool Function() _ro;
  final AppLocalizations? Function() _cachedL10n;
  final ml.Geographic? Function() _currentGeoFix;
  final double? Function() _lastKnownAltitudeM;
  final SelfGpsObservation? Function() _lastRawSelfFix;
  final double? Function() _lastRawHeading;
  final double? Function() _lastRawSpeed;
  final ml.MapController? Function() _mapController;
  final TrailLiveService? Function() _liveService;
  final NavLiveSyncController _liveSync;
  final NavTrackProgressController _trackProgress;
  final NavCameraFollowController _cameraFollow;
  final RadioSyncScheduler Function() _radioScheduler;
  final BleMeshEngine _bleMeshEngine;
  final SosOutboxAndRelayStore _sosOutboxStore;
  final SosRelayFlusher _relayFlusher;
  final NavSosCoordinator _sosCoordinator;

  final List<StreamSubscription<Object?>> _bleSubscriptions =
      <StreamSubscription<Object?>>[];
  VoidCallback? _groupSessionSyncListener;
  bool _sosOutboxFlushInFlight = false;
  bool _blePermissionsRequestedOnce = false;
  String selfGroupDisplayName = 'Drumeț';

  void initListeners(NavSosResponderCoordinator responder) {
    _bleSubscriptions.addAll(<StreamSubscription<Object?>>[
      _bleMeshEngine.onGroupPosReceived.listen(_liveSync.onBleGroupPosReceived),
      _bleMeshEngine.onSosAlertReceived.listen(responder.onBleSosAlertReceived),
      _bleMeshEngine.onSosAckReceived.listen(responder.onBleSosAckReceived),
      _bleMeshEngine.onSosResolvedReceived.listen(
        responder.onBleSosResolvedReceived,
      ),
      // „Vin” / „Du-mă la el” pressed on the full-screen SOS page: run the
      // same rescue flow as the banner's „Vin să ajut”.
      _ref.read(incomingSosBusProvider).actions.listen(
        responder.handleIncomingSosBusAction,
      ),
    ]);
  }

  void initGroupSessionSync() {
    final groupController = _ref.read(globalGroupSessionProvider.notifier);
    void seedGroup(GroupSessionModel seeded) {
      selfGroupDisplayName = groupController.selfDisplayName;
      _liveSync.groupSession.value = seeded;
      configureBleForActiveGroup(seeded);
      _radioScheduler().updateState(hasActiveGroup: true);
      if (!seeded.isOfflineBleGroup) {
        unawaited(
          _radioScheduler().triggerImmediateBurst(reason: 'group_restored'),
        );
      }
    }

    final seededGroup = _ref.read(globalGroupSessionProvider);
    if (seededGroup != null && _liveSync.groupSession.value == null) {
      seedGroup(seededGroup);
    }
    // The saved group (B1) may finish restoring after navigation opened, and a
    // restore retry may find that it ended: follow the provider both ways.
    _ref.listenManual<GroupSessionModel?>(globalGroupSessionProvider, (
      prev,
      next,
    ) {
      if (!_isMounted()) return;
      final cur = _liveSync.groupSession.value;
      if (next != null && cur == null) {
        seedGroup(next);
      } else if (next == null && cur != null && prev?.code == cur.code) {
        _liveSync.groupSession.value = null;
        syncGroupPingTimer();
      }
    });
    _groupSessionSyncListener = () {
      if (!_isMounted()) return;
      groupController.syncExternalSession(
        _liveSync.groupSession.value,
        displayName: selfGroupDisplayName,
      );
    };
    _liveSync.groupSession.addListener(_groupSessionSyncListener!);
    // Ping 404 + rejoin 404 (B2): the group has ended on the server.
    _liveSync.groupExpiredCode.addListener(() {
      final code = _liveSync.groupExpiredCode.value;
      if (!_isMounted() || code == null) return;
      groupController.markGroupExpired(code);
      syncGroupPingTimer();
      final ctx = _context();
      final l10n = AppLocalizations.of(ctx) ?? _cachedL10n();
      if (l10n == null) return;
      ScaffoldMessenger.maybeOf(ctx)
          ?.showSnackBar(SnackBar(content: Text(l10n.group_expired)));
    });
  }

  Future<String> resolveDeviceToken() {
    final service = _liveService();
    if (service != null) {
      return service.getDeviceToken();
    }
    return LiveDeviceTokenStore.getOrCreateToken();
  }

  Future<bool> ensureBlePermissions() async {
    if (!_bleMeshEngine.isSupportedPlatform) return false;
    final alreadyGranted = await _bleMeshEngine.checkPermissions();
    if (alreadyGranted) {
      unawaited(_bleMeshEngine.getState());
      return true;
    }
    if (_blePermissionsRequestedOnce) {
      return false;
    }
    _blePermissionsRequestedOnce = true;
    final granted = await _bleMeshEngine.requestPermissions();
    unawaited(_bleMeshEngine.getState());
    return granted;
  }

  void syncBleRadioMode() {
    if (!_bleMeshEngine.isSupportedPlatform) return;
    final targetMode = _sosCoordinator.myActiveSos.value != null
        ? BleRadioMode.sosEmergencyActive
        : (_liveSync.groupSession.value != null
              ? BleRadioMode.groupMeshNormal
              : BleRadioMode.passiveTrailGuard);
    if (_bleMeshEngine.radioMode != targetMode) {
      unawaited(_bleMeshEngine.setRadioMode(targetMode));
    }
  }

  /// Asks for the Bluetooth permissions and sets the radio mode. The phone's
  /// own alert is restored and advertised by [MySosController] (it republishes
  /// through this screen's radio as soon as it is registered).
  Future<void> initBleAndRestoreSosOutbox() async {
    await _sosOutboxStore.ensureLoaded();
    if (!_isMounted()) return;
    final permitted = await ensureBlePermissions();
    if (!_isMounted()) return;
    if (permitted) {
      syncBleRadioMode();
    }
    unawaited(flushSosOutboxAndRelayQueue());
  }

  List<GroupMemberModel> _mergeGroupMembersWithBle({
    required List<GroupMemberModel> serverMembers,
    required String selfMemberId,
  }) => _liveSync.mergeGroupMembersWithBle(
    serverMembers: serverMembers,
    selfMemberId: selfMemberId,
  );

  void configureBleForActiveGroup(GroupSessionModel? session) {
    if (session == null) {
      _liveSync.clearBleGroupPeers();
      _bleMeshEngine.configureGroupSession(groupCode: null);
      syncBleRadioMode();
      return;
    }
    _bleMeshEngine.configureGroupSession(
      groupCode: session.code,
      selfMemberIdHex: session.selfMemberId,
    );
    unawaited(
      ensureBlePermissions().then((_) {
        if (!_isMounted()) return;
        syncBleRadioMode();
        final fix = _currentGeoFix();
        if (fix != null && _liveSync.groupSession.value?.code == session.code) {
          final nowSec = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
          final pkt = BleGroupPosPacket(
            memberIdHex: session.selfMemberId,
            lat: fix.lat,
            lon: fix.lon,
            eleM: (_lastKnownAltitudeM() ?? 0.0).round(),
            accuracyM: (_lastRawSelfFix()?.accuracy ?? 15.0).round().clamp(
              1,
              255,
            ),
            inNavigation: true,
            headingDeg: _lastRawHeading() ?? _cameraFollow.smoothedHeading,
            speedMps: _lastRawSpeed(),
            displayName: selfGroupDisplayName,
            timestampSec: nowSec,
          );
          unawaited(_bleMeshEngine.publishLocalGroupPosition(pkt));
        }
      }),
    );
  }

  void syncGroupPingTimer() {
    final session = _liveSync.groupSession.value;
    configureBleForActiveGroup(session);
    if (session == null) {
      _liveSync.selectedGroupMember.value = null;
      _trackProgress.clearCoLocatedPeers();
    }
    _radioScheduler().updateState(hasActiveGroup: session != null);
    if (session != null && !session.isOfflineBleGroup) {
      unawaited(
        _radioScheduler().triggerImmediateBurst(reason: 'group_session_changed'),
      );
    }
    final pos = _currentGeoFix();
    if (pos != null && _uiVisible()) {
      _liveSync.connectLiveSse(pos);
    }
  }

  Future<GroupSessionModel> _buildOfflineBleGroupSession({
    required String code,
    required String displayName,
  }) async {
    final token = await resolveDeviceToken();
    final normCode = code.trim().toUpperCase();
    final selfId = deriveOfflineGroupMemberId(
      groupCode: normCode,
      deviceToken: token,
    );
    final fix = _currentGeoFix();
    final selfMember = GroupMemberModel(
      memberId: selfId,
      displayName: displayName,
      colorHex: deriveBleMemberColor(selfId),
      lat: fix?.lat ?? 0.0,
      lon: fix?.lon ?? 0.0,
      ele: _lastKnownAltitudeM() ?? 0.0,
      accuracy: _lastRawSelfFix()?.accuracy ?? 15.0,
      alongTrackM: _trackProgress.lastMatchedAlongTrackM,
      inNavigation: true,
      isSelf: true,
      viaBluetooth: true,
      updatedAt: DateTime.now().toUtc(),
    );
    return GroupSessionModel(
      code: normCode,
      trailId: _isRecording || _trailId.isEmpty ? null : _trailId,
      selfMemberId: selfId,
      isOfflineBleGroup: true,
      members: <GroupMemberModel>[selfMember],
    );
  }

  Future<GroupSessionModel?> handleCreateGroup(String displayName) async {
    selfGroupDisplayName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : ((AppLocalizations.of(_context()) ?? _cachedL10n())
                  ?.group_hiker_default ??
              'Drumeț');
    final service = _liveService();
    GroupSessionModel session;
    if (service != null &&
        service.isConfigured &&
        _ref.read(onlineStatusProvider)) {
      try {
        session = await service.createGroup(
          trailId: _isRecording || _trailId.isEmpty ? null : _trailId,
          displayName: selfGroupDisplayName,
        );
      } catch (e) {
        if (classifyGroupError(e) != GroupErrorKind.network) {
          throw const GroupActionException(GroupErrorKind.other);
        }
        session = await _buildOfflineBleGroupSession(
          code: generateOfflineGroupCode8(),
          displayName: selfGroupDisplayName,
        );
      }
    } else {
      session = await _buildOfflineBleGroupSession(
        code: generateOfflineGroupCode8(),
        displayName: selfGroupDisplayName,
      );
    }
    if (!_isMounted()) return session;
    _liveSync.clearBleGroupPeers();
    _liveSync.groupSession.value = session;
    syncGroupPingTimer();
    return session;
  }

  Future<GroupSessionModel?> handleJoinGroup(
    String code,
    String displayName,
  ) async {
    selfGroupDisplayName = displayName.trim().isNotEmpty
        ? displayName.trim()
        : ((AppLocalizations.of(_context()) ?? _cachedL10n())
                  ?.group_hiker_default ??
              'Drumeț');
    final normCode = code.trim().toUpperCase();
    final service = _liveService();
    GroupSessionModel session;
    if (service != null &&
        service.isConfigured &&
        _ref.read(onlineStatusProvider)) {
      try {
        session = await service.joinGroup(
          code: normCode,
          displayName: selfGroupDisplayName,
        );
      } catch (e) {
        // Bluetooth-only ONLY when the server cannot be reached; a 404 means
        // the code has no group (ended or never existed on the server).
        final kind = classifyGroupError(e);
        if (kind != GroupErrorKind.network) throw GroupActionException(kind);
        session = await _buildOfflineBleGroupSession(
          code: normCode,
          displayName: selfGroupDisplayName,
        );
      }
    } else {
      session = await _buildOfflineBleGroupSession(
        code: normCode,
        displayName: selfGroupDisplayName,
      );
    }
    if (!_isMounted()) return session;
    _liveSync.clearBleGroupPeers();
    _liveSync.groupSession.value = session;
    syncGroupPingTimer();
    return session;
  }

  Future<void> handleLeaveGroup() async {
    final session = _liveSync.groupSession.value;
    if (session != null && _bleMeshEngine.isSupportedPlatform) {
      final fix = _currentGeoFix();
      if (fix != null) {
        final leavePkt = BleGroupPosPacket(
          memberIdHex: session.selfMemberId,
          lat: fix.lat,
          lon: fix.lon,
          memberLeft: true,
          displayName: selfGroupDisplayName,
          timestampSec: DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
        );
        await _bleMeshEngine.publishLocalGroupPosition(leavePkt);
      }
    }
    _liveSync.resetWatchEta();
    _liveSync.groupSession.value = null;
    syncGroupPingTimer();
    final service = _liveService();
    if (session == null ||
        session.isOfflineBleGroup ||
        service == null ||
        !service.isConfigured) {
      return;
    }
    try {
      await service.leaveGroup(session.code);
    } catch (_) {}
  }

  void onGroupMemberTapped(GroupMemberModel member) {
    _liveSync.selectedGroupMember.value =
        _liveSync.selectedGroupMember.value?.memberId == member.memberId
        ? null
        : member;
    unawaited(
      _mapController()?.safeAnimateCamera(
        center: ml.Geographic(lat: member.lat, lon: member.lon),
        nativeDuration: const Duration(milliseconds: 300),
        tag: 'nav_group_member',
      ),
    );
  }

  Future<void> openLiveGroupSheet(BuildContext context) async {
    unawaited(_bleMeshEngine.getState());
    final currentUser = _ref.read(authProvider).value;
    final prefName = currentUser?.preferredUsername.trim() ?? '';
    final initialName = prefName.isNotEmpty
        ? prefName
        : (currentUser?.username.trim() ?? '');
    final rawServer = currentUser?.serverUrl.trim() ?? kDefaultServerUrl;
    final effectiveServer = rawServer.isNotEmpty
        ? rawServer
        : kDefaultServerUrl;
    final cleanServer = effectiveServer.endsWith('/')
        ? effectiveServer.substring(0, effectiveServer.length - 1)
        : effectiveServer;
    final activeId = _activeTrailId();
    final shareUrlBase =
        (cleanServer.isNotEmpty && !_isRecording && activeId.isNotEmpty)
        ? '$cleanServer/trail/$activeId'
        : null;

    if (!context.mounted) return;
    await showLiveGroupSheet(
      context,
      sessionListenable: _liveSync.groupSession,
      busyListenable: _liveSync.liveActionBusy,
      waitingForNetworkListenable: _ref
          .read(globalGroupSessionProvider.notifier)
          .waitingForNetworkNotifier,
      rejoinCode: _ref
          .read(globalGroupSessionProvider.notifier)
          .rejoinCodeFor(_isRecording ? null : _trailId),
      bleAdapterOnListenable: _bleMeshEngine.isSupportedPlatform
          ? _bleMeshEngine.adapterOnListenable
          : null,
      isOnline: _ref.read(onlineStatusProvider),
      initialDisplayName: initialName,
      userAlongTrackM: _trackProgress.lastMatchedAlongTrackM,
      userPosition: _currentGeoFix(),
      shareUrlBase: shareUrlBase,
      watchExtendedMinutesListenable: _liveSync.watchExtendedMinutes,
      onRevokeWatchLink: (code) async {
        final service = _liveService();
        if (service != null) {
          await service.revokeWatchLink(code);
        }
        _liveSync.resetWatchEta();
      },
      onExtendWatchEta30m: (_) async {
        final eta = _trackProgress.etaListenable.value;
        final baselineEta = eta == null
            ? null
            : DateTime.now().toUtc().add(eta.remainingDuration);
        _liveSync.extendWatchEtaBy30m(baselineEta: baselineEta);
      },
      onCreateGroup: handleCreateGroup,
      onJoinGroup: handleJoinGroup,
      onLeaveGroup: handleLeaveGroup,
      onFocusMember: (member) {
        _liveSync.selectedGroupMember.value = member;
        _cameraFollow.onPanStart();
        unawaited(
          _mapController()?.safeAnimateCamera(
            center: ml.Geographic(lat: member.lat, lon: member.lon),
            nativeDuration: const Duration(milliseconds: 300),
            tag: 'nav_group_focus',
          ),
        );
      },
      isRo: _ro(),
    );
  }

  Future<void> flushSosOutboxAndRelayQueue() async {
    if (_sosOutboxFlushInFlight || !_isMounted()) return;
    final service = _liveService();
    if (service == null || !service.isConfigured) return;

    _sosOutboxFlushInFlight = true;
    try {
      await _sosOutboxStore.ensureLoaded();
      if (!_isMounted()) return;

      // The phone's own SOS (create / resolve / retry) belongs to
      // [MySosController]; this flush only handles other hikers' relayed alerts.

      // 2. Store-and-Forward Mule flush: upload relayed BLE SOS packets to
      // `/live/sos/relay`. Refused entries are dropped, 429 backs off, network
      // errors keep the entry (see [SosRelayFlusher]).
      await _relayFlusher.flush(
        store: _sosOutboxStore,
        service: service,
        shouldStop: () => !_isMounted(),
        onUploaded: (item, relayedSos) async {
          if (!_isMounted()) return;
          if (relayedSos == null) return;
          // Upgrade BLE-only nearby alert ID to server ID in place.
          _sosCoordinator.nearbySosAlerts.value = <SosAlertModel>[
            for (final s in _sosCoordinator.nearbySosAlerts.value)
              if (s.clientSosId == item.clientSosId)
                _sosCoordinator.mergeNearbySos(s, relayedSos)
              else
                s,
          ];

          // Emit PKT_SOS_ACK(uploadedToServer: true) back over BLE so an
          // offline victim nearby learns their alert reached the server!
          if (_bleMeshEngine.isSupportedPlatform) {
            try {
              final token = await resolveDeviceToken();
              if (!_isMounted()) return;
              final respIdHex = deriveBleResponderIdHex(
                clientSosId: item.clientSosId,
                responderDeviceToken: token,
              );
              final fix = _currentGeoFix();
              final distM = fix != null
                  ? ml.SphericalGreatCircle(fix)
                        .distanceTo(ml.Geographic(lat: item.lat, lon: item.lon))
                  : null;
              final ack = BleSosAckPacket(
                clientSosId: item.clientSosId,
                responderIdHex: respIdHex,
                distM: (distM != null && distM.isFinite) ? distM.round() : null,
                uploadedToServer: true,
                ackEpochSec:
                    DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000,
              );
              unawaited(_bleMeshEngine.publishLocalSosAck(ack));
            } catch (_) {}
          }
        },
      );
      if (!_isMounted()) return;

      // 3. Flush pending offline responder action once serverSosId is known.
      final pendingResp = _sosOutboxStore.pendingResponderAction;
      final respServerId = pendingResp?.serverSosId;
      if (pendingResp != null &&
          respServerId != null &&
          respServerId.isNotEmpty) {
        try {
          await service.respondToSos(
            sosId: respServerId,
            status: pendingResp.status,
            lat: pendingResp.lat,
            lon: pendingResp.lon,
            ele: pendingResp.ele,
            distanceM: pendingResp.distanceM,
            etaSec: pendingResp.etaSec,
          );
          await _sosOutboxStore.clearPendingResponderAction();
        } catch (_) {}
      }

      // 4. Upgrade offline-created BLE group to hybrid Server + BLE using `preferredCode`.
      final curGroup = _liveSync.groupSession.value;
      if (curGroup != null && curGroup.isOfflineBleGroup) {
        try {
          // First member creates the server group with the offline code; the
          // others get 409 code_taken and join it (see upgradeOfflineGroup).
          final upgraded = await upgradeOfflineGroup(
            service,
            code: curGroup.code,
            displayName: selfGroupDisplayName,
            trailId: curGroup.trailId,
          );
          if (_isMounted() && _liveSync.groupSession.value?.code == curGroup.code) {
            final nextSelfId = upgraded.selfMemberId.isNotEmpty
                ? upgraded.selfMemberId
                : curGroup.selfMemberId;
            final mergedSession = upgraded.copyWith(
              isOfflineBleGroup: false,
              selfMemberId: nextSelfId,
              members: _mergeGroupMembersWithBle(
                serverMembers: upgraded.members,
                selfMemberId: nextSelfId,
              ),
            );
            _liveSync.groupSession.value = mergedSession;
            _bleMeshEngine.configureGroupSession(
              groupCode: mergedSession.code,
              selfMemberIdHex: mergedSession.selfMemberId,
            );
            final fix = _currentGeoFix();
            if (fix != null && _uiVisible()) {
              _liveSync.connectLiveSse(fix);
            }
          }
        } catch (e) {
          debugPrint('NavigationScreen: offline group upgrade failed — $e');
        }
      }
    } finally {
      _sosOutboxFlushInFlight = false;
    }
  }

  void dispose() {
    for (final s in _bleSubscriptions) {
      s.cancel();
    }
    _bleSubscriptions.clear();
    // Leaving navigation must not silence an alert: the one shared engine stays
    // alive and keeps the SOS advert; navigation only lets go of its own hold
    // on the radio (it stays on while the SOS or the cancel still hold it).
    _bleMeshEngine.configureGroupSession(groupCode: null);
    unawaited(_bleMeshEngine.releaseFeature(BleRadioFeature.navigationMesh));
    if (_groupSessionSyncListener != null) {
      _liveSync.groupSession.removeListener(_groupSessionSyncListener!);
      _groupSessionSyncListener = null;
    }
  }
}
