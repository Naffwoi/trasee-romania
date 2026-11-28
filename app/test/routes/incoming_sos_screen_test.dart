import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/routes/incoming_sos_screen.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';

const _id = 'csos:0123456789abcdef';

const _ana = IncomingSos(
  id: _id,
  name: 'Ana',
  lat: 45.48395,
  lon: 25.59129,
  source: IncomingSosSource.server,
  reason: 'injury',
  distanceM: 1250,
  message: 'glezna',
);

class _FakeAlarm implements SosAlarm {
  final List<String> calls = <String>[];
  @override
  Future<void> start() async => calls.add('start');
  @override
  Future<void> stop() async => calls.add('stop');
  @override
  Future<void> setLockScreen(bool show) async => calls.add('lock:$show');
  @override
  Future<void> requestDismissKeyguard() async => calls.add('unlock');
  @override
  Future<bool> canUseFullScreenIntent() async => true;
}

class _Harness {
  _Harness({
    IncomingSosRespondResult respondResult = IncomingSosRespondResult.sent,
    this.responder,
  }) : _respondResult = respondResult;

  final IncomingSosRespondResult _respondResult;
  final IncomingSosResponder? responder;
  final bus = IncomingSosBus();
  final alarm = _FakeAlarm();
  final cancelled = <String>[];
  final directions = <(double, double)>[];
  final dialed = <String>[];
  final responded = <String>[];
  final responses = StreamController<NotificationResponse>.broadcast();
  late final GoRouter router;
  late final IncomingSosPresenter presenter;

  Future<void> pump(WidgetTester tester, {String initial = '/map'}) async {
    router = GoRouter(
      initialLocation: initial,
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('splash')),
        GoRoute(
          path: '/map',
          builder: (_, _) => const Scaffold(body: Text('map tab')),
        ),
        GoRoute(
          path: IncomingSosScreen.routePath,
          builder: buildIncomingSosRoute,
        ),
      ],
    );
    presenter = IncomingSosPresenter(
      bus: bus,
      router: () => router,
      notificationResponses: responses.stream,
      launchDetails: () async => null,
      cancelNotification: (key) async => cancelled.add(key),
    )..attach(initialState: AppLifecycleState.resumed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          incomingSosBusProvider.overrideWithValue(bus),
          sosAlarmProvider.overrideWithValue(alarm),
          sosNotificationCancellerProvider.overrideWithValue(
            (key) async => cancelled.add(key),
          ),
          incomingSosLastPositionProvider.overrideWithValue(() async => null),
          incomingSosDirectionsProvider.overrideWithValue(
            (context, lat, lon) async => directions.add((lat, lon)),
          ),
          incomingSosDialerProvider.overrideWithValue((number) async {
            dialed.add(number);
            return true;
          }),
          incomingSosResponderProvider.overrideWithValue(
            responder ??
                IncomingSosResponder(
                  sender: () =>
                      ({required sosId, required lat, required lon}) async {
                        responded.add(sosId);
                        if (_respondResult == IncomingSosRespondResult.failed) {
                          throw StateError('offline');
                        }
                      },
                  isOnline: () => true,
                  position: () async => (lat: 45.47, lon: 25.58),
                ),
          ),
        ],
        child: MaterialApp.router(
          routerConfig: router,
          locale: const Locale('ro'),
          supportedLocales: AppLocalizations.supportedLocales,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tearDown(WidgetTester tester) async {
    presenter.dispose();
    await responses.close();
    await tester.pumpWidget(const SizedBox());
  }
}

void main() {
  testWidgets('an SOS on the bus opens the page from the map tab', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    expect(find.text('map tab'), findsOneWidget);

    h.bus.add(_ana);
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsOneWidget);
    expect(find.text('Ana are nevoie de ajutor'), findsOneWidget);
    expect(find.text('M-am accidentat'), findsOneWidget);
    expect(find.text('„glezna”'), findsOneWidget);
    expect(find.text('La 1,3 km de tine'), findsOneWidget);
    expect(find.text('45.48395, 25.59129'), findsOneWidget);
    expect(h.alarm.calls, containsAllInOrder(<String>['lock:true', 'start']));
    expect(h.cancelled, [_id]);
    await h.tearDown(tester);
  });

  testWidgets('„Am văzut” stops the alarm and closes the page', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-seen')));
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsNothing);
    expect(find.text('map tab'), findsOneWidget);
    expect(h.alarm.calls, containsAll(<String>['stop', 'lock:false']));
    expect(h.bus.current, isNull);
    await h.tearDown(tester);
  });

  testWidgets('the alarm stops by itself after 2 minutes, the page stays', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();
    expect(h.alarm.calls.where((c) => c == 'stop'), isEmpty);

    await tester.pump(IncomingSosScreen.alarmMaxDuration);

    expect(h.alarm.calls.where((c) => c == 'stop'), hasLength(1));
    expect(find.byType(IncomingSosScreen), findsOneWidget);
    await h.tearDown(tester);
  });

  testWidgets(
    'no page while the app is in the background, it opens on resume',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.presenter.onLifecycle(AppLifecycleState.paused);
      expect(h.bus.presentsInApp, isFalse);

      h.bus.add(_ana);
      await tester.pumpAndSettle();
      expect(find.byType(IncomingSosScreen), findsNothing);

      h.presenter.onLifecycle(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(find.byType(IncomingSosScreen), findsOneWidget);
      await h.tearDown(tester);
    },
  );

  testWidgets('„Vin” with navigation running hands the action to navigation', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    final requests = <IncomingSosActionRequest>[];
    final sub = h.bus.actions.listen(requests.add);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
    await tester.pumpAndSettle();

    expect(requests.single.kind, IncomingSosActionKind.coming);
    expect(requests.single.id, _id);
    expect(h.responded, isEmpty);
    expect(find.byType(IncomingSosScreen), findsNothing);
    unawaited(sub.cancel());
    await h.tearDown(tester);
  });

  testWidgets('„Vin” without navigation tells the server and closes', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
    await tester.pumpAndSettle();

    expect(h.responded, ['0123456789abcdef']);
    expect(find.byType(IncomingSosScreen), findsNothing);
    expect(find.text('I-am spus că vii'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await h.tearDown(tester);
  });

  testWidgets('„Vin” that cannot be sent keeps the page with a message', (
    tester,
  ) async {
    final h = _Harness(respondResult: IncomingSosRespondResult.failed);
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsOneWidget);
    expect(
      find.text('Nu am putut trimite. Încearcă iar când ai semnal.'),
      findsOneWidget,
    );
    await h.tearDown(tester);
  });

  testWidgets(
    '„Du-mă la el” without navigation opens directions, also offline',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.bus.add(_ana);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('incoming-sos-navigate')));
      await tester.pumpAndSettle();

      expect(h.directions, [(45.48395, 25.59129)]);
      expect(h.alarm.calls, contains('unlock'));
      expect(find.byType(IncomingSosScreen), findsNothing);
      await h.tearDown(tester);
    },
  );

  testWidgets('an alert resolved while open stops the alarm and says so', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    h.bus.add(_ana);
    await tester.pumpAndSettle();

    h.bus.resolve(_id);
    await tester.pumpAndSettle();

    expect(find.text('Ana nu mai are nevoie de ajutor'), findsOneWidget);
    expect(find.byKey(const ValueKey('incoming-sos-coming')), findsNothing);
    expect(find.byKey(const ValueKey('incoming-sos-navigate')), findsNothing);
    expect(h.alarm.calls, contains('stop'));
    await h.tearDown(tester);
  });

  testWidgets('notification „Am văzut” dismisses without opening the page', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    h.presenter.handleResponse(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: 'sos_seen',
        payload: _ana.toPayload(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(IncomingSosScreen), findsNothing);
    expect(h.bus.current, isNull);
    expect(h.cancelled, [_id]);
    await h.tearDown(tester);
  });

  testWidgets(
    'notification „Am văzut” closes an already-open page for the same id and stops the alarm',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.bus.restore(_ana);
      h.presenter.present(_ana);
      await tester.pumpAndSettle();

      expect(find.byType(IncomingSosScreen), findsOneWidget);
      expect(h.alarm.calls, contains('start'));
      expect(h.presenter.showingIdsForTest, {_id});

      h.presenter.handleResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: 'sos_seen',
          payload: _ana.toPayload(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(IncomingSosScreen), findsNothing);
      expect(find.text('map tab'), findsOneWidget);
      expect(h.alarm.calls, containsAll(<String>['stop', 'lock:false']));
      expect(h.presenter.showingIdsForTest, isEmpty);
      expect(h.bus.current, isNull);
      expect(h.cancelled, contains(_id));
      await h.tearDown(tester);
    },
  );

  testWidgets(
    'iOS resume race: onLifecycle(resumed) opens page, immediate „Am văzut” closes it',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.presenter.onLifecycle(AppLifecycleState.paused);
      h.bus.add(_ana);
      await tester.pumpAndSettle();
      expect(find.byType(IncomingSosScreen), findsNothing);

      h.presenter.onLifecycle(AppLifecycleState.resumed);
      h.presenter.handleResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: 'sos_seen',
          payload: _ana.toPayload(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(IncomingSosScreen), findsNothing);
      expect(find.text('map tab'), findsOneWidget);
      expect(h.presenter.showingIdsForTest, isEmpty);
      expect(h.bus.current, isNull);
      await h.tearDown(tester);
    },
  );

  testWidgets(
    'notification „Am văzut” for a different id leaves the open SOS page alone',
    (tester) async {
      const other = IncomingSos(
        id: 'csos:fedcba9876543210',
        name: 'Mihai',
        lat: 45.49,
        lon: 25.58,
        source: IncomingSosSource.server,
      );
      final h = _Harness();
      await h.pump(tester);
      h.bus.add(_ana);
      await tester.pumpAndSettle();

      h.presenter.handleResponse(
        NotificationResponse(
          notificationResponseType:
              NotificationResponseType.selectedNotificationAction,
          actionId: 'sos_seen',
          payload: other.toPayload(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(IncomingSosScreen), findsOneWidget);
      expect(h.alarm.calls.where((c) => c == 'stop'), isEmpty);
      expect(h.presenter.showingIdsForTest, {_id});
      await h.tearDown(tester);
    },
  );

  testWidgets('notification „Du-mă la el” opens the page and the directions', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester);
    h.responses.add(
      NotificationResponse(
        notificationResponseType:
            NotificationResponseType.selectedNotificationAction,
        actionId: 'sos_go',
        payload: _ana.toPayload(),
      ),
    );
    await tester.pumpAndSettle();

    expect(h.directions, [(45.48395, 25.59129)]);
    await h.tearDown(tester);
  });

  testWidgets(
    'S0-3: incoming SOS screen shows Sună 112 button and triggers dialer',
    (tester) async {
      final h = _Harness();
      await h.pump(tester);
      h.bus.add(_ana);
      await tester.pumpAndSettle();

      final callBtn = find.byKey(const ValueKey('incoming-sos-call-112'));
      expect(callBtn, findsOneWidget);
      expect(find.text('Sună 112'), findsOneWidget);

      await tester.ensureVisible(callBtn);
      await tester.tap(callBtn);
      await tester.pump();
      expect(h.dialed, ['112']);
      // Calling 112 does not close the page or claim anything was sent.
      expect(find.byType(IncomingSosScreen), findsOneWidget);
      await h.tearDown(tester);
    },
  );

  testWidgets(
    'S0-3: „Vin” offline over Bluetooth sends BLE ack and closes with confirmation',
    (tester) async {
      final bleAcks = <String>[];
      final h = _Harness(
        responder: IncomingSosResponder(
          sender: () => null,
          isOnline: () => false,
          position: () async => null,
          deviceToken: () async => '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
          bleAckPublisher: (pkt) async {
            bleAcks.add('${pkt.clientSosId}:${pkt.comingToHelp}');
            return true;
          },
        ),
      );
      await h.pump(tester);

      const bleAna = IncomingSos(
        id: _id,
        name: 'Ana',
        lat: 45.48395,
        lon: 25.59129,
        source: IncomingSosSource.ble,
        reason: 'injury',
      );
      h.bus.add(bleAna);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('incoming-sos-coming')));
      await tester.pumpAndSettle();

      expect(bleAcks, ['0123456789abcdef:true']);
      expect(find.byType(IncomingSosScreen), findsNothing);
      expect(find.text('Confirmare trimisă prin Bluetooth'), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await h.tearDown(tester);
    },
  );

  test('S0-3: BLE ack is not sent for an SOS without a client id', () async {
    final acks = <BleSosAckPacket>[];
    final responder = IncomingSosResponder(
      sender: () => null,
      isOnline: () => false,
      position: () async => null,
      deviceToken: () async => 'a' * 64,
      bleAckPublisher: (pkt) async {
        acks.add(pkt);
        return true;
      },
    );
    final result = await responder.respondComing(
      const IncomingSos(
        id: 'id:srv-1',
        name: '',
        lat: 45.4,
        lon: 25.5,
        source: IncomingSosSource.server,
      ),
    );
    expect(acks, isEmpty);
    expect(result, IncomingSosRespondResult.failed);
  });

  testWidgets('a tap on another notification is ignored', (tester) async {
    final h = _Harness();
    await h.pump(tester);
    h.presenter.handleResponse(
      const NotificationResponse(
        notificationResponseType: NotificationResponseType.selectedNotification,
        payload: '{"type":"finished"}',
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);
    await h.tearDown(tester);
  });

  testWidgets('the page waits for the splash and for a held cold start', (
    tester,
  ) async {
    final h = _Harness();
    await h.pump(tester, initial: '/');
    h.presenter.holdColdStart();
    h.bus.add(_ana);
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);

    h.router.go('/map');
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsNothing);

    h.presenter.releaseColdStart();
    await tester.pumpAndSettle();
    expect(find.byType(IncomingSosScreen), findsOneWidget);
    await h.tearDown(tester);
  });

  group('IncomingSosResponder', () {
    test('fails without a server key, offline or without a fix', () async {
      var sent = 0;
      Future<void> send({
        required String sosId,
        required double lat,
        required double lon,
      }) async => sent++;
      final noKey = IncomingSosResponder(
        sender: () => send,
        isOnline: () => true,
        position: () async => (lat: 45.47, lon: 25.58),
      );
      expect(
        await noKey.respondComing(
          const IncomingSos(
            id: 'id:ble-x',
            name: '',
            lat: 45.4,
            lon: 25.5,
            source: IncomingSosSource.ble,
          ),
        ),
        IncomingSosRespondResult.failed,
      );
      final offline = IncomingSosResponder(
        sender: () => send,
        isOnline: () => false,
        position: () async => (lat: 45.47, lon: 25.58),
      );
      expect(
        await offline.respondComing(_ana),
        IncomingSosRespondResult.failed,
      );
      final noFix = IncomingSosResponder(
        sender: () => send,
        isOnline: () => true,
        position: () async => null,
      );
      expect(await noFix.respondComing(_ana), IncomingSosRespondResult.failed);
      expect(sent, 0);
    });
  });
}
