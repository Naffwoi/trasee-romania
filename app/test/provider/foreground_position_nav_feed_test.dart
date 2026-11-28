import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/services/navigation/nav_track_progress_controller.dart'
    show DisplayPosition;

class _FakeGeolocatorPlatform extends GeolocatorPlatform {
  int positionStreamCalls = 0;
  Completer<LocationPermission>? checkPermissionGate;
  final StreamController<Position> positionController =
      StreamController<Position>.broadcast();
  final StreamController<ServiceStatus> statusController =
      StreamController<ServiceStatus>.broadcast();

  @override
  Future<LocationPermission> checkPermission() async =>
      checkPermissionGate?.future ?? Future.value(LocationPermission.whileInUse);

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async => null;

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    positionStreamCalls++;
    return positionController.stream;
  }

  @override
  Stream<ServiceStatus> getServiceStatusStream() => statusController.stream;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _FakeGeolocatorPlatform fake;
  late ProviderContainer container;
  late ForegroundPositionStream notifier;
  late ValueNotifier<DisplayPosition?> feed;
  late List<LocationMarkerPosition?> events;
  late StreamSubscription<LocationMarkerPosition?> sub;

  setUp(() {
    fake = _FakeGeolocatorPlatform();
    GeolocatorPlatform.instance = fake;
    container = ProviderContainer();
    notifier = container.read(foregroundPositionStreamProvider.notifier);
    feed = ValueNotifier<DisplayPosition?>(null);
    events = <LocationMarkerPosition?>[];
    sub = container.read(foregroundPositionStreamProvider).listen(
      events.add,
      onError: (Object _) {},
    );
  });

  tearDown(() async {
    await sub.cancel();
    container.dispose();
    feed.dispose();
    await fake.positionController.close();
    await fake.statusController.close();
  });

  test('with a hike feed, consumers get the hike position and no second '
      'Geolocator stream opens', () async {
    notifier.attachNavigationFeed(feed);
    notifier.acquire();
    await pumpEventQueue();

    feed.value = const DisplayPosition(
      lat: 45.5,
      lon: 25.5,
      accuracyM: 6,
      snapped: true,
    );
    await pumpEventQueue();

    expect(fake.positionStreamCalls, 0);
    final last = events.whereType<LocationMarkerPosition>().last;
    expect(last.latitude, 45.5);
    expect(last.longitude, 25.5);
    expect(last.accuracy, 6);
  });

  test('invalid feed values are ignored, a bad accuracy becomes 15 m', () async {
    notifier.attachNavigationFeed(feed);
    notifier.acquire();
    await pumpEventQueue();

    feed.value = const DisplayPosition(
      lat: double.nan,
      lon: 25.5,
      accuracyM: 5,
      snapped: false,
    );
    feed.value = const DisplayPosition(
      lat: 95,
      lon: 25.5,
      accuracyM: 5,
      snapped: false,
    );
    await pumpEventQueue();
    expect(events.whereType<LocationMarkerPosition>(), isEmpty);

    feed.value = const DisplayPosition(
      lat: 45.1,
      lon: 25.1,
      accuracyM: double.infinity,
      snapped: false,
    );
    await pumpEventQueue();
    expect(events.whereType<LocationMarkerPosition>().last.accuracy, 15);
  });

  test('detaching the feed restarts the own stream for live consumers', () async {
    notifier.attachNavigationFeed(feed);
    notifier.acquire();
    await pumpEventQueue();
    expect(fake.positionStreamCalls, 0);

    notifier.detachNavigationFeed();
    await pumpEventQueue();

    expect(fake.positionStreamCalls, 1);
    expect(events.last, isNull); // layer shows "locating" until a real fix
  });

  test('currentFix answers from the feed without asking the OS', () async {
    feed.value = const DisplayPosition(
      lat: 45.7,
      lon: 25.7,
      accuracyM: 4,
      snapped: true,
    );
    notifier.attachNavigationFeed(feed);

    final fix = await notifier.currentFix(timeout: const Duration(seconds: 1));

    expect(fix?.latitude, 45.7);
    expect(fake.positionStreamCalls, 0);
  });

  test('attachNavigationFeed during checkPermission prevents opening a '
      'Geolocator stream', () async {
    fake.checkPermissionGate = Completer<LocationPermission>();
    notifier.acquire();
    await pumpEventQueue();

    notifier.attachNavigationFeed(feed);
    feed.value = const DisplayPosition(
      lat: 45.6,
      lon: 25.6,
      accuracyM: 7,
      snapped: true,
    );
    fake.checkPermissionGate!.complete(LocationPermission.whileInUse);
    await pumpEventQueue();

    expect(fake.positionStreamCalls, 0);
    final last = events.whereType<LocationMarkerPosition>().last;
    expect(last.latitude, 45.6);
    expect(last.longitude, 25.6);
  });
}
