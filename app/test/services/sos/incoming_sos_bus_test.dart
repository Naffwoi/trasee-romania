import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Locale;

import 'package:dio/dio.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_de.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/services/ble/ble_mesh_engine.dart';
import 'package:hiiko/services/ble/ble_mesh_protocol.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';
import 'package:hiiko/services/sos/ble_heard_tracker.dart';
import 'package:hiiko/services/sos/incoming_sos_bus.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/trail_live_service.dart';

const _token =
    '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef';
const _cid = '0123456789abcdef';

IncomingSos _sos(String id, {double lat = 45.48395, double lon = 25.59129}) =>
    IncomingSos(
      id: id,
      name: 'Ana',
      lat: lat,
      lon: lon,
      source: IncomingSosSource.server,
      reason: 'injury',
    );

/// Records instead of posting OS notifications.
class _RecordingHelper extends SosLocalNotificationHelper {
  final List<String> shown = <String>[];

  @override
  Future<void> showNearbySosNotification({
    required SosAlertModel sos,
    double? distanceMeters,
    bool? isRo,
    Locale? chosenLocale,
  }) async {
    shown.add(sos.dedupeKey);
  }
}

void main() {
  group('IncomingSosBus', () {
    test('emits a new alert once and makes it current', () async {
      final bus = IncomingSosBus();
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      bus.add(_sos('csos:$_cid'));
      bus.add(_sos('csos:$_cid'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['csos:$_cid']);
      expect(bus.current?.id, 'csos:$_cid');
      await sub.cancel();
    });

    test('ignores alerts without a plausible position or id, accepts (0,0) locationless', () async {
      final bus = IncomingSosBus();
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      bus.add(_sos('a', lat: double.nan));
      bus.add(_sos('b', lat: 91));
      bus.add(_sos('c', lon: 181));
      bus.add(_sos(''));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      expect(bus.current, isNull);

      bus.add(_sos('d', lat: 0, lon: 0));
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['d']);
      expect(bus.current?.hasValidPosition, isFalse);
      await sub.cancel();
    });

    test('dismiss falls back to the previous open alert', () {
      final bus = IncomingSosBus()
        ..add(_sos('id:first'))
        ..add(_sos('id:second'));
      expect(bus.current?.id, 'id:second');
      bus.dismiss('id:second');
      expect(bus.current?.id, 'id:first');
      bus.dismiss('id:first');
      expect(bus.current, isNull);
      // Still known: a second add is not a new alert.
      bus.add(_sos('id:first'));
      expect(bus.current, isNull);
    });

    test('resolve forgets the alert so a re-activation is new again', () async {
      final bus = IncomingSosBus();
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      var notified = 0;
      bus.addListener(() => notified++);
      bus.add(_sos('id:x'));
      bus.resolve('id:x');
      expect(bus.isResolved('id:x'), isTrue);
      expect(bus.current, isNull);
      expect(bus.byId('id:x'), isNull);
      bus.add(_sos('id:x'));
      await Future<void>.delayed(Duration.zero);
      expect(seen, ['id:x', 'id:x']);
      expect(bus.isResolved('id:x'), isFalse);
      expect(notified, 3);
      await sub.cancel();
    });

    test('restore re-opens a dismissed alert without an event', () async {
      final bus = IncomingSosBus()..add(_sos('id:r'));
      final seen = <String>[];
      final sub = bus.events.listen((e) => seen.add(e.id));
      bus.dismiss('id:r');
      bus.restore(_sos('id:r', lat: 45.5));
      await Future<void>.delayed(Duration.zero);
      expect(seen, isEmpty);
      expect(bus.current?.id, 'id:r');
      expect(bus.current?.lat, 45.5);
      await sub.cancel();
    });

    test('hasNavigationResponder follows listeners on actions', () async {
      final bus = IncomingSosBus();
      expect(bus.hasNavigationResponder, isFalse);
      final got = <IncomingSosActionRequest>[];
      final sub = bus.actions.listen(got.add);
      expect(bus.hasNavigationResponder, isTrue);
      bus.requestAction('id:a', IncomingSosActionKind.coming);
      await Future<void>.delayed(Duration.zero);
      expect(got.single.id, 'id:a');
      expect(got.single.kind, IncomingSosActionKind.coming);
      await sub.cancel();
      expect(bus.hasNavigationResponder, isFalse);
    });
  });

  group('IncomingSos', () {
    test('payload round trip keeps every field', () {
      const sos = IncomingSos(
        id: 'csos:$_cid',
        name: 'Ana',
        lat: 45.48395,
        lon: 25.59129,
        source: IncomingSosSource.ble,
        reason: 'lost',
        distanceM: 1250,
        trailId: 'trail1',
        message: 'glezna',
      );
      final back = IncomingSos.tryParsePayload(sos.toPayload())!;
      expect(back.id, sos.id);
      expect(back.name, 'Ana');
      expect(back.lat, 45.48395);
      expect(back.lon, 25.59129);
      expect(back.source, IncomingSosSource.ble);
      expect(back.reason, 'lost');
      expect(back.distanceM, 1250);
      expect(back.trailId, 'trail1');
      expect(back.message, 'glezna');
    });

    test('tryParsePayload rejects other payloads', () {
      expect(IncomingSos.tryParsePayload(null), isNull);
      expect(IncomingSos.tryParsePayload(''), isNull);
      expect(IncomingSos.tryParsePayload('{not json'), isNull);
      expect(IncomingSos.tryParsePayload('{"type":"finished"}'), isNull);
      expect(
        IncomingSos.tryParsePayload('{"type":"sos","id":"x","lat":"a","lon":1}'),
        isNull,
      );
      final locationless = IncomingSos.tryParsePayload(
        '{"type":"sos","id":"x","lat":0,"lon":0}',
      );
      expect(locationless, isNotNull);
      expect(locationless!.hasValidPosition, isFalse);
    });

    test('respondKey is the client id or the server id', () {
      expect(_sos('csos:$_cid').respondKey, _cid);
      expect(_sos('csos:0123456789ABCDEF').respondKey, _cid);
      expect(_sos('csos:short').respondKey, isNull);
      expect(_sos('id:abc123').respondKey, 'abc123');
      expect(_sos('id:ble-$_cid').respondKey, isNull);
      expect(_sos('id:local-1').respondKey, isNull);
      expect(_sos('weird').respondKey, isNull);
    });

    test('fromAlert uses the dedupe key and the alert fields', () {
      const alert = SosAlertModel(
        id: 'ble-$_cid',
        clientSosId: _cid,
        requesterName: ' Ana ',
        message: ' glezna ',
        reason: SosReason.injury,
        lat: 45.48395,
        lon: 25.59129,
        viaBluetooth: true,
      );
      final sos = IncomingSos.fromAlert(alert, distanceM: double.nan);
      expect(sos.id, 'csos:$_cid');
      expect(sos.name, 'Ana');
      expect(sos.message, 'glezna');
      expect(sos.reason, 'injury');
      expect(sos.source, IncomingSosSource.ble);
      expect(sos.distanceM, isNull);
      final back = sos.toAlertModel();
      expect(back.id, 'ble-$_cid');
      expect(back.clientSosId, _cid);
      expect(back.dedupeKey, sos.id);
    });

    test('toAlertModel keeps a server id', () {
      final model = _sos('id:srv9').toAlertModel();
      expect(model.id, 'srv9');
      expect(model.clientSosId, isNull);
      expect(model.dedupeKey, 'id:srv9');
    });
  });

  test('sosNotificationId is stable and stays in the SOS range', () {
    final a = sosNotificationId('csos:$_cid');
    expect(a, sosNotificationId('csos:$_cid'));
    expect(a, greaterThanOrEqualTo(0x5050000));
    expect(a, lessThanOrEqualTo(0x5050000 + 0xFFFF));
    expect(sosNotificationId('id:other'), isNot(a));
  });

  test('formatSosDistance uses m below 1 km and one decimal above', () {
    expect(formatSosDistance(640.4, 'ro'), '640 m');
    expect(formatSosDistance(1250, 'ro'), '1,3 km');
    expect(formatSosDistance(1250, 'en'), '1.3 km');
  });

  group('TrailLiveService feeds the bus', () {
    late Directory dir;
    late File file;
    late _RecordingHelper helper;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('incoming_sos_bus');
      file = File('${dir.path}/notified.json');
      helper = _RecordingHelper();
      IncomingSosBus.instance = IncomingSosBus();
    });
    tearDown(() {
      IncomingSosBus.instance = IncomingSosBus();
      dir.deleteSync(recursive: true);
    });

    TrailLiveService session() => TrailLiveService(
      dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
      tokenLoader: () async => _token,
      notifiedStoreFile: () async => file,
      notificationHelper: helper,
    );

    SosAlertModel serverAlert({String status = 'active'}) => SosAlertModel(
      id: 'srv1',
      clientSosId: _cid,
      status: status,
      requesterName: 'Ana',
      lat: 45.48395,
      lon: 25.59129,
    );

    test('a nearby alert reaches the bus once, also across a restart', () async {
      final events = <IncomingSos>[];
      final sub = IncomingSosBus.instance.events.listen(events.add);
      await session().notifyBleNearbySos(
        serverAlert(),
        userLat: 45.47,
        userLon: 25.58,
      );
      await session().notifyBleNearbySos(serverAlert());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.id, 'csos:$_cid');
      expect(events.single.name, 'Ana');
      expect(events.single.distanceM, closeTo(1814, 60));
      expect(helper.shown, ['csos:$_cid']);
      await sub.cancel();
    });

    test('the Bluetooth and the server copy of one alert are one event', () async {
      final events = <IncomingSos>[];
      final sub = IncomingSosBus.instance.events.listen(events.add);
      final s = session();
      await s.notifyBleNearbySos(
        const SosAlertModel(
          id: 'ble-$_cid',
          clientSosId: _cid,
          lat: 45.48395,
          lon: 25.59129,
          viaBluetooth: true,
        ),
      );
      await s.notifyBleNearbySos(serverAlert());
      await Future<void>.delayed(Duration.zero);
      expect(events, hasLength(1));
      expect(events.single.source, IncomingSosSource.ble);
      await sub.cancel();
    });

    test('while the page is presented in-app, no OS notification is posted', () async {
      IncomingSosBus.instance.presentsInApp = true;
      await session().notifyBleNearbySos(serverAlert());
      expect(IncomingSosBus.instance.current?.id, 'csos:$_cid');
      expect(helper.shown, isEmpty);
    });

    test('an alert seen closed is resolved on the bus', () async {
      final s = session();
      await s.notifyBleNearbySos(serverAlert());
      await s.notifyBleNearbySos(serverAlert(status: 'resolved'));
      expect(IncomingSosBus.instance.isResolved('csos:$_cid'), isTrue);
      expect(IncomingSosBus.instance.current, isNull);
    });

    test('own alerts never reach the bus', () async {
      await session().notifyBleNearbySos(
        serverAlert().copyWith(isMine: true),
      );
      expect(IncomingSosBus.instance.current, isNull);
      expect(helper.shown, isEmpty);
    });
  });

  group('IncomingSosBleBridge', () {
    late StreamController<BleSosAlertPacket> packets;
    late List<(SosAlertModel, double?, double?)> notified;
    late DateTime now;
    String? mine;
    late Set<String> cancelled;

    setUp(() {
      packets = StreamController<BleSosAlertPacket>.broadcast();
      notified = <(SosAlertModel, double?, double?)>[];
      now = DateTime.utc(2026, 11, 21, 12);
      mine = null;
      cancelled = <String>{};
    });
    tearDown(() => packets.close());

    IncomingSosBleBridge bridge() => IncomingSosBleBridge(
      packets: packets.stream,
      myClientSosId: () => mine,
      isCancelled: cancelled.contains,
      notify: (sos, {userLat, userLon}) async =>
          notified.add((sos, userLat, userLon)),
      lastKnownPosition: () async => (lat: 45.47, lon: 25.58),
      clock: () => now,
      heard: BleHeardTracker(now: () => now),
    );

    BleSosAlertPacket pkt({String cid = _cid, int stamp = 1795000000}) =>
        BleSosAlertPacket(
          clientSosId: cid,
          sosClaimHash: 'fedcba9876543210',
          reason: SosReason.injury,
          lat: 45.48395,
          lon: 25.59129,
          eleM: 1450,
          createdEpochSec: stamp,
          shortMsg: 'Ana: glezna',
          hopCount: 1,
        );

    test('forwards a packet with name, message and the last position', () async {
      final b = bridge();
      final model = await b.handle(pkt());
      expect(model, isNotNull);
      expect(notified, hasLength(1));
      final (sos, lat, lon) = notified.single;
      expect(sos.id, 'ble-$_cid');
      expect(sos.dedupeKey, 'csos:$_cid');
      expect(sos.requesterName, 'Ana');
      expect(sos.message, 'glezna');
      expect(sos.viaBluetooth, isTrue);
      expect(sos.bleHopCount, 1);
      expect(lat, 45.47);
      expect(lon, 25.58);
    });

    test('start listens to the packet stream', () async {
      final b = bridge()..start();
      packets.add(pkt());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(notified, hasLength(1));
      await b.dispose();
    });

    test('drops my own alert and a cancelled one', () async {
      final b = bridge();
      mine = _cid;
      expect(await b.handle(pkt()), isNull);
      mine = null;
      cancelled.add(_cid);
      expect(await b.handle(pkt()), isNull);
      expect(notified, isEmpty);
    });

    test('drops a stale echo but not a newer packet', () async {
      final b = bridge();
      await b.handle(pkt());
      now = now.add(const Duration(minutes: 31));
      expect(await b.handle(pkt()), isNull);
      expect(await b.handle(pkt(stamp: 1795000100)), isNotNull);
      expect(notified, hasLength(2));
    });
  });

  group('IncomingSosBleBridge resolve (no navigation screen)', () {
    late StreamController<BleSosAlertPacket> packets;
    late StreamController<BleSosResolvedPacket> resolved;
    late IncomingSosBus bus;
    late List<String> cancelled;
    late int notifyCount;

    setUp(() {
      packets = StreamController<BleSosAlertPacket>.broadcast();
      resolved = StreamController<BleSosResolvedPacket>.broadcast();
      bus = IncomingSosBus();
      cancelled = <String>[];
      notifyCount = 0;
    });
    tearDown(() async {
      await packets.close();
      await resolved.close();
    });

    IncomingSosBleBridge bridge() => IncomingSosBleBridge(
      packets: packets.stream,
      resolvedPackets: resolved.stream,
      myClientSosId: () => null,
      isCancelled: (_) => false,
      notify: (sos, {userLat, userLon}) async {
        notifyCount++;
        bus.add(IncomingSos.fromAlert(sos));
      },
      lastKnownPosition: () async => null,
      resolve: bus.resolve,
      cancelNotification: (key) async => cancelled.add(key),
    );

    BleSosResolvedPacket res() => BleSosResolvedPacket(
      clientSosId: _cid,
      resolvedEpochSec: 1795000500,
      sosRevealToken: Uint8List(16),
    );

    BleSosAlertPacket alert() => BleSosAlertPacket(
      clientSosId: _cid,
      sosClaimHash: 'fedcba9876543210',
      reason: SosReason.injury,
      lat: 45.48395,
      lon: 25.59129,
      eleM: 1450,
      createdEpochSec: 1795000000,
      shortMsg: 'Ana: glezna',
    );

    test('a resolved packet closes the shown alert and its notification', () async {
      final b = bridge()..start();
      packets.add(alert());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(bus.current?.id, 'csos:$_cid');
      resolved.add(res());
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(bus.isResolved('csos:$_cid'), isTrue);
      expect(bus.current, isNull);
      expect(cancelled, ['csos:$_cid']);
      await b.dispose();
    });

    test('cancels the notification even when the bus never had it', () async {
      expect(await bridge().handleResolved(res()), isTrue);
      expect(cancelled, ['csos:$_cid']);
    });

    test('double resolve (bridge twice, navigation too) is idempotent', () async {
      final b = bridge();
      bus.add(IncomingSos.fromAlert(SosAlertModel(
        id: 'ble-$_cid',
        clientSosId: _cid,
        lat: 45.48395,
        lon: 25.59129,
        viaBluetooth: true,
      )));
      var notifications = 0;
      bus.addListener(() => notifications++);
      expect(await b.handleResolved(res()), isTrue);
      expect(await b.handleResolved(res()), isFalse);
      bus.resolve('csos:$_cid'); // NavigationScreen / server path.
      expect(bus.isResolved('csos:$_cid'), isTrue);
      expect(cancelled, ['csos:$_cid']);
      expect(notifications, 1);
    });

    test('a late echo of a resolved alert does not re-open it', () async {
      final b = bridge();
      await b.handleResolved(res());
      expect(await b.handle(alert()), isNull);
      expect(notifyCount, 0);
      expect(bus.current, isNull);
    });
  });

  group('incomingSosBleBridgeProvider locale (H.3-1)', () {
    test(
      'chosen Locale("de") on en_US device yields German BLE SOS notification (AppLocalizationsDe)',
      () async {
        IncomingSosBus.instance = IncomingSosBus();
        resetLocalNotificationsInitForTest();

        final prevGeo = GeolocatorPlatform.instance;
        GeolocatorPlatform.instance = _LastKnownGeoPlatform(
          lat: 45.47,
          lon: 25.59129,
        );
        final engine = _FakeBleMeshEngine();
        final capturedL10n = <AppLocalizations>[];
        final shownTitles = <String>[];
        final shownBodies = <String>[];
        final liveService = TrailLiveService(
          dio: Dio(BaseOptions(baseUrl: 'https://trasee.example/api/v1')),
          tokenLoader: () async => _token,
          notifiedStoreFile: () async => null,
          deviceLocale: () => const Locale('en', 'US'),
          notificationHelper: SosLocalNotificationHelper(
            plugin: _BleCapturePlugin(shownTitles, shownBodies),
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
        );

        final container = ProviderContainer(
          overrides: [
            bleMeshEngineProvider.overrideWithValue(engine),
            mySosProvider.overrideWith(_IdleMySosController.new),
            trailLiveServiceProvider.overrideWithValue(liveService),
            localeProvider.overrideWithValue(const Locale('de')),
          ],
        );

        try {
          container.read(incomingSosBleBridgeProvider);
          engine.sosAlerts.add(
            BleSosAlertPacket(
              clientSosId: _cid,
              sosClaimHash: 'fedcba9876543210',
              reason: SosReason.injury,
              lat: 45.48395,
              lon: 25.59129,
              eleM: 1450,
              createdEpochSec: 1795000000,
              shortMsg: 'Ana: glezna',
              hopCount: 1,
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 20));

          final expectedDe = lookupAppLocalizations(const Locale('de'));
          expect(capturedL10n, hasLength(1));
          expect(capturedL10n.single, isA<AppLocalizationsDe>());
          expect(shownTitles.single, expectedDe.incoming_sos_title('Ana'));
          expect(shownBodies.single, contains('1,6 km'));
        } finally {
          container.dispose();
          await engine.dispose();
          GeolocatorPlatform.instance = prevGeo;
          IncomingSosBus.instance = IncomingSosBus();
          resetLocalNotificationsInitForTest();
        }
      },
    );
  });
}

class _FakeBleMeshEngine extends Fake implements BleMeshEngine {
  final StreamController<BleSosAlertPacket> sosAlerts =
      StreamController<BleSosAlertPacket>.broadcast();
  final StreamController<BleSosResolvedPacket> sosResolved =
      StreamController<BleSosResolvedPacket>.broadcast();

  @override
  Stream<BleSosAlertPacket> get onSosAlertReceived => sosAlerts.stream;

  @override
  Stream<BleSosResolvedPacket> get onSosResolvedReceived => sosResolved.stream;

  @override
  Future<void> dispose() async {
    await sosAlerts.close();
    await sosResolved.close();
  }
}

class _IdleMySosController extends MySosController {
  @override
  MySosState build() => const MySosState();
}

class _LastKnownGeoPlatform extends GeolocatorPlatform {
  _LastKnownGeoPlatform({required this.lat, required this.lon});
  final double lat;
  final double lon;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => Position(
    latitude: lat,
    longitude: lon,
    timestamp: DateTime.utc(2026, 11, 21, 12),
    accuracy: 10.0,
    altitude: 1200.0,
    altitudeAccuracy: 5.0,
    heading: 0.0,
    headingAccuracy: 1.0,
    speed: 0.0,
    speedAccuracy: 0.0,
  );
}

class _BleCapturePlugin extends Fake
    implements FlutterLocalNotificationsPlugin {
  _BleCapturePlugin(this.titles, this.bodies);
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
