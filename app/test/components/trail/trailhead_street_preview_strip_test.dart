import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trailhead_street_preview_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';

class _StreetPreviewTestAdapter implements HttpClientAdapter {
  _StreetPreviewTestAdapter(this.photos);

  final List<Map<String, dynamic>> photos;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'photos': photos}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RoutingTestAdapter implements HttpClientAdapter {
  _RoutingTestAdapter(this.handler);

  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) =>
    ResponseBody.fromString(
      jsonEncode(body),
      statusCode,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );

class _StubOfflineStatus extends OnlineStatus {
  @override
  bool build() => false;
}

class _StubOnlineStatus extends OnlineStatus {
  @override
  bool build() => true;
}

Widget _localizedHost({
  required Dio dio,
  required Widget child,
  bool online = true,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      apiProvider.overrideWithValue(dio),
      onlineStatusProvider.overrideWith(
        online ? _StubOnlineStatus.new : _StubOfflineStatus.new,
      ),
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
      builder: (context, inner) {
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: data.copyWith(textScaler: TextScaler.linear(textScale)),
          child: inner!,
        );
      },
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  testWidgets(
    'TrailheadStreetPreviewStrip renders attribution and creator under the strip for every source',
    (tester) async {
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = _StreetPreviewTestAdapter([
          {
            'id': 'kv-1',
            'provider': 'kartaview',
            'thumbUrl': 'https://example.com/kv1.jpg',
            'fullUrl': 'https://example.com/kv1_full.jpg',
            'heading': 90,
            'capturedAt': '2025-08-01',
            'distanceM': 25,
            'attribution': '© KartaView contributors (CC BY-SA 4.0)',
            'creator': 'ion_popescu',
          },
          {
            'id': 'mly-2',
            'provider': 'mapillary',
            'thumbUrl': 'https://example.com/mly2.jpg',
            'fullUrl': 'https://example.com/mly2_full.jpg',
            'heading': 180,
            'capturedAt': '2025-09-10',
            'distanceM': 40,
            'attribution': '© Mapillary contributors (CC BY-SA 4.0)',
            'creator': 'ana_munte',
          },
        ]);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: const MaterialApp(
            home: Scaffold(
              body: TrailheadStreetPreviewStrip(lat: 45.52, lon: 25.58),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final creditsFinder = find.byKey(
        const ValueKey('street-preview-attribution'),
      );
      expect(creditsFinder, findsOneWidget);
      final creditsText = tester.widget<Text>(creditsFinder).data ?? '';
      expect(creditsText, contains('© KartaView contributors (CC BY-SA 4.0)'));
      expect(creditsText, contains('ion_popescu'));
      expect(creditsText, contains('© Mapillary contributors (CC BY-SA 4.0)'));
      expect(creditsText, contains('ana_munte'));
    },
  );

  testWidgets(
    'MPL-3: renders hiker start photos before Mapillary, resolves relative URLs, and opens Mapillary pKey on tap',
    (tester) async {
      Uri? launchedUri;
      final adapter = _RoutingTestAdapter((options) async {
        if (options.path == '/trails/trail-1/start-photos') {
          return _jsonResponse({
            'photos': [
              {
                'id': 'sp-hiker-1',
                'trail': 'trail-1',
                'author': 'u1',
                'author_name': 'Ana Pop',
                'photo_url': '/api/v1/files/trail_start_photos/sp-hiker-1/a.jpg',
                'thumb_url':
                    '/api/v1/files/trail_start_photos/sp-hiker-1/a.jpg?thumb=300x300',
                'created': '2026-10-15T08:00:00Z',
                'status': 'visible',
              },
              {
                'id': 'sp-hiker-2',
                'trail': 'trail-1',
                'author': 'u2',
                'author_name': '',
                'photo_url': '/api/v1/files/trail_start_photos/sp-hiker-2/b.jpg',
                'thumb_url':
                    '/api/v1/files/trail_start_photos/sp-hiker-2/b.jpg?thumb=300x300',
                'created': '2026-09-02T10:00:00Z',
                'status': 'visible',
              },
            ],
            'mapillary_start': {
              'image_id': '987654321',
              'lat': 45.52,
              'lon': 25.58,
              'captured_at': '2025-08-14',
              'creator_username': 'mly_user',
            },
            'mapillary_photo': {
              'id': 'mly-987654321',
              'provider': 'mapillary',
              'thumbUrl': 'https://scontent.mapillary.com/987654321.jpg',
              'fullUrl': 'https://scontent.mapillary.com/987654321.jpg',
              'capturedAt': '2025-08-14',
              'distanceM': 18,
              'attribution': '© Mapillary contributors (CC BY-SA 4.0)',
              'creator': 'mly_user',
            },
          });
        }
        return _jsonResponse({'photos': const []});
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _localizedHost(
          dio: dio,
          child: TrailheadStreetPreviewStrip(
            trailId: 'trail-1',
            lat: 45.52,
            lon: 25.58,
            urlLauncher: (uri) async {
              launchedUri = uri;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Should NOT have called fallback /live/street-preview since start-photos returned items.
      expect(
        adapter.requests.map((r) => r.path),
        equals(['/trails/trail-1/start-photos']),
      );

      final hiker0 = find.byKey(const ValueKey('start-photo-hiker-0'));
      final hiker1 = find.byKey(const ValueKey('start-photo-hiker-1'));
      final mapillaryCard = find.byKey(
        const ValueKey('start-photo-mapillary-card'),
      );
      expect(hiker0, findsOneWidget);
      expect(hiker1, findsOneWidget);
      expect(mapillaryCard, findsOneWidget);

      // Hiker photos appear before Mapillary card left-to-right.
      expect(
        tester.getTopLeft(hiker0).dx,
        lessThan(tester.getTopLeft(hiker1).dx),
      );
      expect(
        tester.getTopLeft(hiker1).dx,
        lessThan(tester.getTopLeft(mapillaryCard).dx),
      );

      // Relative /api/v1/... URL resolved cleanly without doubling /api/v1.
      final hiker0Image = tester.widget<Image>(
        find.descendant(of: hiker0, matching: find.byType(Image)).first,
      );
      expect(
        (hiker0Image.image as NetworkImage).url,
        'https://example.com/api/v1/files/trail_start_photos/sp-hiker-1/a.jpg?thumb=300x300',
      );

      // Captions for named hiker, anonymous hiker, and Mapillary.
      expect(find.textContaining('Poză de la Ana Pop ·'), findsOneWidget);
      expect(find.textContaining('Poză de la un drumeț ·'), findsOneWidget);
      expect(
        find.textContaining('Poză de pe Mapillary · mly_user ·'),
        findsOneWidget,
      );

      // Tapping Mapillary card opens https://www.mapillary.com/app/?pKey=987654321
      await tester.ensureVisible(mapillaryCard);
      await tester.tap(mapillaryCard);
      await tester.pumpAndSettle();
      expect(
        launchedUri.toString(),
        'https://www.mapillary.com/app/?pKey=987654321',
      );
    },
  );

  testWidgets(
    'MPL-3: report IconButton is >=48x48 with tooltip, confirms, calls POST report, shows snackbar, and hides when hidden==true',
    (tester) async {
      bool? lastAvailable;
      var reportCallCount = 0;
      final adapter = _RoutingTestAdapter((options) async {
        if (options.path == '/trails/trail-r/start-photos') {
          return _jsonResponse({
            'photos': [
              {
                'id': 'sp-report-1',
                'trail': 'trail-r',
                'author': 'u1',
                'author_name': 'Dan',
                'photo_url': '/api/v1/files/trail_start_photos/sp-report-1/a.jpg',
                'thumb_url':
                    '/api/v1/files/trail_start_photos/sp-report-1/a.jpg?thumb=300x300',
                'created': '2026-10-15T08:00:00Z',
                'status': 'visible',
              },
            ],
          });
        }
        if (options.path == '/trail-start-photos/sp-report-1/report' &&
            options.method == 'POST') {
          reportCallCount++;
          if (reportCallCount == 1) {
            return _jsonResponse({
              'already_reported': false,
              'report_count': 1,
              'status': 'visible',
              'hidden': false,
            }, statusCode: 201);
          }
          if (reportCallCount == 2) {
            return _jsonResponse({
              'already_reported': true,
              'report_count': 1,
              'status': 'visible',
              'hidden': false,
            });
          }
          return _jsonResponse({
            'already_reported': false,
            'report_count': 2,
            'status': 'hidden',
            'hidden': true,
          }, statusCode: 201);
        }
        return _jsonResponse({'photos': const []});
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _localizedHost(
          dio: dio,
          child: TrailheadStreetPreviewStrip(
            trailId: 'trail-r',
            lat: 45.52,
            lon: 25.58,
            onPhotosAvailableChanged: (v) => lastAvailable = v,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(lastAvailable, isTrue);
      final reportBtn = find.byKey(
        const ValueKey('start-photo-report-sp-report-1'),
      );
      expect(reportBtn, findsOneWidget);
      final btnSize = tester.getSize(reportBtn);
      expect(btnSize.width, greaterThanOrEqualTo(48));
      expect(btnSize.height, greaterThanOrEqualTo(48));
      expect(find.byTooltip('Raportează poza'), findsOneWidget);

      // 1st report -> sent snackbar, photo stays visible.
      await tester.tap(reportBtn);
      await tester.pumpAndSettle();
      expect(find.text('Poza nu arată locul de plecare?'), findsOneWidget);
      await tester.tap(
        find.byKey(const ValueKey('start-photo-report-confirm-btn')),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Mulțumim. Raportul a fost înregistrat.'),
        findsOneWidget,
      );
      expect(reportBtn, findsOneWidget);

      // 2nd report -> already reported snackbar.
      await tester.tap(reportBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('start-photo-report-confirm-btn')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Ai raportat deja această poză.'), findsOneWidget);

      // 3rd report -> hidden == true -> photo removed and availability -> false.
      await tester.tap(reportBtn);
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('start-photo-report-confirm-btn')),
      );
      await tester.pumpAndSettle();
      expect(reportBtn, findsNothing);
      expect(lastAvailable, isFalse);
    },
  );

  testWidgets(
    'MPL-3: hides strip and skips network requests when offline',
    (tester) async {
      bool? lastAvailable;
      final adapter = _RoutingTestAdapter((options) async {
        return _jsonResponse({'photos': const []});
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _localizedHost(
          dio: dio,
          online: false,
          child: TrailheadStreetPreviewStrip(
            trailId: 'trail-offline',
            lat: 45.52,
            lon: 25.58,
            onPhotosAvailableChanged: (v) => lastAvailable = v,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.requests, isEmpty);
      expect(lastAvailable, isFalse);
      expect(find.byKey(const ValueKey('start-photo-hiker-0')), findsNothing);
      expect(
        find.byKey(const ValueKey('street-preview-attribution')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'MPL-3: falls back to /live/street-preview with trail_id when start-photos returns 404',
    (tester) async {
      final adapter = _RoutingTestAdapter((options) async {
        if (options.path == '/trails/trail-fb/start-photos') {
          return _jsonResponse({'error': 'not_found'}, statusCode: 404);
        }
        return _jsonResponse({
          'photos': [
            {
              'id': 'kv-fb',
              'provider': 'kartaview',
              'thumbUrl': 'https://example.com/kv_fb.jpg',
              'fullUrl': 'https://example.com/kv_fb_full.jpg',
              'heading': 90,
              'capturedAt': '2025-08-01',
              'distanceM': 30,
              'attribution': '© KartaView contributors (CC BY-SA 4.0)',
              'creator': 'geo_user',
            },
          ],
        });
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _localizedHost(
          dio: dio,
          child: const TrailheadStreetPreviewStrip(
            trailId: 'trail-fb',
            lat: 45.52,
            lon: 25.58,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.requests, hasLength(2));
      expect(adapter.requests[0].path, '/trails/trail-fb/start-photos');
      expect(adapter.requests[1].path, '/live/street-preview');
      expect(adapter.requests[1].queryParameters['trail_id'], 'trail-fb');
      expect(
        find.byKey(const ValueKey('street-preview-attribution')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'MPL-3: zero RenderFlex overflow at 320x568 @ 1.3x with hiker + Mapillary cards',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final adapter = _RoutingTestAdapter((options) async {
        return _jsonResponse({
          'photos': [
            {
              'id': 'sp-narrow-1',
              'trail': 'trail-narrow',
              'author': 'u1',
              'author_name': 'Alexandru Popescu-Ionescu',
              'photo_url': '/api/v1/files/trail_start_photos/sp-narrow-1/a.jpg',
              'thumb_url':
                  '/api/v1/files/trail_start_photos/sp-narrow-1/a.jpg?thumb=300x300',
              'created': '2026-10-15T08:00:00Z',
              'status': 'visible',
            },
          ],
          'mapillary_start': {
            'image_id': '555666777',
            'captured_at': '2025-08-14',
            'creator_username': 'carpathian_explorer',
          },
        });
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _localizedHost(
          dio: dio,
          textScale: 1.3,
          child: const Padding(
            padding: EdgeInsets.all(14),
            child: TrailheadStreetPreviewStrip(
              trailId: 'trail-narrow',
              lat: 45.52,
              lon: 25.58,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('start-photo-hiker-0')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('start-photo-mapillary-card')),
        findsOneWidget,
      );
    },
  );
}
