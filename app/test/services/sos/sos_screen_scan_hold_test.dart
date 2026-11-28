import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show MethodCall, MethodChannel;
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/sos/sos_ble_broadcaster.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_flow.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _FakeNative {
  bool adapterOn = true;
  bool granted = true;
  bool running = false;
  bool advertising = false;
  String? lastMode;
  final List<MethodCall> calls = <MethodCall>[];

  int count(String method) => calls.where((c) => c.method == method).length;

  Future<Object?> handle(MethodCall call) async {
    calls.add(call);
    switch (call.method) {
      case 'getState':
        return <Object?, Object?>{
          'supported': true,
          'adapterOn': adapterOn,
          'permissionsGranted': granted,
          'running': running,
          'advertising': advertising,
        };
      case 'checkPermissions':
        return granted;
      case 'requestPermissions':
        return granted;
      case 'startDualRole':
        if (!granted) return false;
        final args = call.arguments as Map<Object?, Object?>?;
        lastMode = args?['mode']?.toString();
        running = true;
        // Native passive_guard with empty [0] syncBuffer scans without advertising.
        advertising = adapterOn && lastMode != 'passive_guard';
        return true;
      case 'updateLocalPayloads':
        final args = call.arguments as Map<Object?, Object?>?;
        lastMode = args?['mode']?.toString() ?? lastMode;
        advertising = adapterOn && lastMode != 'passive_guard';
        return true;
      case 'stopDualRole':
        running = false;
        advertising = false;
        lastMode = 'idle_off';
        return true;
    }
    return null;
  }
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._value);
  final bool _value;
  @override
  bool build() => _value;
}

class _StubOfflineSince extends OfflineSinceNotifier {
  _StubOfflineSince(this._value);
  final DateTime? _value;
  @override
  DateTime? build() => _value;
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

BleSosAlertPacket _buildAlert() => BleSosAlertPacket(
  clientSosId: '0123456789abcdef',
  sosClaimHash: 'fedcba9876543210',
  reason: SosReason.lost,
  isStationary: false,
  lat: 45.5,
  lon: 25.2,
  eleM: 1200,
  createdEpochSec: DateTime.now().millisecondsSinceEpoch ~/ 1000,
  shortMsg: 'test',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/sos_screen_scan_hold');
  late _FakeNative native;
  late BleMeshEngine engine;

  setUp(() {
    native = _FakeNative();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, native.handle);
    engine = BleMeshEngine(
      methodChannel: channel,
      isSupportedPlatform: true,
      eventStreamOverride: const Stream<Object?>.empty(),
      advertConfirmWait: const Duration(milliseconds: 120),
      advertConfirmPoll: const Duration(milliseconds: 20),
    );
  });

  tearDown(() async {
    await engine.dispose();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  group('BleRadioFeature.sosScreenScan', () {
    test(
      'idleOff -> retain(sosScreenScan) -> passiveTrailGuard -> release -> idleOff',
      () async {
        expect(engine.radioMode, BleRadioMode.idleOff);
        expect(native.running, isFalse);

        engine.retainFeature(BleRadioFeature.sosScreenScan);
        await Future<void>.delayed(Duration.zero);

        expect(engine.isFeatureHeld(BleRadioFeature.sosScreenScan), isTrue);
        expect(engine.radioMode, BleRadioMode.passiveTrailGuard);
        expect(native.running, isTrue);
        expect(native.lastMode, 'passive_guard');
        expect(native.advertising, isFalse);
        expect(native.count('startDualRole'), 1);

        await engine.releaseFeature(BleRadioFeature.sosScreenScan);

        expect(engine.isFeatureHeld(BleRadioFeature.sosScreenScan), isFalse);
        expect(engine.radioMode, BleRadioMode.idleOff);
        expect(native.running, isFalse);
        expect(native.count('stopDualRole'), 1);
      },
    );

    test(
      'while mySosAdvert is held, releasing sosScreenScan preserves SOS emergency mode',
      () async {
        final broadcaster = SosBleBroadcaster(engineFactory: () => engine);
        addTearDown(broadcaster.dispose);

        // User opens SOS screen first -> passive scan starts.
        engine.retainFeature(BleRadioFeature.sosScreenScan);
        await Future<void>.delayed(Duration.zero);
        expect(engine.radioMode, BleRadioMode.passiveTrailGuard);

        // User sends SOS -> mySosAdvert retained, radio promotes to sosEmergencyActive.
        expect(await broadcaster.publish(_buildAlert()), isTrue);
        expect(engine.isFeatureHeld(BleRadioFeature.mySosAdvert), isTrue);
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);
        expect(native.running, isTrue);
        expect(native.advertising, isTrue);

        // SOS screen closes and releases sosScreenScan -> emergency mode stays active!
        await engine.releaseFeature(BleRadioFeature.sosScreenScan);
        expect(engine.isFeatureHeld(BleRadioFeature.sosScreenScan), isFalse);
        expect(engine.isFeatureHeld(BleRadioFeature.mySosAdvert), isTrue);
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);
        expect(native.running, isTrue);
        expect(native.count('stopDualRole'), 0);

        // Also retaining/releasing sosScreenScan while mySosAdvert is already active
        // never downgrades sosEmergencyActive to passiveTrailGuard.
        engine.retainFeature(BleRadioFeature.sosScreenScan);
        await Future<void>.delayed(Duration.zero);
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);

        await engine.releaseFeature(BleRadioFeature.sosScreenScan);
        expect(engine.radioMode, BleRadioMode.sosEmergencyActive);
        expect(native.count('stopDualRole'), 0);

        // Only once mySosAdvert stops does the radio switch off.
        await broadcaster.stopAlert('0123456789abcdef');
        expect(engine.radioMode, BleRadioMode.idleOff);
        expect(native.running, isFalse);
      },
    );

    test(
      'while navigationMesh is in groupMeshNormal, sosScreenScan neither downgrades nor stops it',
      () async {
        engine.retainFeature(BleRadioFeature.navigationMesh);
        engine.configureGroupSession(
          groupCode: 'ABCD1234',
          selfMemberIdHex: '112233445566',
        );
        await engine.setRadioMode(BleRadioMode.groupMeshNormal);
        expect(engine.radioMode, BleRadioMode.groupMeshNormal);

        engine.retainFeature(BleRadioFeature.sosScreenScan);
        await Future<void>.delayed(Duration.zero);
        expect(engine.radioMode, BleRadioMode.groupMeshNormal);

        await engine.releaseFeature(BleRadioFeature.sosScreenScan);
        expect(engine.radioMode, BleRadioMode.groupMeshNormal);
        expect(native.running, isTrue);
        expect(native.count('stopDualRole'), 0);

        await engine.releaseFeature(BleRadioFeature.navigationMesh);
        expect(engine.radioMode, BleRadioMode.idleOff);
        expect(native.running, isFalse);
      },
    );

    testWidgets(
      'startSosFromScreen retains sosScreenScan while open, passes nearbyPeerCount & offlineSince, and releases on close',
      (tester) async {
        final offlineAt = DateTime.utc(2026, 11, 20, 9, 42, 0);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(() => _StubOnline(false)),
              offlineSinceProvider.overrideWith(
                () => _StubOfflineSince(offlineAt),
              ),
              localeProvider.overrideWithValue(const Locale('ro')),
              trailLiveServiceProvider.overrideWithValue(null),
              salvamontDatasetProvider.overrideWith(
                (ref) async => _emptySalvamont,
              ),
              bleMeshEngineProvider.overrideWithValue(engine),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    key: const ValueKey('open-sos-flow'),
                    onPressed: () => startSosFromScreen(
                      context,
                      ref,
                      seedPosition: const ml.Geographic(lat: 45.4, lon: 25.4),
                      seedAccuracy: 12,
                      seedAt: DateTime.now(),
                    ),
                    child: const Text('SOS'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(engine.radioMode, BleRadioMode.idleOff);

        await tester.tap(find.byKey(const ValueKey('open-sos-flow')));
        await tester.pumpAndSettle();

        final dialogFinder = find.byType(SosSendScreen);
        expect(dialogFinder, findsOneWidget);
        expect(engine.isFeatureHeld(BleRadioFeature.sosScreenScan), isTrue);
        expect(engine.radioMode, BleRadioMode.passiveTrailGuard);

        final dialog = tester.widget<SosSendScreen>(dialogFinder);
        expect(dialog.nearbyPeerCount, same(engine.nearbyPeerCount));
        expect(dialog.offlineSince, offlineAt);
        expect(dialog.onGoToSignal, isNull);

        Navigator.of(tester.element(dialogFinder)).pop();
        await tester.pumpAndSettle();

        expect(engine.isFeatureHeld(BleRadioFeature.sosScreenScan), isFalse);
        expect(engine.radioMode, BleRadioMode.idleOff);
      },
    );
  });
}
