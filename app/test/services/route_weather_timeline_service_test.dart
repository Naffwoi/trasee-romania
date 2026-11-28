import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/route_weather_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/route_weather_timeline_service.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart'
    show FitnessPaceLevel;

class _FakeOpenMeteoAdapter implements HttpClientAdapter {
  _FakeOpenMeteoAdapter({
    this.payloadBuilder,
    this.throwOffline = false,
  });

  final Map<String, Object?> Function(RequestOptions options)? payloadBuilder;
  final bool throwOffline;

  int requestCount = 0;
  final List<RequestOptions> requests = [];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    requests.add(options);
    if (throwOffline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'Offline',
      );
    }
    final payload = payloadBuilder!(options);
    return ResponseBody.fromString(
      jsonEncode(payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Builds a ~16 km synthetic Carpathian route (`33` points, ~500 m spacing)
/// rising from `850 m` at start to `2100 m` at ~9.5 km (index 19), then
/// descending to `900 m` at ~16.0 km.
List<({double lat, double lon, double? ele})> _build16kmPeakRoute() {
  // At 45.40 N, 1 deg lon ~= 78,200 m -> 500 m ~= 0.006394 deg lon.
  const startLat = 45.4000;
  const startLon = 25.4000;
  const stepLon = 500.0 / 78200.0;
  const totalSteps = 32; // 33 points -> ~16.0 km
  const peakIdx = 19; // 9.5 km

  return List.generate(totalSteps + 1, (i) {
    final double ele;
    if (i <= peakIdx) {
      ele = 850.0 + (2100.0 - 850.0) * (i / peakIdx);
    } else {
      ele = 2100.0 - (2100.0 - 900.0) * ((i - peakIdx) / (totalSteps - peakIdx));
    }
    return (lat: startLat, lon: startLon + i * stepLon, ele: ele);
  });
}

Map<String, Object?> _openMeteoPayloadForUtcDate(
  DateTime dateUtc, {
  double gridElevationM = 900.0,
}) {
  final dayStart = DateTime.utc(dateUtc.year, dateUtc.month, dateUtc.day);
  final times = <String>[];
  final temps = <double>[];
  final winds = <double>[];
  final precips = <int>[];
  final codes = <int>[];

  for (var h = 0; h < 48; h++) {
    final t = dayStart.add(Duration(hours: h));
    final iso =
        '${t.year.toString().padLeft(4, '0')}-'
        '${t.month.toString().padLeft(2, '0')}-'
        '${t.day.toString().padLeft(2, '0')}T'
        '${t.hour.toString().padLeft(2, '0')}:00';
    times.add(iso);
    // Distinct per-hour values so hourly selection can be verified cleanly.
    temps.add(10.0 + (h % 24) * 0.5);
    winds.add(15.0 + (h % 24) * 1.0);
    precips.add(((h % 24) * 5).clamp(0, 95));
    codes.add(h % 24 >= 13 ? 61 : 1);
  }

  return <String, Object?>{
    'latitude': 45.4,
    'longitude': 25.52,
    'elevation': gridElevationM,
    'utc_offset_seconds': 0,
    'hourly': <String, Object?>{
      'time': times,
      'temperature_2m': temps,
      'wind_speed_10m': winds,
      'precipitation_probability': precips,
      'weather_code': codes,
    },
  };
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('route_weather_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('RouteWeatherTimelineService', () {
    test(
      'computes 4 checkpoints (start, ~35% mid, 2100m peak, finish) and scales arrival times by FitnessPaceLevel.relaxed (1.28x)',
      () async {
        final route = _build16kmPeakRoute();
        final dep = DateTime.utc(2026, 6, 15, 8, 0);
        final adapter = _FakeOpenMeteoAdapter(
          payloadBuilder: (_) => _openMeteoPayloadForUtcDate(dep),
        );
        final dio = Dio()..httpClientAdapter = adapter;
        final service = RouteWeatherTimelineService(
          dio: dio,
          cacheDirProvider: () async => tempDir,
          clock: () => dep,
        );

        final moderate = await service.buildTimeline(
          points: route,
          departureTime: dep,
          paceLevel: FitnessPaceLevel.moderate,
          baseDuration: const Duration(hours: 5),
        );
        final relaxed = await service.buildTimeline(
          points: route,
          departureTime: dep,
          paceLevel: FitnessPaceLevel.relaxed,
          baseDuration: const Duration(hours: 5),
        );

        expect(relaxed.isOfflineFallback, isFalse);
        expect(relaxed.checkpoints.map((c) => c.labelKey).toList(), [
          'start',
          'mid',
          'peak',
          'finish',
        ]);

        final start = relaxed.checkpoints[0];
        final mid = relaxed.checkpoints[1];
        final peak = relaxed.checkpoints[2];
        final finish = relaxed.checkpoints[3];

        expect(start.distanceM, 0.0);
        expect(start.estimatedTime, dep);
        expect(start.elevationM, closeTo(850.0, 1.0));

        expect(finish.distanceM, closeTo(16000.0, 150.0));
        expect(mid.distanceM / finish.distanceM, closeTo(0.35, 0.03));

        expect(peak.elevationM, closeTo(2100.0, 0.5));
        expect(peak.distanceM, closeTo(9500.0, 150.0));

        // 5h * 1.28 = 6h24m -> 08:00 + 6h24m = 14:24.
        expect(finish.estimatedTime, DateTime.utc(2026, 6, 15, 14, 24));

        // Verify relaxed shifts every non-start checkpoint duration by 1.28x.
        for (var i = 1; i < 4; i++) {
          final modSec = moderate.checkpoints[i].estimatedTime
              .difference(dep)
              .inSeconds;
          final relSec = relaxed.checkpoints[i].estimatedTime
              .difference(dep)
              .inSeconds;
          expect(relSec / modSec, closeTo(1.28, 0.01));
        }

        // Verify pure Tobler mode (no baseDuration override) also shifts 1.28x.
        final toblerMod = await service.buildTimeline(
          points: route,
          departureTime: dep,
          paceLevel: FitnessPaceLevel.moderate,
        );
        final toblerRel = await service.buildTimeline(
          points: route,
          departureTime: dep,
          paceLevel: FitnessPaceLevel.relaxed,
        );
        final toblerModSec = toblerMod.checkpoints.last.estimatedTime
            .difference(dep)
            .inSeconds;
        final toblerRelSec = toblerRel.checkpoints.last.estimatedTime
            .difference(dep)
            .inSeconds;
        expect(toblerModSec, greaterThan(3600));
        expect(toblerRelSec / toblerModSec, closeTo(1.28, 0.01));
      },
    );

    test(
      'picks highest elevation accurately on monotonic ascending route without collapsing 4 checkpoints',
      () async {
        final ascending = List.generate(11, (i) {
          return (
            lat: 45.40,
            lon: 25.40 + i * (1000.0 / 78200.0),
            ele: 900.0 + i * 130.0, // monotonic up to 2200 m at last point
          );
        });
        final dep = DateTime.utc(2026, 7, 1, 9, 0);
        final service = RouteWeatherTimelineService(
          dio: Dio()
            ..httpClientAdapter = _FakeOpenMeteoAdapter(throwOffline: true),
          cacheDirProvider: () async => tempDir,
          clock: () => dep,
        );

        final tl = await service.buildTimeline(
          points: ascending,
          departureTime: dep,
        );
        expect(tl.checkpoints.length, 4);
        expect(tl.checkpoints[2].labelKey, 'peak');
        expect(tl.checkpoints[2].elevationM, closeTo(2200.0, 0.5));
        expect(
          tl.checkpoints[2].distanceM,
          closeTo(tl.checkpoints[3].distanceM, 0.1),
        );
      },
    );

    test(
      'defaultDepartureTime returns now before 18:00 and tomorrow 07:00 from 18:00 onward',
      () {
        final morning = DateTime(2026, 6, 15, 11, 25);
        expect(
          RouteWeatherTimelineService.defaultDepartureTime(morning),
          morning,
        );

        final evening = DateTime(2026, 6, 15, 18, 10);
        expect(
          RouteWeatherTimelineService.defaultDepartureTime(evening),
          DateTime(2026, 6, 16, 7, 0),
        );
      },
    );

    test(
      'applies -0.65 C / 100 m lapse-rate adjustment, selects hourly slots, and hits 6h disk cache within 30-min bucket with zero duplicate HTTP calls',
      () async {
        final route = _build16kmPeakRoute();
        final dep1 = DateTime.utc(2026, 6, 15, 8, 5);
        var now = dep1;

        final adapter = _FakeOpenMeteoAdapter(
          payloadBuilder: (_) => _openMeteoPayloadForUtcDate(
            dep1,
            gridElevationM: 900.0,
          ),
        );
        final dio = Dio()..httpClientAdapter = adapter;

        final service1 = RouteWeatherTimelineService(
          dio: dio,
          cacheDirProvider: () async => tempDir,
          clock: () => now,
        );

        final first = await service1.buildTimeline(
          points: route,
          departureTime: dep1,
          paceLevel: FitnessPaceLevel.relaxed,
          baseDuration: const Duration(hours: 5),
        );

        expect(adapter.requestCount, 1);
        expect(first.isOfflineFallback, isFalse);

        // At 08:05 (~08:00 slot): raw temp = 14.0, wind = 23.0, precip = 40, code = 1.
        // Start ele = 850 m vs grid 900 m -> +0.325 C -> ~14.3 C.
        final startCp = first.checkpoints[0];
        expect(startCp.windKmh, 23.0);
        expect(startCp.precipProbabilityPct, 40);
        expect(startCp.weatherCode, 1);
        expect(
          startCp.temperatureC,
          closeTo(14.0 - 0.65 * ((850.0 - 900.0) / 100.0), 0.15),
        );

        // Peak at 2100 m (+1200 m above 900 m grid) arrives around ~12:00 UTC:
        // Raw 12:00 slot temp = 16.0 C -> lapse adjusted = 16.0 - 7.8 = 8.2 C.
        final peakCp = first.checkpoints[2];
        final peakSlotHour = peakCp.estimatedTime.minute >= 30
            ? peakCp.estimatedTime.hour + 1
            : peakCp.estimatedTime.hour;
        final expectedPeakRawTemp = 10.0 + peakSlotHour * 0.5;
        expect(
          peakCp.temperatureC,
          closeTo(expectedPeakRawTemp - 0.65 * ((2100.0 - 900.0) / 100.0), 0.15),
        );

        // Verify cache file was written atomically to route_weather_cache.json.
        final cacheFile = File(
          '${tempDir.path}/${RouteWeatherTimelineService.cacheFileName}',
        );
        expect(await cacheFile.exists(), isTrue);

        // 2nd call 1h later (within 6h TTL), departure shifted to 08:22 (same 30m bucket 08:00),
        // using a BRAND-NEW service instance pointing to the same disk cache!
        now = dep1.add(const Duration(hours: 1));
        final service2 = RouteWeatherTimelineService(
          dio: dio,
          cacheDirProvider: () async => tempDir,
          clock: () => now,
        );
        final second = await service2.buildTimeline(
          points: route,
          departureTime: DateTime.utc(2026, 6, 15, 8, 22),
          paceLevel: FitnessPaceLevel.relaxed,
          baseDuration: const Duration(hours: 5),
        );

        expect(adapter.requestCount, 1); // ZERO duplicate HTTP calls!
        expect(second.isOfflineFallback, isFalse);
        expect(
          second.checkpoints.last.estimatedTime,
          DateTime.utc(2026, 6, 15, 14, 46),
        );

        // 3rd call after > 6 hours TTL -> expires cache and performs new HTTP request.
        now = dep1.add(const Duration(hours: 6, minutes: 5));
        await service2.buildTimeline(
          points: route,
          departureTime: dep1,
          paceLevel: FitnessPaceLevel.relaxed,
          baseDuration: const Duration(hours: 5),
        );
        expect(adapter.requestCount, 2);
      },
    );

    test(
      'offline fallback returns isOfflineFallback=true with non-null elevationM, estimatedTime, and accurate isAfterRidgeSunset from RidgeSunsetCalculator',
      () async {
        // Western ridge at lon < 25.478 casts early afternoon ridge shade on trail at lon 25.50.
        final dem = DemTileGrid(
          customSampler: (lat, lon) => lon < 25.478 ? 2200.0 : 1150.0,
        );
        final trail = List.generate(
          21,
          (i) => (
            lat: 45.44 + i * 0.0036,
            lon: 25.50,
            ele: 1150.0 + i * 15.0,
          ),
        );
        final dep = DateTime.utc(2026, 11, 18, 11, 0);
        final adapter = _FakeOpenMeteoAdapter(throwOffline: true);
        final service = RouteWeatherTimelineService(
          dio: Dio()..httpClientAdapter = adapter,
          cacheDirProvider: () async => tempDir,
          clock: () => dep,
          demGrid: dem,
        );

        final tl = await service.buildTimeline(
          points: trail,
          departureTime: dep,
          baseDuration: const Duration(hours: 3),
        );

        expect(tl.isOfflineFallback, isTrue);
        expect(tl.checkpoints.length, 4);

        for (final cp in tl.checkpoints) {
          expect(cp.elevationM, isNotNull);
          expect(cp.elevationM.isFinite, isTrue);
          expect(cp.estimatedTime, isNotNull);
          expect(cp.temperatureC, isNull);
          expect(cp.windKmh, isNull);
          expect(cp.precipProbabilityPct, isNull);
          expect(cp.ridgeSunset, isNotNull);
        }

        // Start at 11:00 UTC is well before ridge sunset (~13:15 UTC).
        expect(tl.checkpoints.first.isAfterRidgeSunset, isFalse);
        // Finish at 14:00 UTC is AFTER early western-ridge sunset (~13:15 UTC)
        // even though astronomical sunset is ~14:45 UTC!
        expect(tl.checkpoints.last.isAfterRidgeSunset, isTrue);
      },
    );

    test(
      'handles missing elevations without spurious lapse-rate shift and recovers from corrupt cache JSON',
      () async {
        final noEleRoute = <WeatherPoint>[
          (lat: 45.4000, lon: 25.4000, ele: null),
          (lat: 45.4000, lon: 25.4500, ele: null),
          (lat: 45.4000, lon: 25.5000, ele: null),
        ];
        final dep = DateTime.utc(2026, 6, 15, 8, 0);
        await File(
          '${tempDir.path}/${RouteWeatherTimelineService.cacheFileName}',
        ).writeAsString('{corrupt-json');

        final adapter = _FakeOpenMeteoAdapter(
          payloadBuilder: (_) => _openMeteoPayloadForUtcDate(
            dep,
            gridElevationM: 900.0,
          ),
        );
        final service = RouteWeatherTimelineService(
          dio: Dio()..httpClientAdapter = adapter,
          cacheDirProvider: () async => tempDir,
          clock: () => dep,
        );

        final tl = await service.buildTimeline(
          points: noEleRoute,
          departureTime: dep,
        );
        expect(adapter.requestCount, 1);
        expect(tl.isOfflineFallback, isFalse);
        // Raw 08:00 temp is 14.0 C — must NOT be warmed by 900 m * 0.65 C/100m.
        expect(tl.checkpoints.first.elevationM, 0.0);
        expect(tl.checkpoints.first.temperatureC, 14.0);
      },
    );
  });

  group('RouteWeatherStrip widget', () {
    Widget wrapStrip({
      required Widget child,
      Locale locale = const Locale('en'),
    }) {
      return ProviderScope(
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          home: Scaffold(
            body: SingleChildScrollView(
              child: SizedBox(width: 320, child: child),
            ),
          ),
        ),
      );
    }

    Future<void> pumpAsyncIo(WidgetTester tester) async {
      for (var i = 0; i < 15; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 15)),
        );
        await tester.pump(const Duration(milliseconds: 10));
      }
      await tester.pumpAndSettle();
    }

    testWidgets(
      'renders online forecast cleanly at small width (320px) and updates on Tomorrow chip tap',
      (tester) async {
        final route = _build16kmPeakRoute();
        final fixedNow = DateTime.utc(2026, 6, 15, 9, 0);
        final adapter = _FakeOpenMeteoAdapter(
          payloadBuilder: (_) => _openMeteoPayloadForUtcDate(
            fixedNow,
            gridElevationM: 900.0,
          ),
        );
        final service = RouteWeatherTimelineService(
          dio: Dio()..httpClientAdapter = adapter,
          cacheDirProvider: () async => tempDir,
          clock: () => fixedNow,
        );

        await tester.pumpWidget(
          wrapStrip(
            locale: const Locale('en'),
            child: RouteWeatherStrip(
              points: route,
              service: service,
              paceLevel: FitnessPaceLevel.moderate,
              baseDuration: const Duration(hours: 5),
              clock: () => fixedNow,
            ),
          ),
        );
        await pumpAsyncIo(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('Weather along route'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('route-weather-offline-banner')),
          findsNothing,
        );
        expect(find.byKey(const ValueKey('route-weather-card-start')), findsOneWidget);
        expect(find.byKey(const ValueKey('route-weather-card-mid')), findsOneWidget);
        expect(find.byKey(const ValueKey('route-weather-card-peak')), findsOneWidget);
        expect(find.byKey(const ValueKey('route-weather-card-finish')), findsOneWidget);
        expect(find.text('Start'), findsOneWidget);
        expect(find.text('Mid'), findsOneWidget);
        expect(find.text('High point'), findsOneWidget);
        expect(find.text('Finish'), findsOneWidget);
        expect(find.textContaining('2 100 m'), findsOneWidget);
        expect(find.textContaining('km/h'), findsNWidgets(4));
        expect(find.textContaining('%'), findsNWidgets(4));
        expect(find.text('Now'), findsOneWidget);
        expect(find.text('Tomorrow 07:00'), findsOneWidget);

        // Tap Tomorrow 07:00 chip -> triggers reload for 07:00 departure.
        await tester.tap(
          find.byKey(const ValueKey('route-weather-chip-tomorrow')),
        );
        await pumpAsyncIo(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('07:00'), findsWidgets);
        expect(find.text('12:00'), findsWidgets);
      },
    );

    testWidgets(
      'renders calm offline fallback banner and sunset danger highlight cleanly at small width in RO locale',
      (tester) async {
        final route = _build16kmPeakRoute();
        final lateDep = DateTime.utc(2026, 11, 18, 13, 30);
        final service = RouteWeatherTimelineService(
          dio: Dio()
            ..httpClientAdapter = _FakeOpenMeteoAdapter(throwOffline: true),
          cacheDirProvider: () async => tempDir,
          clock: () => lateDep,
        );

        await tester.pumpWidget(
          wrapStrip(
            locale: const Locale('ro'),
            child: RouteWeatherStrip(
              points: route,
              service: service,
              paceLevel: FitnessPaceLevel.moderate,
              baseDuration: const Duration(hours: 5),
              clock: () => lateDep,
              initialDepartureTime: lateDep,
            ),
          ),
        );
        await pumpAsyncIo(tester);
        expect(tester.takeException(), isNull);
        expect(find.text('Vremea pe traseu'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('route-weather-offline-banner')),
          findsOneWidget,
        );
        expect(
          find.text(
            'Fără semnal: afișăm altitudinea și orele estimate până la apus.',
          ),
          findsOneWidget,
        );
        expect(find.text('Start'), findsOneWidget);
        expect(find.text('Mijloc'), findsOneWidget);
        expect(find.text('Altitudine max.'), findsOneWidget);
        expect(find.text('Final'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('route-weather-sunset-danger-finish')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'short points (< 2) hides strip cleanly and custom time picker updates departure time',
      (tester) async {
        await tester.pumpWidget(
          wrapStrip(
            locale: const Locale('en'),
            child: const RouteWeatherStrip(
              points: [(lat: 45.4, lon: 25.4, ele: 900.0)],
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('route-weather-strip')),
          findsNothing,
        );

        final route = _build16kmPeakRoute();
        final fixedNow = DateTime.utc(2026, 6, 15, 8, 0);
        final service = RouteWeatherTimelineService(
          dio: Dio()
            ..httpClientAdapter = _FakeOpenMeteoAdapter(
              payloadBuilder: (_) => _openMeteoPayloadForUtcDate(fixedNow),
            ),
          cacheDirProvider: () async => tempDir,
          clock: () => fixedNow,
        );

        await tester.pumpWidget(
          wrapStrip(
            locale: const Locale('en'),
            child: RouteWeatherStrip(
              key: const ValueKey('custom-picker-strip'),
              points: route,
              service: service,
              paceLevel: FitnessPaceLevel.moderate,
              baseDuration: const Duration(hours: 5),
              clock: () => fixedNow,
            ),
          ),
        );
        await pumpAsyncIo(tester);

        expect(find.text('Pick time'), findsOneWidget);
        await tester.tap(
          find.byKey(const ValueKey('route-weather-chip-pick-time')),
        );
        await tester.pumpAndSettle();

        // Confirm time picker dialog -> switches chip label from Pick time to 08:00.
        await tester.tap(find.text('OK'));
        await pumpAsyncIo(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('Pick time'), findsNothing);
        expect(find.text('08:00'), findsWidgets);
      },
    );
  });

  group('RouteWeatherTimelineService PLAN-11 bounded cache & atomic I/O', () {
    test('bounds _memoryCache to 32 entries, supports clearMemoryCache, and leaves no .tmp files', () async {
      final tmpDir = await Directory.systemTemp.createTemp('weather_plan11_');
      addTearDown(() async {
        if (await tmpDir.exists()) {
          await tmpDir.delete(recursive: true);
        }
      });

      final now = DateTime.utc(2026, 7, 15, 8, 0);
      final adapter = _FakeOpenMeteoAdapter(
        payloadBuilder: (_) => _openMeteoPayloadForUtcDate(now),
      );
      final dio = Dio()..httpClientAdapter = adapter;
      final service = RouteWeatherTimelineService(
        dio: dio,
        cacheDirProvider: () async => tmpDir,
        clock: () => now,
      );

      for (var i = 0; i < 40; i++) {
        final lat = 44.0 + i * 0.1;
        await service.buildTimeline(
          points: [
            (lat: lat, lon: 25.0, ele: 900.0),
            (lat: lat + 0.01, lon: 25.01, ele: 1500.0),
          ],
          departureTime: now,
        );
      }

      expect(service.memoryCacheLength, 32);
      final files = await tmpDir.list().toList();
      expect(
        files.where((f) => f.path.contains('.tmp')),
        isEmpty,
        reason: 'atomicWriteString must not leave orphan .tmp files',
      );

      service.clearMemoryCache();
      expect(service.memoryCacheLength, 0);
    });
  });
}
