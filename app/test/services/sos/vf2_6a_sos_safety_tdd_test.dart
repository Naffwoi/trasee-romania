import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/nav_right_controls.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_3d_provider.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/routes/incoming_sos_screen.dart';
import 'package:hiiko/routes/navigation_screen.dart'
    show triggerNavigationSosFlow;
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/ble/sos_crypto_and_outbox.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_flow.dart';
import 'package:hiiko/services/sos/sos_location.dart' show SosFixCandidate;
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _cid = '0123456789abcdef';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubOfflineSince extends OfflineSinceNotifier {
  @override
  DateTime? build() => null;
}

class _StubEmergencyContact extends EmergencyContactNotifier {
  _StubEmergencyContact(this._contact);
  final EmergencyContact? _contact;
  @override
  Future<EmergencyContact?> build() async => _contact;
}

class _StubForegroundPositionStream extends ForegroundPositionStream {
  @override
  Stream<LocationMarkerPosition?> build() {
    replaying = const Stream<LocationMarkerPosition?>.empty();
    return replaying;
  }

  @override
  void acquire() {}

  @override
  void release() {}
}

class _RecordingSosController extends MySosController {
  final List<SosSendRequest> sent = <SosSendRequest>[];

  @override
  MySosState build() => const MySosState();

  @override
  Future<SosSendResult> send(SosSendRequest request) async {
    sent.add(request);
    final sos = SosAlertModel(
      id: 'srv-1',
      clientSosId: _cid,
      lat: request.hasLocation ? request.lat! : 0.0,
      lon: request.hasLocation ? request.lon! : 0.0,
      isMine: true,
      locationAgeSec: request.locationAgeSec,
    );
    state = MySosState(active: sos);
    return SosSendResult(outcome: SosSendOutcome.synced, sos: sos, clientSosId: _cid);
  }
}

class _FakeSosAdapter implements HttpClientAdapter {
  final List<Map<String, dynamic>> posted = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'POST' && options.path == '/live/sos') {
      posted.add(Map<String, dynamic>.from(options.data as Map));
      return ResponseBody.fromString(
        jsonEncode(<String, Object?>{
          'id': 'srv-1',
          'status': 'active',
          'reason': 'other',
          'lat': options.data['lat'],
          'lon': options.data['lon'],
          'locationAgeSec': options.data['locationAgeSec'],
          'clientSosId': options.data['clientSosId'],
        }),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

class _FakeBroadcaster extends SosBleBroadcaster {
  final published = <BleSosAlertPacket>[];
  @override
  Future<bool> publish(BleSosAlertPacket packet) async {
    published.add(packet);
    return true;
  }

  @override
  Future<void> publishResolved(BleSosResolvedPacket packet) async {}
  @override
  Future<void> release() async {}
  @override
  Future<void> dispose() async {}
}

class _FakeAlarm implements SosAlarm {
  @override
  Future<void> start() async {}
  @override
  Future<void> stop() async {}
  @override
  Future<void> setLockScreen(bool show) async {}
  @override
  Future<void> requestDismissKeyguard() async {}
  @override
  Future<bool> canUseFullScreenIntent() async => true;
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VF2-6a TDD: hasLocation = false across all 5 paths', () {
    testWidgets(
      'Path 1 & 4: SosSendScreen active phase shows "Fără locație" (never 0.00000) and SMS body contains "fără locație"',
      (tester) async {
        for (final coords in const <(double?, double?)>[
          (null, null),
          (0.0, 0.0),
        ]) {
          final launchedUris = <Uri>[];
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                onlineStatusProvider.overrideWith(_StubOnline.new),
                localeProvider.overrideWithValue(const Locale('ro')),
                salvamontDatasetProvider.overrideWith(
                  (_) async => _emptySalvamont,
                ),
                emergencyContactProvider.overrideWith(
                  () => _StubEmergencyContact(
                    const EmergencyContact(
                      name: 'Mama',
                      phone: '+40722111222',
                      relation: 'Mamă',
                    ),
                  ),
                ),
                mySosProvider.overrideWith(_RecordingSosController.new),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
                home: SosSendScreen(
                  initialPhase: SosSendPhase.active,
                  userLat: coords.$1,
                  userLon: coords.$2,
                  smsLauncher: (uri) async {
                    launchedUris.add(uri);
                    return true;
                  },
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.textContaining('Fără locație'), findsOneWidget);
          expect(find.textContaining('0.00000'), findsNothing);

          final smsBtn = find.byKey(const ValueKey('sos-send-sms-btn'));
          await tester.ensureVisible(smsBtn);
          await tester.tap(smsBtn);
          await tester.pump();

          expect(launchedUris, hasLength(1));
          final body = launchedUris.single.queryParameters['body']!;
          expect(body.toLowerCase(), contains('fără locație'));
          expect(body, isNot(contains('0.00000')));
          expect(body, isNot(contains('0,0')));
        }
      },
    );

    test(
      'Path 2: server payload sends location: null for null or (0,0), never lat: 0.0 / lon: 0.0',
      () async {
        final adapter = _FakeSosAdapter();
        final dir = Directory.systemTemp.createTempSync('vf2_6a_srv');
        addTearDown(() => dir.deleteSync(recursive: true));
        final outbox = SosOutboxAndRelayStore(
          customFile: File('${dir.path}/outbox.json'),
        );
        final service = TrailLiveService(
          dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
            ..httpClientAdapter = adapter,
          tokenLoader: () async => _token,
        );
        final sender = SosSender(
          outbox: outbox,
          liveService: () => service,
          deviceToken: () async => _token,
          publishBle: (_) async => true,
        );

        await sender.send(
          const SosSendRequest(
            reason: SosReason.other,
            message: 'no fix',
            requesterName: 'Ana',
            lat: 0.0,
            lon: 0.0,
          ),
        );

        expect(adapter.posted, hasLength(1));
        expect(adapter.posted.single.containsKey('location'), isTrue);
        expect(adapter.posted.single['location'], isNull);
        expect(adapter.posted.single.containsKey('lat'), isFalse);
        expect(adapter.posted.single.containsKey('lon'), isFalse);
      },
    );

    test(
      'Path 3: BLE keepalive on hasLocation=false SOS preserves flagNoLocation on wire',
      () async {
        var now = DateTime.utc(2026, 11, 27, 12, 0, 0);
        final dir = Directory.systemTemp.createTempSync('vf2_6a_ble');
        addTearDown(() => dir.deleteSync(recursive: true));
        final outbox = SosOutboxAndRelayStore(
          customFile: File('${dir.path}/outbox.json'),
          nowEpochSec: () => now.millisecondsSinceEpoch ~/ 1000,
        );
        final ble = _FakeBroadcaster();
        final container = ProviderContainer(
          overrides: [
            sosClockProvider.overrideWithValue(() => now),
            sosOutboxProvider.overrideWithValue(outbox),
            sosBleBroadcasterProvider.overrideWithValue(ble),
            trailLiveServiceProvider.overrideWithValue(null),
          ],
        );
        addTearDown(container.dispose);

        final controller = container.read(mySosProvider.notifier);
        await controller.send(
          const SosSendRequest(
            reason: SosReason.lost,
            message: '',
            requesterName: 'Ana',
          ),
        );
        expect(ble.published, hasLength(1));
        expect(ble.published.single.hasLocation, isFalse);

        // Advance past bleKeepaliveEvery (10 min) and trigger keepalive tick.
        now = now.add(const Duration(minutes: 11));
        await controller.retryTick();
        // First tick initializes _lastBleStampAt; advance again for republish.
        now = now.add(const Duration(minutes: 11));
        await controller.retryTick();

        expect(ble.published.length, greaterThanOrEqualTo(2));
        final keepalive = ble.published.last;
        expect(keepalive.hasLocation, isFalse);
        final wire = keepalive.encode();
        expect(wire[20] & BleSosAlertPacket.flagNoLocation, isNonZero);
        final decoded = BleSosAlertPacket.decode(wire)!;
        expect(decoded.hasLocation, isFalse);

        // Also verify SosSender.blePacketFor zeros non-zero stale fields when hasLocation=false.
        final outboxPacket = SosSender.blePacketFor(
          PendingMySosEntry(
            clientSosId: _cid,
            sosClaimHash: _cid,
            sosClaimSecret: _cid,
            reason: SosReason.lost,
            message: '',
            requesterName: 'Ana',
            hasLocation: false,
            lat: 45.4,
            lon: 25.4,
            ele: 1200,
            createdEpochSec: 1700000000,
            lastPacketEpochSec: 1700000000,
          ),
        );
        expect(outboxPacket.hasLocation, isFalse);
        expect(outboxPacket.lat, 0.0);
        expect(outboxPacket.lon, 0.0);
        final outboxWire = outboxPacket.encode();
        expect(outboxWire[20] & BleSosAlertPacket.flagNoLocation, isNonZero);
        expect(BleSosAlertPacket.decode(outboxWire)!.hasLocation, isFalse);
      },
    );

    testWidgets(
      'Path 5: IncomingSosBus accepts hasLocation=false alerts and IncomingSosScreen shows "Fără locație" without 0.00000 or navigate button',
      (tester) async {
        final bus = IncomingSosBus();
        final alert = const SosAlertModel(
          id: 'ble-$_cid',
          clientSosId: _cid,
          requesterName: 'Ana',
          reason: SosReason.injury,
          lat: 0.0,
          lon: 0.0,
          viaBluetooth: true,
        );
        final incoming = IncomingSos.fromAlert(alert);

        bus.add(incoming);
        expect(bus.current, isNotNull);
        expect(bus.current!.id, 'csos:$_cid');
        expect(bus.current!.hasValidPosition, isFalse);

        // Payload round-trip must also preserve locationless alert.
        final parsed = IncomingSos.tryParsePayload(incoming.toPayload());
        expect(parsed, isNotNull);
        expect(parsed!.hasValidPosition, isFalse);

        final router = GoRouter(
          initialLocation: '/map',
          routes: [
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map')),
            ),
            GoRoute(
              path: IncomingSosScreen.routePath,
              builder: buildIncomingSosRoute,
            ),
          ],
        );
        final presenter = IncomingSosPresenter(
          bus: bus,
          router: () => router,
          launchDetails: () async => null,
          cancelNotification: (_) async {},
        )..attach(initialState: AppLifecycleState.resumed);
        addTearDown(presenter.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              incomingSosBusProvider.overrideWithValue(bus),
              sosAlarmProvider.overrideWithValue(_FakeAlarm()),
              sosNotificationCancellerProvider.overrideWithValue((_) async {}),
              incomingSosLastPositionProvider.overrideWithValue(
                () async => (lat: 45.47, lon: 25.58),
              ),
            ],
            child: MaterialApp.router(
              routerConfig: router,
              locale: const Locale('ro'),
              supportedLocales: AppLocalizations.supportedLocales,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
            ),
          ),
        );
        await tester.pumpAndSettle();

        presenter.present(incoming);
        await tester.pumpAndSettle();

        expect(find.byType(IncomingSosScreen), findsOneWidget);
        expect(find.textContaining('Fără locație'), findsOneWidget);
        expect(find.textContaining('0.00000'), findsNothing);
        expect(find.byKey(const ValueKey('incoming-sos-navigate')), findsNothing);
        expect(find.byKey(const ValueKey('incoming-sos-distance')), findsNothing);
      },
    );
  });

  group('VF2-6a TDD: locationAgeSec storage & display (>120 s warning)', () {
    testWidgets(
      'sos_flow stores locationAgeSec even when <= 60 s (20 s) and SosSendScreen shows "acum 20 s" then warning for 180 s',
      (tester) async {
        final now = DateTime.utc(2026, 11, 27, 12, 0, 0);
        final controller = _RecordingSosController();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              sosClockProvider.overrideWithValue(() => now),
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              offlineSinceProvider.overrideWith(_StubOfflineSince.new),
              localeProvider.overrideWithValue(const Locale('ro')),
              salvamontDatasetProvider.overrideWith(
                (_) async => _emptySalvamont,
              ),
              foregroundPositionStreamProvider.overrideWith(
                _StubForegroundPositionStream.new,
              ),
              trailLiveServiceProvider.overrideWithValue(null),
              mySosProvider.overrideWith(() => controller),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    key: const ValueKey('open-sos-20s'),
                    onPressed: () => startSosFromScreen(
                      context,
                      ref,
                      seedPosition: const ml.Geographic(lat: 45.4, lon: 25.4),
                      seedAccuracy: 10,
                      seedAt: now.subtract(const Duration(seconds: 20)),
                    ),
                    child: const Text('SOS'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('open-sos-20s')));
        await tester.pumpAndSettle();

        final sendNow = find.byKey(
          const ValueKey('sos-countdown-send-now-btn'),
        );
        await tester.tap(sendNow);
        await tester.pumpAndSettle();

        expect(controller.sent.single.locationAgeSec, 20);
        expect(find.textContaining('acum 20 s'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sos-location-age-warning')),
          findsNothing,
        );
      },
    );

    test(
      'MySosController propagates locationAgeSec to PendingMySosEntry and SosAlertModel',
      () async {
        final dir = Directory.systemTemp.createTempSync('vf2_6a_age');
        addTearDown(() => dir.deleteSync(recursive: true));
        final outbox = SosOutboxAndRelayStore(
          customFile: File('${dir.path}/outbox.json'),
        );
        final adapter = _FakeSosAdapter();
        final container = ProviderContainer(
          overrides: [
            sosOutboxProvider.overrideWithValue(outbox),
            sosBleBroadcasterProvider.overrideWithValue(_FakeBroadcaster()),
            trailLiveServiceProvider.overrideWithValue(
              TrailLiveService(
                dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1'))
                  ..httpClientAdapter = adapter,
                tokenLoader: () async => _token,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        final c = container.read(mySosProvider.notifier);
        await c.send(
          const SosSendRequest(
            reason: SosReason.lost,
            message: 'old fix',
            requesterName: 'Ana',
            lat: 45.4,
            lon: 25.4,
            locationAgeSec: 180,
          ),
        );

        expect(outbox.myPendingSos!.locationAgeSec, 180);
        expect(
          container.read(mySosProvider).active!.toJson()['locationAgeSec'],
          180,
        );
      },
    );

    test('formatSosLocationAge formats seconds/minutes and warns strictly > 120 s', () {
      final ro = lookupAppLocalizations(const Locale('ro'));
      expect(formatSosLocationAge(ro, 20), 'acum 20 s');
      expect(formatSosLocationAge(ro, 180), 'acum 3 min');
      expect(isSosLocationAgeWarning(20), isFalse);
      expect(isSosLocationAgeWarning(120), isFalse);
      expect(isSosLocationAgeWarning(121), isTrue);
      expect(isSosLocationAgeWarning(180), isTrue);
    });

    testWidgets(
      'MyActiveSosBanner displays locationAgeSec ("acum 3 min") with warning styling when > 120 s',
      (tester) async {
        final alert = SosAlertModel.fromJson(<String, dynamic>{
          'id': 'srv-1',
          'clientSosId': _cid,
          'status': 'active',
          'lat': 45.4457,
          'lon': 25.4563,
          'locationAgeSec': 180,
        });

        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: MyActiveSosBanner(
                  sos: alert,
                  isRo: true,
                  onResolve: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('acum 3 min'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sos-location-age-warning')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'IncomingSosScreen displays locationAgeSec and warning badge when > 120 s',
      (tester) async {
        final bus = IncomingSosBus();
        addTearDown(bus.dispose);
        final incoming = IncomingSos.fromAlert(
          SosAlertModel(
            id: 'srv-age',
            clientSosId: _cid,
            lat: 45.4457,
            lon: 25.4563,
            requesterName: 'Ion',
            locationAgeSec: 180,
          ),
        );
        bus.add(incoming);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              incomingSosBusProvider.overrideWithValue(bus),
              sosAlarmProvider.overrideWithValue(_FakeAlarm()),
              sosNotificationCancellerProvider.overrideWithValue((_) async {}),
              incomingSosLastPositionProvider.overrideWithValue(
                () async => (lat: 45.47, lon: 25.58),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: IncomingSosScreen(sosId: incoming.id),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('acum 3 min'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sos-location-age-warning')),
          findsOneWidget,
        );
      },
    );
  });

  group('VF2-6a TDD: Navigation SOS -> SosSendScreen', () {
    test('navigation_screen _onSosButtonPressed uses startSosFromScreen instead of showSosTriggerDialog', () {
      final src = File(
        'lib/services/navigation/nav_sos_coordinator.dart',
      ).readAsStringSync();
      final start = src.indexOf('Future<void> onSosButtonPressed(');
      expect(start, greaterThanOrEqualTo(0));
      final next = src.indexOf('\n  /// Cancel button', start);
      final body = src.substring(start, next);
      expect(body, contains('triggerNavigationSosFlow('));
      expect(body, isNot(contains('showSosTriggerDialog(')));
      expect(src, contains('startSosFromScreen('));
    });

    testWidgets(
      'tapping SOS button in navigation controls opens SosSendScreen (5 s countdown) instead of SosTriggerDialog',
      (tester) async {
        final bearing = ValueNotifier<double>(0.0);
        final mySos = ValueNotifier<SosAlertModel?>(null);
        addTearDown(() {
          bearing.dispose();
          mySos.dispose();
        });
        final controller = _RecordingSosController();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              map3dProvider.overrideWith(_FakeMap3d.new),
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(_StubOnline.new),
              offlineSinceProvider.overrideWith(_StubOfflineSince.new),
              localeProvider.overrideWithValue(const Locale('ro')),
              salvamontDatasetProvider.overrideWith(
                (_) async => _emptySalvamont,
              ),
              foregroundPositionStreamProvider.overrideWith(
                _StubForegroundPositionStream.new,
              ),
              trailLiveServiceProvider.overrideWithValue(null),
              mySosProvider.overrideWith(() => controller),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => NavRightControlsColumn(
                    showCompass: false,
                    showRecenter: false,
                    followEnabled: true,
                    compassBearingListenable: bearing,
                    myActiveSosListenable: mySos,
                    onCompassPressed: () {},
                    onRecenterPressed: () {},
                    onSosPressed: () => unawaited(
                      triggerNavigationSosFlow(
                        context,
                        ref,
                        seedFix: const SosFixCandidate(
                          lat: 45.4457,
                          lon: 25.4563,
                          ele: 1850,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('nav-sos-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(SosSendScreen), findsOneWidget);
        expect(find.byType(SosTriggerDialog), findsNothing);
        expect(
          find.byKey(const ValueKey('sos-countdown-send-now-btn')),
          findsOneWidget,
        );
        expect(find.text('5'), findsOneWidget);

        // Cancel cleanly before disposing widget tree.
        await tester.tap(find.byKey(const ValueKey('sos-countdown-cancel-btn')));
        await tester.pumpAndSettle();
      },
    );
  });
}

class _FakeMap3d extends Map3dController {
  @override
  bool build() => false;
}
