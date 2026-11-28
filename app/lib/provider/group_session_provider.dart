import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/util/app_locale.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart'
    show
        deriveBleMemberColor,
        deriveOfflineGroupMemberId,
        generateOfflineGroupCode;
import 'package:hiiko/services/group_session_store.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/navigation/nav_trace.dart';

/// Where the current group is saved. Overridden in tests.
final groupSessionStoreProvider = Provider<GroupSessionStore>(
  (ref) => GroupSessionStore(),
);

/// Clock for expiry checks. Overridden in tests.
final groupSessionClockProvider = Provider<DateTime Function()>(
  (ref) => DateTime.now,
);

/// Retry steps while a restored group waits for the network.
const List<Duration> kGroupRestoreRetryDelays = <Duration>[
  Duration(seconds: 15),
  Duration(seconds: 30),
  Duration(seconds: 60),
  Duration(seconds: 180),
];

/// A new server `expiresAt` is written to disk only when it moved this much.
const Duration kGroupExpirySaveStep = Duration(minutes: 10);

class GlobalGroupSessionController extends Notifier<GroupSessionModel?> {
  final ValueNotifier<GroupSessionModel?> sessionNotifier =
      ValueNotifier<GroupSessionModel?>(null);
  final ValueNotifier<bool> busyNotifier = ValueNotifier<bool>(false);

  /// True while a restored server group could not be confirmed yet.
  final ValueNotifier<bool> waitingForNetworkNotifier = ValueNotifier<bool>(
    false,
  );

  /// The last group the user left (offered as „Intră iar în grupul …”).
  final ValueNotifier<StoredGroupSession?> lastLeftNotifier =
      ValueNotifier<StoredGroupSession?>(null);

  /// Set to a code when a shown group turned out to have ended (404).
  final ValueNotifier<String?> expiredCodeNotifier = ValueNotifier<String?>(
    null,
  );

  String _selfDisplayName = '';
  late GroupSessionStore _store;
  late DateTime Function() _clock;
  StoredGroupSession? _lastSaved;
  StoredGroupSession? _pendingRestore;
  Timer? _retryTimer;
  int _retryCount = 0;
  final Set<String> _expiredCodes = <String>{};
  Future<void> _restoreDone = Future<void>.value();

  /// Completes when the start-up restore finished its first attempt.
  @visibleForTesting
  Future<void> get restoreDone => _restoreDone;

  @override
  GroupSessionModel? build() {
    _store = ref.read(groupSessionStoreProvider);
    _clock = ref.read(groupSessionClockProvider);
    ref.onDispose(() {
      _retryTimer?.cancel();
      sessionNotifier.dispose();
      busyNotifier.dispose();
      waitingForNetworkNotifier.dispose();
      lastLeftNotifier.dispose();
      expiredCodeNotifier.dispose();
    });
    ref.listen<bool>(onlineStatusProvider, (prev, next) {
      if (next && prev == false && _pendingRestore != null) {
        _retryTimer?.cancel();
        unawaited(_attemptRestore());
      }
    });
    _restoreDone = _restoreFromStore();
    return null;
  }

  DateTime _nowUtc() => _clock().toUtc();

  String _defaultDisplayName() {
    return l10nFor(
      resolveAppLocale(ref.read(localeProvider), currentDeviceLocale()),
    ).group_hiker_default;
  }

  String get selfDisplayName =>
      _selfDisplayName.isNotEmpty ? _selfDisplayName : _defaultDisplayName();

  // ---------------------------------------------------------------- restore

  Future<void> _restoreFromStore() async {
    final stored = await _store.load();
    final lastLeft = await _store.loadLastLeft();
    if (!ref.mounted) return;
    final now = _nowUtc();
    if (lastLeft != null) {
      if (now.isBefore(lastLeft.expiresAt)) {
        lastLeftNotifier.value = lastLeft;
      } else {
        unawaited(_store.clearLastLeft());
      }
    }
    if (stored == null) return;
    if (!now.isBefore(stored.expiresAt)) {
      await _store.clear();
      NavTrace.instance.event('group', {
        'action': 'expired',
        'code': stored.code,
      });
      return;
    }
    if (state != null) return;
    _selfDisplayName = stored.displayName;
    _lastSaved = stored;
    if (stored.isOfflineBleGroup) {
      _setState(_sessionFromStored(stored, offline: true), persist: false);
      NavTrace.instance.event('group', {
        'action': 'restore',
        'code': stored.code,
      });
      return;
    }
    _pendingRestore = stored;
    _retryCount = 0;
    await _attemptRestore();
  }

  GroupSessionModel _sessionFromStored(
    StoredGroupSession stored, {
    required bool offline,
  }) {
    return GroupSessionModel(
      code: stored.code,
      trailId: stored.trailId,
      expiresAt: offline ? null : stored.expiresAt,
      selfMemberId: stored.selfMemberId,
      isOfflineBleGroup: offline,
      hasMembersSnapshot: offline,
      members: <GroupMemberModel>[
        GroupMemberModel(
          memberId: stored.selfMemberId,
          displayName: stored.displayName,
          colorHex: deriveBleMemberColor(stored.selfMemberId),
          lat: 0.0,
          lon: 0.0,
          isSelf: true,
          viaBluetooth: offline,
        ),
      ],
    );
  }

  Future<void> _attemptRestore() async {
    final stored = _pendingRestore;
    if (stored == null) return;
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) {
      _enterWaiting(stored);
      return;
    }
    try {
      final fresh = await service.joinGroup(
        code: stored.code,
        displayName: stored.displayName,
      );
      if (!ref.mounted || _pendingRestore?.code != stored.code) return;
      _cancelPendingRestore();
      _setState(
        fresh.copyWith(
          trailId: fresh.trailId ?? stored.trailId,
          isOfflineBleGroup: false,
        ),
        displayName: stored.displayName,
      );
      NavTrace.instance.event('group', {
        'action': 'restore',
        'code': stored.code,
      });
    } catch (e) {
      if (!ref.mounted || _pendingRestore?.code != stored.code) return;
      final kind = classifyGroupError(e);
      if (kind == GroupErrorKind.expired ||
          kind == GroupErrorKind.invalidCode) {
        _cancelPendingRestore();
        _expiredCodes.add(stored.code);
        if (state?.code == stored.code) {
          _setState(null, persist: false);
          expiredCodeNotifier.value = stored.code;
        }
        _lastSaved = null;
        await _store.clear();
        if (lastLeftNotifier.value?.code == stored.code && ref.mounted) {
          lastLeftNotifier.value = null;
          await _store.clearLastLeft();
        }
        NavTrace.instance.event('group', {
          'action': 'expired',
          'code': stored.code,
        });
        return;
      }
      _enterWaiting(stored);
    }
  }

  void _enterWaiting(StoredGroupSession stored) {
    if (state == null) {
      _setState(_sessionFromStored(stored, offline: false), persist: false);
      NavTrace.instance.event('group', {
        'action': 'restore',
        'code': stored.code,
      });
    }
    waitingForNetworkNotifier.value = true;
    final delay =
        kGroupRestoreRetryDelays[math.min(
          _retryCount,
          kGroupRestoreRetryDelays.length - 1,
        )];
    _retryCount++;
    _retryTimer?.cancel();
    _retryTimer = Timer(delay, () => unawaited(_attemptRestore()));
  }

  void _cancelPendingRestore() {
    _pendingRestore = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _retryCount = 0;
    if (ref.mounted) waitingForNetworkNotifier.value = false;
  }

  // ---------------------------------------------------------------- state

  void _setState(
    GroupSessionModel? next, {
    bool persist = true,
    String? displayName,
  }) {
    final prev = state;
    state = next;
    sessionNotifier.value = next;
    if (persist) {
      unawaited(_persist(prev, next, displayName: displayName));
    }
  }

  StoredGroupSession? _toStored(
    GroupSessionModel session, {
    String? displayName,
    required DateTime now,
  }) {
    final last = _lastSaved;
    final expiresAt =
        session.expiresAt?.toUtc() ??
        ((last != null && last.code == session.code)
            ? last.expiresAt
            : now.add(kGroupTtl));
    final rawName = (displayName ?? '').trim().isNotEmpty
        ? displayName!.trim()
        : selfDisplayName;
    final candidate = StoredGroupSession(
      code: session.code,
      selfMemberId: session.selfMemberId,
      trailId: (session.trailId?.isNotEmpty ?? false) ? session.trailId : null,
      isOfflineBleGroup: session.isOfflineBleGroup,
      displayName: rawName,
      expiresAt: expiresAt,
      savedAt: now,
    );
    // Validation lives in fromJson: an invalid session is never saved.
    return StoredGroupSession.fromJson(candidate.toJson());
  }

  Future<void> _persist(
    GroupSessionModel? prev,
    GroupSessionModel? next, {
    String? displayName,
  }) async {
    final now = _nowUtc();
    if (next == null) {
      if (prev == null) return;
      _lastSaved = null;
      await _store.clear();
      if (_expiredCodes.contains(prev.code)) return;
      final left = _toStored(prev, displayName: displayName, now: now);
      if (left == null) return;
      await _store.saveLastLeft(left);
      if (ref.mounted && !_expiredCodes.contains(prev.code)) {
        lastLeftNotifier.value = left;
      }
      return;
    }
    final stored = _toStored(next, displayName: displayName, now: now);
    if (stored == null) return;
    final last = _lastSaved;
    if (last != null &&
        last.code == stored.code &&
        last.selfMemberId == stored.selfMemberId &&
        last.isOfflineBleGroup == stored.isOfflineBleGroup &&
        last.trailId == stored.trailId &&
        last.displayName == stored.displayName &&
        stored.expiresAt.difference(last.expiresAt) < kGroupExpirySaveStep) {
      return;
    }
    _lastSaved = stored;
    await _store.save(stored);
    if (ref.mounted && lastLeftNotifier.value?.code == stored.code) {
      lastLeftNotifier.value = null;
      await _store.clearLastLeft();
    }
  }

  /// Navigation pushes every change of its own copy here.
  void syncExternalSession(GroupSessionModel? session, {String? displayName}) {
    if (identical(state, session) || state == session) return;
    final trimmed = displayName?.trim() ?? '';
    if (trimmed.isNotEmpty) _selfDisplayName = trimmed;
    final pending = _pendingRestore;
    if (pending != null) {
      if (session == null || session.code != pending.code) {
        _cancelPendingRestore();
      } else if (session.hasMembersSnapshot ||
          session.expiresAt != state?.expiresAt) {
        // Navigation's ping reached the server: the group is alive.
        _cancelPendingRestore();
      }
    }
    _setState(session, displayName: trimmed.isNotEmpty ? trimmed : null);
  }

  /// Navigation got 404 twice (ping + rejoin): the group has ended.
  void markGroupExpired(String code) {
    _expiredCodes.add(code);
    if (_pendingRestore?.code == code) _cancelPendingRestore();
    if (lastLeftNotifier.value?.code == code) {
      lastLeftNotifier.value = null;
    }
    unawaited(_store.clearLastLeft());
    if (state?.code == code) {
      _setState(null);
    } else if (_lastSaved?.code == code) {
      _lastSaved = null;
      unawaited(_store.clear());
    }
    NavTrace.instance.event('group', {'action': 'expired', 'code': code});
  }

  /// Code to offer as „Intră iar în grupul …”, or null.
  String? rejoinCodeFor(String? trailId) {
    if (state != null) return null;
    final last = lastLeftNotifier.value;
    if (last == null) return null;
    if (_expiredCodes.contains(last.code)) return null;
    if (!_nowUtc().isBefore(last.expiresAt)) return null;
    final wanted = (trailId != null && trailId.isNotEmpty) ? trailId : null;
    if (last.trailId != null && wanted != null && last.trailId != wanted) {
      return null;
    }
    return last.code;
  }

  // ---------------------------------------------------------------- actions

  Future<GroupSessionModel> _buildOfflineBleGroup({
    required String code,
    required String displayName,
    String? trailId,
  }) async {
    final token = await LiveDeviceTokenStore.getOrCreateToken();
    final normCode = normalizeGroupCodeInput(code);
    final selfId = deriveOfflineGroupMemberId(
      groupCode: normCode,
      deviceToken: token,
    );
    final selfMember = GroupMemberModel(
      memberId: selfId,
      displayName: displayName,
      colorHex: deriveBleMemberColor(selfId),
      lat: 0.0,
      lon: 0.0,
      inNavigation: false,
      isSelf: true,
      viaBluetooth: true,
      updatedAt: DateTime.now().toUtc(),
    );
    return GroupSessionModel(
      code: normCode,
      trailId: trailId,
      selfMemberId: selfId,
      isOfflineBleGroup: true,
      members: <GroupMemberModel>[selfMember],
    );
  }

  /// Creates a server group. Falls back to a Bluetooth-only group ONLY when
  /// the server cannot be reached; any other failure throws
  /// [GroupActionException] so the sheet can say what happened.
  Future<GroupSessionModel?> createGroup(
    String displayName, {
    String? trailId,
  }) async {
    final trimmed = displayName.trim();
    final name = trimmed.isNotEmpty ? trimmed : _defaultDisplayName();
    _selfDisplayName = name;
    final cleanTrailId = (trailId != null && trailId.isNotEmpty)
        ? trailId
        : null;
    busyNotifier.value = true;
    try {
      final service = ref.read(trailLiveServiceProvider);
      final isOnline = ref.read(onlineStatusProvider);
      GroupSessionModel session;
      if (service != null && service.isConfigured && isOnline) {
        try {
          session = await service.createGroup(
            trailId: cleanTrailId,
            displayName: name,
          );
          NavTrace.instance.event('group', {
            'action': 'create',
            'code': session.code,
          });
        } catch (e) {
          if (classifyGroupError(e) != GroupErrorKind.network) {
            throw const GroupActionException(GroupErrorKind.other);
          }
          session = await _buildOfflineBleGroup(
            code: generateOfflineGroupCode(),
            displayName: name,
            trailId: cleanTrailId,
          );
          NavTrace.instance.event('group', {
            'action': 'offline_fallback',
            'code': session.code,
          });
        }
      } else {
        session = await _buildOfflineBleGroup(
          code: generateOfflineGroupCode(),
          displayName: name,
          trailId: cleanTrailId,
        );
        NavTrace.instance.event('group', {
          'action': 'offline_fallback',
          'code': session.code,
        });
      }
      if (!ref.mounted) return session;
      _cancelPendingRestore();
      _setState(session, displayName: name);
      return session;
    } finally {
      if (ref.mounted) busyNotifier.value = false;
    }
  }

  /// Joins [code]. Network error → Bluetooth-only group with the same code.
  /// 404 → [GroupActionException] expired; 400 → invalidCode; else other.
  Future<GroupSessionModel?> joinGroup(String code, String displayName) async {
    final trimmed = displayName.trim();
    final name = trimmed.isNotEmpty ? trimmed : _defaultDisplayName();
    _selfDisplayName = name;
    final normCode = normalizeGroupCodeInput(code);
    busyNotifier.value = true;
    try {
      final service = ref.read(trailLiveServiceProvider);
      final isOnline = ref.read(onlineStatusProvider);
      GroupSessionModel session;
      if (service != null && service.isConfigured && isOnline) {
        try {
          session = await service.joinGroup(code: normCode, displayName: name);
          NavTrace.instance.event('group', {
            'action': 'join',
            'code': normCode,
          });
        } catch (e) {
          final kind = classifyGroupError(e);
          if (kind != GroupErrorKind.network) {
            if (kind == GroupErrorKind.expired) _expiredCodes.add(normCode);
            throw GroupActionException(kind);
          }
          session = await _buildOfflineBleGroup(
            code: normCode,
            displayName: name,
          );
          NavTrace.instance.event('group', {
            'action': 'offline_fallback',
            'code': normCode,
          });
        }
      } else {
        session = await _buildOfflineBleGroup(
          code: normCode,
          displayName: name,
        );
        NavTrace.instance.event('group', {
          'action': 'offline_fallback',
          'code': normCode,
        });
      }
      if (!ref.mounted) return session;
      _expiredCodes.remove(normCode);
      _cancelPendingRestore();
      _setState(session, displayName: name);
      return session;
    } finally {
      if (ref.mounted) busyNotifier.value = false;
    }
  }

  Future<({String token, String url, DateTime? expiresAt})?> createWatchLink(
    String code,
  ) async {
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) return null;
    final result = await service.createWatchLink(code);
    final current = state;
    if (current != null &&
        normalizeGroupCodeInput(current.code) ==
            normalizeGroupCodeInput(code)) {
      _setState(current.copyWith(watchActive: true), persist: false);
    }
    return result;
  }

  Future<void> revokeWatchLink(String code) async {
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) return;
    await service.revokeWatchLink(code);
    final current = state;
    if (current != null &&
        normalizeGroupCodeInput(current.code) ==
            normalizeGroupCodeInput(code)) {
      _setState(current.copyWith(watchActive: false), persist: false);
    }
  }

  Future<void> leaveGroup() async {
    final prev = state;
    _cancelPendingRestore();
    _setState(null);
    if (prev != null)
      NavTrace.instance.event('group', {'action': 'leave', 'code': prev.code});
    if (prev == null || prev.isOfflineBleGroup) return;
    final service = ref.read(trailLiveServiceProvider);
    if (service == null || !service.isConfigured) return;
    try {
      await service.leaveGroup(prev.code);
    } catch (_) {}
  }
}

final globalGroupSessionProvider =
    NotifierProvider<GlobalGroupSessionController, GroupSessionModel?>(
      GlobalGroupSessionController.new,
    );

class PendingGroupJoinCodeNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void setCode(String code) {
    final norm = normalizeGroupCodeInput(code);
    if (kValidGroupCodeRegex.hasMatch(norm)) {
      state = norm;
    }
  }

  String? take() {
    final val = state;
    state = null;
    return val;
  }
}

final pendingGroupJoinCodeProvider =
    NotifierProvider<PendingGroupJoinCodeNotifier, String?>(
      PendingGroupJoinCodeNotifier.new,
    );

Future<void> openGlobalGroupSheet(
  BuildContext context,
  WidgetRef ref, {
  String? trailId,
  String? trailName,
  String? initialJoinCode,
  int initialTab = 0,
}) async {
  final controller = ref.read(globalGroupSessionProvider.notifier);
  controller.sessionNotifier.value = ref.read(globalGroupSessionProvider);

  final currentUser = ref.read(authProvider).value;
  final prefName = currentUser?.preferredUsername.trim() ?? '';
  final initialName = prefName.isNotEmpty
      ? prefName
      : (currentUser?.username.trim() ?? '');
  final rawServer = currentUser?.serverUrl.trim() ?? kDefaultServerUrl;
  final effectiveServer = rawServer.isNotEmpty ? rawServer : kDefaultServerUrl;
  final cleanServer = effectiveServer.endsWith('/')
      ? effectiveServer.substring(0, effectiveServer.length - 1)
      : effectiveServer;
  final shareUrlBase =
      (cleanServer.isNotEmpty && trailId != null && trailId.isNotEmpty)
      ? '$cleanServer/map/trail/$trailId'
      : (cleanServer.isNotEmpty ? '$cleanServer/map' : null);

  final isRo = isRomanianLocale(
    resolveAppLocale(ref.read(localeProvider), currentDeviceLocale()),
  );

  if (!context.mounted) return;
  await showLiveGroupSheet(
    context,
    sessionListenable: controller.sessionNotifier,
    busyListenable: controller.busyNotifier,
    waitingForNetworkListenable: controller.waitingForNetworkNotifier,
    rejoinCode: controller.rejoinCodeFor(trailId),
    isOnline: ref.read(onlineStatusProvider),
    initialDisplayName: initialName,
    shareUrlBase: shareUrlBase,
    initialTrailName: trailName,
    initialJoinCode: initialJoinCode,
    initialTab: initialTab,
    onCreateGroup: (name) => controller.createGroup(name, trailId: trailId),
    onJoinGroup: controller.joinGroup,
    onLeaveGroup: controller.leaveGroup,
    onCreateWatchLink: controller.createWatchLink,
    onRevokeWatchLink: controller.revokeWatchLink,
    isRo: isRo,
  );
}
