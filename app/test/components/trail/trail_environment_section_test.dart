import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trail_environment_section.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/api_provider.dart';

class _EnvAdapter implements HttpClientAdapter {
  _EnvAdapter(this._payload);
  final Map<String, Object?> _payload;
  Map<String, dynamic>? lastQueryParams;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    lastQueryParams = options.queryParameters;
    return ResponseBody.fromString(
      jsonEncode(_payload),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _DelayedAdapter implements HttpClientAdapter {
  _DelayedAdapter(this._byTopEle);
  final Map<String, (Map<String, Object?>, Future<void>?)> _byTopEle;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final entry = _byTopEle[options.queryParameters['topEle']]!;
    if (entry.$2 != null) await entry.$2;
    return ResponseBody.fromString(
      jsonEncode(entry.$1),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _fullEnvPayload({
  double rain3dMm = 12.0,
  int peak = 52,
}) => {
  'weather': {
    'elevationM': 2505,
    'temperatureC': 3.2,
    'apparentTempC': -2.0,
    'windGustsKmh': 45,
    'ridgeWindPeakKmh': peak,
    'ridgeWindSeverity': 'warning',
    'freezingLevelM': 2100,
    'freezingOnTrail': true,
    'snowDepthCm': 10,
    'thunderstormRisk': true,
    'attribution': 'Open-Meteo',
    'rain3dMm': rain3dMm,
    'sunset': '2026-11-20T16:44:00+02:00',
    'atArrival': {
      'time': '2026-11-20T13:00',
      'temperatureC': 1.8,
      'ridgeWindKmh': 48.0,
      'precipProbability': 35,
      'weatherCode': 61,
    },
    'daily': [
      {'date': '2026-11-20', 'weatherCode': 0, 'tMaxC': 4, 'tMinC': -2, 'precipMm': 0},
      {'date': '2026-11-21', 'weatherCode': 2, 'tMaxC': 3, 'tMinC': -3, 'precipMm': 1},
      {'date': '2026-11-22', 'weatherCode': 61, 'tMaxC': 1, 'tMinC': -4, 'precipMm': 6},
      {'date': '2026-11-23', 'weatherCode': 71, 'tMaxC': -1, 'tMinC': -7, 'precipMm': 4},
      {'date': '2026-11-24', 'weatherCode': 95, 'tMaxC': 0, 'tMinC': -5, 'precipMm': 8},
      {'date': '2026-11-25', 'weatherCode': 45, 'tMaxC': 2, 'tMinC': -3, 'precipMm': 0},
      {'date': '2026-11-26', 'weatherCode': 1, 'tMaxC': 5, 'tMinC': -1, 'precipMm': 0},
    ],
  },
  'gorgeFlood': {
    'forecastPeakM3s': 14.2,
    'ratioToMedian': 2.4,
    'warning': true,
    'severity': 'warning',
  },
  'hazards': const [],
};

void main() {
  testWidgets(
    'TrailEnvironmentSection passes arriveAt/topEle/topLat/topLon, renders RO weather lines & 7-day strip, and has ZERO RO words under EN locale',
    (tester) async {
      final adapter = _EnvAdapter(_fullEnvPayload(rain3dMm: 12.0));
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: Scaffold(
              body: TrailEnvironmentSection(
                trailId: 'trail-env-1',
                arriveAt: DateTime.utc(2026, 11, 20, 11, 0),
                topEle: 2505,
                topLat: 45.4458,
                topLon: 25.4563,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.lastQueryParams?['arriveAt'], isNotNull);
      expect(adapter.lastQueryParams?['topEle'], '2505.0');
      expect(adapter.lastQueryParams?['topLat'], '45.445800');
      expect(adapter.lastQueryParams?['topLon'], '25.456300');

      expect(find.text('Weather on the trail'), findsOneWidget);
      expect(
        find.text('At the top at 13:00: 2° · rain 35%'),
        findsOneWidget,
      );
      expect(find.text('Ridge wind 52 km/h'), findsOneWidget);
      expect(find.text('Sunset 16:44'), findsOneWidget);
      expect(find.text('Likely mud: 12 mm of rain in 3 days'), findsOneWidget);
      expect(find.text('Storm risk'), findsOneWidget);
      expect(find.text('High water in the gorge (2.4×)'), findsOneWidget);

      // Assert ZERO hardcoded Romanian words in the rendered Text widgets under EN locale!
      final allTexts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .join(' ');
      for (final roWord in const [
        'Resimțită',
        'Vânt',
        'creastă',
        'Zăpadă',
        'furtună',
        'Debit',
        'chei',
        'Apus',
        'Noroi',
        'ploaie',
      ]) {
        expect(
          allTexts.toLowerCase(),
          isNot(contains(roWord.toLowerCase())),
          reason: 'Found hardcoded RO word "$roWord" under EN locale',
        );
      }
    },
  );

  testWidgets('TrailEnvironmentSection hides mud line when rain3dMm < 5', (
    tester,
  ) async {
    final adapter = _EnvAdapter(_fullEnvPayload(rain3dMm: 3.2));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
      ..httpClientAdapter = adapter;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(dio)],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: const Scaffold(
            body: TrailEnvironmentSection(trailId: 'trail-env-2'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Vremea pe traseu'), findsOneWidget);
    expect(find.textContaining('Noroi probabil'), findsNothing);
  });

  testWidgets(
    'renders interpolated ridge wind with gusts at arrival time and optional stronger-later line (RO & EN)',
    (tester) async {
      final payload = <String, Object?>{
        'weather': {
          'elevationM': 2505,
          'temperatureC': -2.0,
          'apparentTempC': -9.0,
          'windGustsKmh': 46,
          'ridgeWindPeakKmh': 60.0,
          'ridgeWindNowKmh': 42.0,
          'ridgeGustNowKmh': 44.0,
          'ridgeWindPeakTime': '17:00',
          'ridgeWindSeverity': 'warning',
          'freezingLevelM': 1800,
          'freezingOnTrail': true,
          'snowDepthCm': 15,
          'thunderstormRisk': false,
          'attribution': 'Open-Meteo',
          'atArrival': {
            'time': '2026-11-20T14:00:00+02:00',
            'temperatureC': -3.0,
            'ridgeWindKmh': 45.2,
            'ridgeGustKmh': 46.0,
            'precipProbability': 0,
            'weatherCode': 2,
          },
        },
        'hazards': const [],
      };
      final adapter = _EnvAdapter(payload);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: Scaffold(
              body: TrailEnvironmentSection(
                trailId: 'trail-omu',
                topEle: 2505,
                topLat: 45.4458,
                topLon: 25.4563,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Sus la 14:00: -3° · ploaie 0%'), findsOneWidget);
      expect(
        find.text('Vânt pe creastă la 14:00: 45 km/h, rafale 46'),
        findsOneWidget,
      );
      expect(find.text('Mai tare la 17:00: 60 km/h'), findsOneWidget);

      // Re-render under EN locale to verify English phrasing.
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: Scaffold(
              body: TrailEnvironmentSection(
                trailId: 'trail-omu',
                topEle: 2505,
                topLat: 45.4458,
                topLon: 25.4563,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('At the top at 14:00: -3° · rain 0%'), findsOneWidget);
      expect(
        find.text('Ridge wind at 14:00: 45 km/h, gusts 46'),
        findsOneWidget,
      );
      expect(find.text('Stronger at 17:00: 60 km/h'), findsOneWidget);
    },
  );

  testWidgets(
    'without atArrival uses ridgeWindNowKmh/ridgeGustNowKmh with current hour, omits stronger-later when empty, and sends top coords without arriveAt',
    (tester) async {
      final payload = <String, Object?>{
        'weather': {
          'elevationM': 2505,
          'temperatureC': -4.0,
          'apparentTempC': -11.0,
          'windGustsKmh': 44,
          'ridgeWindPeakKmh': 44.0,
          'ridgeWindNowKmh': 38.4,
          'ridgeGustNowKmh': 44.0,
          'ridgeWindPeakTime': '',
          'ridgeWindSeverity': 'none',
          'freezingLevelM': 1600,
          'freezingOnTrail': true,
          'snowDepthCm': 15,
          'thunderstormRisk': false,
          'attribution': 'Open-Meteo',
          'atArrival': null,
        },
        'hazards': const [],
      };
      final adapter = _EnvAdapter(payload);
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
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
              body: TrailEnvironmentSection(
                trailId: 'trail-omu-night',
                topEle: 2505,
                topLat: 45.4458,
                topLon: 25.4563,
                clock: () => DateTime(2026, 11, 20, 19, 25),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.lastQueryParams?.containsKey('arriveAt'), isFalse);
      expect(adapter.lastQueryParams?['topEle'], '2505.0');
      expect(adapter.lastQueryParams?['topLat'], '45.445800');
      expect(adapter.lastQueryParams?['topLon'], '25.456300');

      expect(
        find.text('Vânt pe creastă la 19:00: 38 km/h, rafale 44'),
        findsOneWidget,
      );
      expect(find.textContaining('Mai tare'), findsNothing);
    },
  );

  testWidgets(
    'didUpdateWidget reloads when topEle or arriveAt changes (not only null to value)',
    (tester) async {
      final adapter = _EnvAdapter(_fullEnvPayload());
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      Widget buildSection({DateTime? arriveAt, double? topEle}) {
        return ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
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
              body: TrailEnvironmentSection(
                trailId: 'trail-reload',
                arriveAt: arriveAt,
                topEle: topEle,
                topLat: 45.4458,
                topLon: 25.4563,
              ),
            ),
          ),
        );
      }

      await tester.pumpWidget(
        buildSection(
          arriveAt: DateTime.utc(2026, 11, 20, 11, 0),
          topEle: 2100,
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 1);

      // Change topEle only -> must reload.
      await tester.pumpWidget(
        buildSection(
          arriveAt: DateTime.utc(2026, 11, 20, 11, 0),
          topEle: 2505,
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 2);
      expect(adapter.lastQueryParams?['topEle'], '2505.0');

      // Change arriveAt from non-null to a different hour -> must reload.
      await tester.pumpWidget(
        buildSection(
          arriveAt: DateTime.utc(2026, 11, 20, 13, 0),
          topEle: 2505,
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 3);

      // Clear arriveAt (after sunset) -> must reload without arriveAt.
      await tester.pumpWidget(
        buildSection(
          arriveAt: null,
          topEle: 2505,
        ),
      );
      await tester.pumpAndSettle();
      expect(adapter.requestCount, 4);
      expect(adapter.lastQueryParams?.containsKey('arriveAt'), isFalse);
    },
  );

  testWidgets('two builds one minute apart make one request', (tester) async {
    final adapter = _EnvAdapter(_fullEnvPayload());
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
      ..httpClientAdapter = adapter;

    Widget build(DateTime arriveAt) => ProviderScope(
      overrides: [apiProvider.overrideWithValue(dio)],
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
          body: TrailEnvironmentSection(
            trailId: 'trail-minute',
            arriveAt: arriveAt,
            topEle: 2505,
            topLat: 45.4458,
            topLon: 25.4563,
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(DateTime.utc(2026, 11, 20, 11, 1)));
    await tester.pumpAndSettle();
    expect(adapter.requestCount, 1);

    await tester.pumpWidget(build(DateTime.utc(2026, 11, 20, 11, 2)));
    await tester.pumpAndSettle();
    expect(adapter.requestCount, 1);
    expect(adapter.lastQueryParams?['arriveAt'], '2026-11-20T11:00:00.000Z');
  });

  testWidgets('a slower older response does not overwrite the newer one', (
    tester,
  ) async {
    final slow = Completer<void>();
    final adapter = _DelayedAdapter({
      '2100.0': (_fullEnvPayload(peak: 52), slow.future),
      '2505.0': (_fullEnvPayload(peak: 77), null),
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
      ..httpClientAdapter = adapter;

    Widget build(double topEle) => ProviderScope(
      overrides: [apiProvider.overrideWithValue(dio)],
      child: MaterialApp(
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('en'),
        home: Scaffold(
          body: TrailEnvironmentSection(
            trailId: 'trail-race',
            topEle: topEle,
            topLat: 45.4458,
            topLon: 25.4563,
          ),
        ),
      ),
    );

    await tester.pumpWidget(build(2100));
    await tester.pump();
    await tester.pumpWidget(build(2505));
    await tester.pumpAndSettle();
    expect(find.text('Ridge wind 77 km/h'), findsOneWidget);

    slow.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ridge wind 77 km/h'), findsOneWidget);
    expect(find.text('Ridge wind 52 km/h'), findsNothing);
  });

  testWidgets('TrailEnvironmentSection formats gorge ratio with comma in RO locale', (
    tester,
  ) async {
    final adapter = _EnvAdapter(_fullEnvPayload(rain3dMm: 12.0));
    final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
      ..httpClientAdapter = adapter;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(dio)],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: const Scaffold(
            body: TrailEnvironmentSection(trailId: 'trail-env-ro'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Apă mare în chei (2,4×)'), findsOneWidget);
  });

  testWidgets(
    'shows snow precip line instead of mud when temperature is at or below freezing',
    (tester) async {
      final base = _fullEnvPayload(rain3dMm: 8.0);
      final baseWeather = base['weather'] as Map<String, Object?>;
      final subZeroPayload = <String, Object?>{
        ...base,
        'weather': <String, Object?>{
          ...baseWeather,
          'temperatureC': -2.0,
          'freezingOnTrail': true,
          'daily': [
            {
              'date': '2026-11-27',
              'weatherCode': 73,
              'tMaxC': -1.0,
              'tMinC': -6.0,
            },
          ],
        },
      };
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = _EnvAdapter(subZeroPayload);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: Scaffold(
              body: TrailEnvironmentSection(trailId: 'trail-env-snow'),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Zăpadă recentă: 8 mm precipitații în 3 zile'),
        findsOneWidget,
      );
      expect(find.textContaining('Noroi probabil'), findsNothing);
    },
  );
}
