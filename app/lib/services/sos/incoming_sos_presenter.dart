import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/actions/open_external_directions.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/routes/incoming_sos_screen.dart' show IncomingSosScreen;
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/nav_alert_notification_service.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/emergency/phone_dialer.dart';

typedef SosDirectionsOpener = Future<void> Function(
  BuildContext context,
  double lat,
  double lon,
);

final incomingSosDirectionsProvider = Provider<SosDirectionsOpener>(
  (ref) =>
      (context, lat, lon) => openExternalDirections(context, lat, lon),
);

final incomingSosDialerProvider =
    Provider<Future<bool> Function(String number)>((ref) => dialPhone);

final incomingSosLastPositionProvider =
    Provider<Future<DevicePosition?> Function()>(
      (ref) => lastKnownDevicePosition,
    );

final sosNotificationCancellerProvider =
    Provider<Future<void> Function(String key)>(
      (ref) => SosLocalNotificationHelper().cancelForKey,
    );

enum IncomingSosRespondResult { sent, sentViaBle, failed }

typedef SosRespondSender = Future<void> Function({
  required String sosId,
  required double lat,
  required double lon,
});

/// „Vin” when no navigation runs: sends the Bluetooth ack (so offline BLE SOS
/// works too) and tells the server when online with a GPS fix.
class IncomingSosResponder {
  const IncomingSosResponder({
    required this.sender,
    required this.isOnline,
    required this.position,
    this.bleAckPublisher,
    this.deviceToken,
    this.queuePendingAction,
    this.nowEpochSec,
  });

  final SosRespondSender? Function() sender;
  final bool Function() isOnline;
  final Future<DevicePosition?> Function() position;
  final Future<bool> Function(BleSosAckPacket ack)? bleAckPublisher;
  final Future<String> Function()? deviceToken;
  final Future<void> Function(PendingResponderAction action)? queuePendingAction;
  final int Function()? nowEpochSec;

  static final RegExp _cidPattern = RegExp(r'^[0-9a-f]{16}$');

  static String? _clientSosIdOf(IncomingSos sos) {
    if (!sos.id.startsWith('csos:')) return null;
    final cid = sos.id.substring(5).trim().toLowerCase();
    return _cidPattern.hasMatch(cid) ? cid : null;
  }

  Future<IncomingSosRespondResult> respondComing(IncomingSos sos) async {
    final key = sos.respondKey;
    final cid = _clientSosIdOf(sos);
    final pos = await position();
    final nowSec =
        nowEpochSec?.call() ??
        (DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000);

    var bleSent = false;
    final publishBle = bleAckPublisher;
    if (cid != null && publishBle != null) {
      try {
        final token = await (deviceToken?.call() ??
            LiveDeviceTokenStore.getOrCreateToken());
        final respIdHex = deriveBleResponderIdHex(
          clientSosId: cid,
          responderDeviceToken: token,
        );
        final distM = (pos != null && sos.hasValidPosition)
            ? sosDistanceMeters(pos.lat, pos.lon, sos.lat, sos.lon)?.round()
            : null;
        final ack = BleSosAckPacket(
          clientSosId: cid,
          responderIdHex: respIdHex,
          distM: distM,
          comingToHelp: true,
          ackEpochSec: nowSec,
        );
        bleSent = await publishBle(ack);
        if (pos != null && queuePendingAction != null) {
          await queuePendingAction!(
            PendingResponderAction(
              clientSosId: cid,
              serverSosId: sos.source == IncomingSosSource.ble ? null : key,
              status: 'coming',
              lat: pos.lat,
              lon: pos.lon,
              distanceM: distM?.toDouble(),
              createdEpochSec: nowSec,
            ),
          );
        }
      } catch (e) {
        debugPrint('IncomingSosResponder: BLE ack failed — $e');
      }
    }

    final send = sender();
    if (key != null && send != null && isOnline() && pos != null) {
      try {
        await send(sosId: key, lat: pos.lat, lon: pos.lon);
        return IncomingSosRespondResult.sent;
      } catch (e) {
        debugPrint('IncomingSosResponder: respond failed — $e');
      }
    }
    if (bleSent) return IncomingSosRespondResult.sentViaBle;
    return IncomingSosRespondResult.failed;
  }
}

final incomingSosResponderProvider = Provider<IncomingSosResponder>((ref) {
  final position = ref.watch(incomingSosLastPositionProvider);
  final engine = ref.watch(bleMeshEngineProvider);
  final outbox = ref.watch(sosOutboxProvider);
  return IncomingSosResponder(
    sender: () {
      final service = ref.read(trailLiveServiceProvider);
      if (service == null || !service.isConfigured) return null;
      return ({required sosId, required lat, required lon}) async {
        await service.respondToSos(
          sosId: sosId,
          status: 'coming',
          lat: lat,
          lon: lon,
        );
      };
    },
    isOnline: () => ref.read(onlineStatusProvider),
    position: position,
    deviceToken: () {
      final service = ref.read(trailLiveServiceProvider);
      return service != null
          ? service.getDeviceToken()
          : LiveDeviceTokenStore.getOrCreateToken();
    },
    bleAckPublisher: (ack) async {
      if (!engine.isSupportedPlatform) return false;
      var granted = await engine.checkPermissions();
      if (!granted) {
        granted = await engine.requestPermissions();
      }
      if (!granted) return false;
      await engine.publishLocalSosAck(ack);
      return true;
    },
    queuePendingAction: (action) => outbox.setPendingResponderAction(action),
  );
});

/// Puts the SOS page on screen: from the bus while the app is in front, on
/// resume, and from notification taps / actions / a cold start.
class IncomingSosPresenter {
  IncomingSosPresenter({
    required this._bus,
    required this._router,
    Stream<NotificationResponse>? notificationResponses,
    Future<NotificationAppLaunchDetails?> Function()? launchDetails,
    Future<void> Function(String key)? cancelNotification,
    Duration coldStartHoldTimeout = const Duration(seconds: 20),
  }) : _responses =
           notificationResponses ?? NavAlertNotificationService.sosResponses,
       _launchDetails =
           launchDetails ??
           FlutterLocalNotificationsPlugin().getNotificationAppLaunchDetails,
       _cancel =
           cancelNotification ?? SosLocalNotificationHelper().cancelForKey,
       _holdTimeout = coldStartHoldTimeout;

  final IncomingSosBus _bus;
  final GoRouter Function() _router;
  final Stream<NotificationResponse> _responses;
  final Future<NotificationAppLaunchDetails?> Function() _launchDetails;
  final Future<void> Function(String key) _cancel;
  final Duration _holdTimeout;

  final Set<String> _showing = <String>{};
  final Map<String, bool> _pending = <String, bool>{};

  @visibleForTesting
  Set<String> get showingIdsForTest => Set<String>.unmodifiable(_showing);
  StreamSubscription<IncomingSos>? _eventSub;
  StreamSubscription<NotificationResponse>? _responseSub;
  VoidCallback? _splashWaiter;
  GoRouter? _waiterRouter;
  bool _held = false;
  Timer? _holdTimer;

  void attach({AppLifecycleState? initialState}) {
    _bus.presentsInApp =
        initialState == null || initialState == AppLifecycleState.resumed;
    _eventSub = _bus.events.listen((sos) {
      if (_bus.presentsInApp) present(sos);
    });
    _responseSub = _responses.listen(handleResponse);
    unawaited(_checkLaunch());
  }

  Future<void> _checkLaunch() async {
    try {
      final details = await _launchDetails();
      final response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp == true && response != null) {
        handleResponse(response);
      }
    } catch (e) {
      debugPrint('IncomingSosPresenter: launch details failed — $e');
    }
  }

  void onLifecycle(AppLifecycleState state) {
    _bus.presentsInApp = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      final current = _bus.current;
      if (current != null) present(current);
    }
  }

  void handleResponse(NotificationResponse response) {
    final sos = IncomingSos.tryParsePayload(response.payload);
    if (sos == null) return;
    if (response.actionId == SosLocalNotificationHelper.seenActionId) {
      _pending.remove(sos.id);
      _bus.restore(sos);
      _bus.dismiss(sos.id);
      unawaited(_cancel(sos.id));
      return;
    }
    _bus.restore(sos);
    present(
      sos,
      navigate: response.actionId == SosLocalNotificationHelper.goActionId,
    );
  }

  /// Holds every push until [releaseColdStart] (or the timeout): a saved
  /// hike is being reopened and must not land on top of the SOS page.
  void holdColdStart() {
    _held = true;
    _holdTimer?.cancel();
    _holdTimer = Timer(_holdTimeout, releaseColdStart);
  }

  void releaseColdStart() {
    _holdTimer?.cancel();
    _holdTimer = null;
    if (!_held) return;
    _held = false;
    _flushPending();
  }

  void present(IncomingSos sos, {bool navigate = false}) {
    if (_showing.contains(sos.id)) return;
    final router = _router();
    if (_held || _isOnSplash(router)) {
      _pending[sos.id] = (_pending[sos.id] ?? false) || navigate;
      if (!_held) _waitForSplash(router);
      return;
    }
    _showing.add(sos.id);
    unawaited(
      router
          .push<void>(IncomingSosScreen.location(sos.id, navigate: navigate))
          .whenComplete(() => _showing.remove(sos.id)),
    );
  }

  bool _isOnSplash(GoRouter router) {
    final path = router.routerDelegate.currentConfiguration.uri.path;
    return path.isEmpty || path == '/';
  }

  void _waitForSplash(GoRouter router) {
    if (_splashWaiter != null) return;
    void check() {
      if (_isOnSplash(router)) return;
      _detachSplashWaiter();
      WidgetsBinding.instance.addPostFrameCallback((_) => _flushPending());
    }

    _splashWaiter = check;
    _waiterRouter = router;
    router.routerDelegate.addListener(check);
  }

  void _detachSplashWaiter() {
    final waiter = _splashWaiter;
    if (waiter != null) _waiterRouter?.routerDelegate.removeListener(waiter);
    _splashWaiter = null;
    _waiterRouter = null;
  }

  void _flushPending() {
    final pending = Map<String, bool>.of(_pending);
    _pending.clear();
    for (final entry in pending.entries) {
      final sos = _bus.byId(entry.key);
      if (sos != null) present(sos, navigate: entry.value);
    }
  }

  void dispose() {
    _holdTimer?.cancel();
    _detachSplashWaiter();
    unawaited(_eventSub?.cancel());
    unawaited(_responseSub?.cancel());
    _bus.presentsInApp = false;
  }
}
