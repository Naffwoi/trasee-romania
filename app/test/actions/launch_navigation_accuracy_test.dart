import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:go_router/go_router.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/actions/launch_navigation.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';

class _FakeGeolocator extends GeolocatorPlatform {
  _FakeGeolocator(this.accuracy);

  final LocationAccuracyStatus accuracy;
  final List<String> calls = [];

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.always;

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Future<LocationAccuracyStatus> requestTemporaryFullAccuracy({
    required String purposeKey,
  }) async {
    calls.add('temporaryFullAccuracy:$purposeKey');
    return LocationAccuracyStatus.precise;
  }

  @override
  Future<bool> openAppSettings() async {
    calls.add('openAppSettings');
    return true;
  }

  @override
  Future<Position?> getLastKnownPosition({
    bool forceLocationManager = false,
  }) async {
    return Position(
      latitude: 45.44,
      longitude: 25.45,
      timestamp: DateTime.utc(2026, 11, 20, 9, 0),
      accuracy: 5,
      altitude: 1400,
      altitudeAccuracy: 5,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
  }
}

class _ValhallaAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      '{"maneuvers":[{"instruction":"Head north","length":1.2,"time":600,"beginShapeIndex":0,"endShapeIndex":1,"type":1}],"shape":"_p~iF~ps|U_ulLnnqC"}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _NoDownloads extends DownloadingTrailIds {
  @override
  Set<String> build() => {};

  @override
  Future<void> download(Trail trail, {bool silent = false}) async {}
}

class _FakeTrailLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _FakeSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

Trail _makeTrail() {
  final gpx = Gpx()
    ..trks = [
      Trk(
        trksegs: [
          Trkseg(
            trkpts: [
              Wpt(lat: 45.40, lon: 25.40, ele: 1200),
              Wpt(lat: 45.45, lon: 25.48, ele: 1800),
            ],
          ),
        ],
      ),
    ];
  return Trail.mock().copyWith(
    id: 'trail1234567890',
    name: 'Jepii Mici',
    minLon: 25.40,
    minLat: 45.40,
    maxLon: 25.48,
    maxLat: 45.45,
    expand: TrailExpand(gpx: gpx),
  );
}

/// `testWidgets` that clears the platform override inside the test body: the
/// binding checks foundation debug variables before tearDown runs.
void accuracyTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) {
  testWidgets(description, (tester) async {
    try {
      await body(tester);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}

void main() {
  late GeolocatorPlatform previousGeolocator;
  final en = lookupAppLocalizations(const Locale('en'));

  setUp(() {
    previousGeolocator = GeolocatorPlatform.instance;
  });

  tearDown(() {
    GeolocatorPlatform.instance = previousGeolocator;
    debugDefaultTargetPlatformOverride = null;
  });

  Future<void> pumpAndStart(
    WidgetTester tester,
    _FakeGeolocator geolocator, {
    TargetPlatform platform = TargetPlatform.iOS,
  }) async {
    GeolocatorPlatform.instance = geolocator;
    debugDefaultTargetPlatformOverride = platform;
    final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
      ..httpClientAdapter = _ValhallaAdapter();
    final trail = _makeTrail();
    final router = GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, state) => Consumer(
            builder: (context, ref, _) => Scaffold(
              body: TextButton(
                onPressed: () =>
                    launchNavigation(context: context, ref: ref, trail: trail),
                child: const Text('start-nav'),
              ),
            ),
          ),
        ),
        GoRoute(
          path: '/trail/:id/navigate',
          builder: (context, state) => const Scaffold(body: Text('NAVIGATING')),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(dio),
          subcategoryProvider.overrideWith(_FakeSubcategories.new),
          trailLibraryProvider.overrideWith(_FakeTrailLibrary.new),
          downloadingTrailIdsProvider.overrideWith(_NoDownloads.new),
        ],
        child: MaterialApp.router(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('start-nav'));
    await tester.pumpAndSettle();
  }

  accuracyTest('precise location shows no dialog and starts navigation', (
    tester,
  ) async {
    final geo = _FakeGeolocator(LocationAccuracyStatus.precise);
    await pumpAndStart(tester, geo);

    expect(find.text(en.approx_location_title), findsNothing);
    expect(find.text('NAVIGATING'), findsOneWidget);
    expect(geo.calls, isEmpty);
  });

  accuracyTest('an unsupported accuracy query does not block navigation', (
    tester,
  ) async {
    // The base platform throws UnimplementedError for getLocationAccuracy.
    final geo = _ThrowingAccuracyGeolocator();
    await pumpAndStart(tester, geo);

    expect(find.text(en.approx_location_title), findsNothing);
    expect(find.text('NAVIGATING'), findsOneWidget);
  });

  accuracyTest('reduced accuracy: "Continue anyway" starts navigation', (
    tester,
  ) async {
    final geo = _FakeGeolocator(LocationAccuracyStatus.reduced);
    await pumpAndStart(tester, geo);

    expect(find.text(en.approx_location_title), findsOneWidget);
    expect(find.text(en.approx_location_body), findsOneWidget);
    expect(find.text('NAVIGATING'), findsNothing);

    await tester.tap(find.text(en.approx_location_continue));
    await tester.pumpAndSettle();

    expect(find.text(en.approx_location_title), findsNothing);
    expect(find.text('NAVIGATING'), findsOneWidget);
    expect(geo.calls, isEmpty);
  });

  accuracyTest('reduced accuracy on iOS: enable asks for temporary full '
      'accuracy, then navigation starts', (tester) async {
    final geo = _FakeGeolocator(LocationAccuracyStatus.reduced);
    await pumpAndStart(tester, geo);

    await tester.tap(find.text(en.approx_location_enable));
    await tester.pumpAndSettle();

    expect(geo.calls, ['temporaryFullAccuracy:NavigationPreciseLocation']);
    expect(find.text('NAVIGATING'), findsOneWidget);
  });

  accuracyTest('reduced accuracy on Android: enable opens app settings', (
    tester,
  ) async {
    final geo = _FakeGeolocator(LocationAccuracyStatus.reduced);
    await pumpAndStart(tester, geo, platform: TargetPlatform.android);

    await tester.tap(find.text(en.approx_location_enable));
    await tester.pumpAndSettle();

    expect(geo.calls, ['openAppSettings']);
    expect(find.text('NAVIGATING'), findsOneWidget);
  });

  accuracyTest('reduced accuracy: dismissing the dialog still continues', (
    tester,
  ) async {
    final geo = _FakeGeolocator(LocationAccuracyStatus.reduced);
    await pumpAndStart(tester, geo);

    await tester.tapAt(const Offset(2, 2)); // barrier
    await tester.pumpAndSettle();

    expect(find.text('NAVIGATING'), findsOneWidget);
  });
}

class _ThrowingAccuracyGeolocator extends _FakeGeolocator {
  _ThrowingAccuracyGeolocator() : super(LocationAccuracyStatus.precise);

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      throw UnimplementedError();
}
