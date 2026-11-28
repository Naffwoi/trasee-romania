import 'dart:convert';
import 'dart:typed_data';

import 'package:cached_network_image/cached_network_image.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/trail/google_place_photos_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/google_place_photos.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';

class _StubOnlineStatus extends OnlineStatus {
  _StubOnlineStatus(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _RecordingAdapter implements HttpClientAdapter {
  _RecordingAdapter(this._handler);

  final Future<ResponseBody> Function(RequestOptions options) _handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(Map<String, dynamic> body, {int statusCode = 200}) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );
}

Map<String, dynamic> _samplePayloadJson() => <String, dynamic>{
  'configured': true,
  'placeId': 'ChIJyV6mATaFSEcRXZsS1JZGsBI',
  'displayName': 'Casa Zmeului',
  'googleMapsUri': 'https://maps.google.com/?cid=101',
  'rating': 4.9,
  'userRatingCount': 156,
  'photos': [
    {
      'name': 'places/ChIJyV6mATaFSEcRXZsS1JZGsBI/photos/p1',
      'widthPx': 1600,
      'heightPx': 1200,
      'authorName': 'Ion Popescu',
      'authorUri': 'https://maps.google.com/maps/contrib/111',
      'googleMapsUri': 'https://maps.google.com/?cid=101',
      'rating': 4.9,
      'userRatingCount': 156,
      'proxyUrl':
          '/api/v1/trails/trail-1/google-photos/media?name=places%2FChIJyV6mATaFSEcRXZsS1JZGsBI%2Fphotos%2Fp1&maxWidthPx=1200',
    },
    {
      'name': 'places/ChIJyV6mATaFSEcRXZsS1JZGsBI/photos/p2',
      'widthPx': 1200,
      'heightPx': 900,
      'authorName': 'Unsafe Author',
      'authorUri': 'javascript:alert(1)',
      'googleMapsUri': 'data:text/html,evil',
      'proxyUrl':
          '/api/v1/trails/trail-1/google-photos/media?name=places%2FChIJyV6mATaFSEcRXZsS1JZGsBI%2Fphotos%2Fp2&maxWidthPx=1200',
    },
  ],
};

Widget _buildTestHarness({
  required Widget child,
  required Dio dio,
  bool online = true,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      apiProvider.overrideWithValue(dio),
      onlineStatusProvider.overrideWith(() => _StubOnlineStatus(online)),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, widget) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: widget!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: child,
        ),
      ),
    ),
  );
}

void main() {
  group('GooglePlacePhotos DTO & URL helpers', () {
    test('parses payload defensively and preserves photo metadata', () {
      final payload = GooglePlacePhotosPayload.fromJson(_samplePayloadJson());
      expect(payload.configured, isTrue);
      expect(payload.placeId, 'ChIJyV6mATaFSEcRXZsS1JZGsBI');
      expect(payload.displayName, 'Casa Zmeului');
      expect(payload.googleMapsUri, 'https://maps.google.com/?cid=101');
      expect(payload.rating, 4.9);
      expect(payload.userRatingCount, 156);
      expect(payload.photos, hasLength(2));
      expect(payload.photos.first.authorName, 'Ion Popescu');
      expect(payload.photos.first.widthPx, 1600);
      expect(payload.photos.first.heightPx, 1200);

      final malformed = GooglePlacePhotosPayload.fromJson(<String, dynamic>{
        'configured': 'true',
        'rating': 'not-a-number',
        'userRatingCount': 'oops',
        'photos': [
          'invalid-entry',
          {'name': 'missing-proxy'},
          {
            'name': 'places/abc/photos/p1',
            'widthPx': '800',
            'heightPx': 600.4,
            'proxyUrl': '/api/v1/trails/t1/google-photos/media?name=a',
          },
        ],
      });
      expect(malformed.configured, isTrue);
      expect(malformed.rating, isNull);
      expect(malformed.userRatingCount, isNull);
      expect(malformed.photos, hasLength(1));
      expect(malformed.photos.single.widthPx, 800);
      expect(malformed.photos.single.heightPx, 600);
    });

    test('safeGoogleAttributionUri allows only http/https with host', () {
      expect(
        safeGoogleAttributionUri('https://maps.google.com/?cid=101'),
        Uri.parse('https://maps.google.com/?cid=101'),
      );
      expect(
        safeGoogleAttributionUri('http://example.com/profile'),
        Uri.parse('http://example.com/profile'),
      );
      expect(safeGoogleAttributionUri('javascript:alert(1)'), isNull);
      expect(safeGoogleAttributionUri('data:text/html,<b>x</b>'), isNull);
      expect(safeGoogleAttributionUri('ftp://maps.google.com/file'), isNull);
      expect(safeGoogleAttributionUri(''), isNull);
      expect(safeGoogleAttributionUri('   '), isNull);
      expect(safeGoogleAttributionUri(null), isNull);
      expect(safeGoogleAttributionUri('https://'), isNull);
      expect(safeGoogleAttributionUri('http://[::1'), isNull);
    });

    test('resolveGooglePhotoProxyUrl resolves relative and absolute URLs without doubling /api/v1', () {
      expect(
        resolveGooglePhotoProxyUrl(
          'https://trasee.skillfy.ro/api/v1',
          '/api/v1/trails/x/google-photos/media?name=a&maxWidthPx=1200',
        ),
        'https://trasee.skillfy.ro/api/v1/trails/x/google-photos/media?name=a&maxWidthPx=1200',
      );
      expect(
        resolveGooglePhotoProxyUrl(
          'https://trasee.skillfy.ro/api/v1/',
          '/api/v1/trails/x/google-photos/media?name=a',
        ),
        'https://trasee.skillfy.ro/api/v1/trails/x/google-photos/media?name=a',
      );
      expect(
        resolveGooglePhotoProxyUrl(
          'https://trasee.skillfy.ro/api/v1',
          '/trails/x/google-photos/media?name=a',
        ),
        'https://trasee.skillfy.ro/api/v1/trails/x/google-photos/media?name=a',
      );
      expect(
        resolveGooglePhotoProxyUrl(
          'https://trasee.skillfy.ro/api/v1',
          'https://lh3.googleusercontent.com/photo123',
        ),
        'https://lh3.googleusercontent.com/photo123',
      );
      expect(
        resolveGooglePhotoProxyUrl(
          'https://trasee.skillfy.ro/api/v1',
          'javascript:alert(1)',
        ),
        isEmpty,
      );
      expect(
        resolveGooglePhotoProxyUrl(
          'https://trasee.skillfy.ro/api/v1',
          '//evil.example/photo.jpg',
        ),
        isEmpty,
      );
    });
  });

  group('GooglePlacePhotosStrip widget', () {
    testWidgets('makes 0 HTTP requests and renders empty when googlePlaceId is empty', (tester) async {
      final adapter = _RecordingAdapter(
        (_) async => _jsonResponse(_samplePayloadJson()),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _buildTestHarness(
          dio: dio,
          online: true,
          child: const GooglePlacePhotosStrip(
            trailId: 'trail-1',
            googlePlaceId: '',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.requests, isEmpty);
      expect(find.text('Google Maps'), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets('makes 0 HTTP requests and renders empty when offline', (tester) async {
      final adapter = _RecordingAdapter(
        (_) async => _jsonResponse(_samplePayloadJson()),
      );
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _buildTestHarness(
          dio: dio,
          online: false,
          child: const GooglePlacePhotosStrip(
            trailId: 'trail-1',
            googlePlaceId: 'ChIJyV6mATaFSEcRXZsS1JZGsBI',
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(adapter.requests, isEmpty);
      expect(find.text('Google Maps'), findsNothing);
      expect(find.byType(Image), findsNothing);
    });

    testWidgets(
      'fetches GET /trails/<id>/google-photos when online and renders attribution + Image (never CachedNetworkImage or HiikoPhoto)',
      (tester) async {
        final adapter = _RecordingAdapter(
          (_) async => _jsonResponse(_samplePayloadJson()),
        );
        final dio = Dio(
          BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'),
        )..httpClientAdapter = adapter;

        final launchedUris = <Uri>[];

        await tester.pumpWidget(
          _buildTestHarness(
            dio: dio,
            online: true,
            child: GooglePlacePhotosStrip(
              trailId: 'trail-1',
              googlePlaceId: 'ChIJyV6mATaFSEcRXZsS1JZGsBI',
              urlLauncher: (uri) async {
                launchedUris.add(uri);
                return true;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(adapter.requests, hasLength(1));
        expect(adapter.requests.single.method, 'GET');
        expect(adapter.requests.single.path, '/trails/trail-1/google-photos');

        expect(find.text('Fotografii comunitate'), findsOneWidget);
        expect(find.text('Google Maps'), findsOneWidget);
        expect(find.textContaining('4,9 (156)'), findsOneWidget);
        expect(find.text('Vezi pe Google Maps'), findsOneWidget);
        expect(find.text('Ion Popescu'), findsOneWidget);
        expect(find.text('Unsafe Author'), findsOneWidget);

        // Must render with Image (NetworkImage), NEVER CachedNetworkImage or HiikoPhoto.
        expect(find.byType(Image), findsNWidgets(2));
        expect(find.byType(CachedNetworkImage), findsNothing);
        expect(find.byType(HiikoPhoto), findsNothing);

        final firstImage = tester.widget<Image>(find.byType(Image).first);
        expect(firstImage.image, isA<NetworkImage>());
        expect(
          (firstImage.image as NetworkImage).url,
          'https://trasee.skillfy.ro/api/v1/trails/trail-1/google-photos/media?name=places%2FChIJyV6mATaFSEcRXZsS1JZGsBI%2Fphotos%2Fp1&maxWidthPx=1200',
        );

        await tester.tap(find.text('Vezi pe Google Maps'));
        await tester.pumpAndSettle();
        expect(launchedUris, [Uri.parse('https://maps.google.com/?cid=101')]);

        // Unsafe javascript: authorUri must never trigger launcher.
        await tester.tap(find.text('Unsafe Author'));
        await tester.pumpAndSettle();
        expect(launchedUris, hasLength(1));
      },
    );

    testWidgets('hides cleanly when configured is false or photos is empty', (tester) async {
      for (final body in [
        <String, dynamic>{'configured': false, 'photos': const []},
        <String, dynamic>{'configured': true, 'photos': const []},
      ]) {
        final adapter = _RecordingAdapter((_) async => _jsonResponse(body));
        final dio = Dio(
          BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'),
        )..httpClientAdapter = adapter;

        await tester.pumpWidget(
          _buildTestHarness(
            dio: dio,
            online: true,
            child: const GooglePlacePhotosStrip(
              trailId: 'trail-empty',
              googlePlaceId: 'ChIJ1234',
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Google Maps'), findsNothing);
        expect(find.text('Fotografii comunitate'), findsNothing);
        expect(find.byType(Image), findsNothing);
      }
    });

    testWidgets(
      'tapping thumbnail opens lightbox with Google Maps, photographer, Open in Google Maps, and >=48x48 tooltipped close IconButton',
      (tester) async {
        final adapter = _RecordingAdapter(
          (_) async => _jsonResponse(_samplePayloadJson()),
        );
        final dio = Dio(
          BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'),
        )..httpClientAdapter = adapter;

        final launchedUris = <Uri>[];

        await tester.pumpWidget(
          _buildTestHarness(
            dio: dio,
            online: true,
            child: GooglePlacePhotosStrip(
              trailId: 'trail-1',
              googlePlaceId: 'ChIJyV6mATaFSEcRXZsS1JZGsBI',
              urlLauncher: (uri) async {
                launchedUris.add(uri);
                return true;
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('google-place-photo-0')));
        await tester.pumpAndSettle();

        expect(find.byType(Dialog), findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('Google Maps'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('Ion Popescu'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('Deschide în Google Maps'),
          ),
          findsOneWidget,
        );

        final closeFinder = find.byTooltip('Închide fotografia');
        expect(closeFinder, findsOneWidget);
        final closeButton = tester.widget<IconButton>(
          find.ancestor(
            of: find.byIcon(Icons.close_rounded),
            matching: find.byType(IconButton),
          ),
        );
        expect(closeButton.tooltip, 'Închide fotografia');
        final closeSize = tester.getSize(closeFinder);
        expect(closeSize.width, greaterThanOrEqualTo(48));
        expect(closeSize.height, greaterThanOrEqualTo(48));

        await tester.tap(
          find.descendant(
            of: find.byType(Dialog),
            matching: find.text('Deschide în Google Maps'),
          ),
        );
        await tester.pumpAndSettle();
        expect(launchedUris, [Uri.parse('https://maps.google.com/?cid=101')]);

        await tester.tap(closeFinder);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsNothing);
      },
    );

    for (final locale in const [Locale('ro'), Locale('en')]) {
      testWidgets(
        'renders with zero RenderFlex overflow at 320x568 @ 1.3x in ${locale.languageCode}',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = (details) {
            errors.add(details);
          };
          addTearDown(() => FlutterError.onError = prevOnError);

          final adapter = _RecordingAdapter(
            (_) async => _jsonResponse(_samplePayloadJson()),
          );
          final dio = Dio(
            BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'),
          )..httpClientAdapter = adapter;

          await tester.pumpWidget(
            _buildTestHarness(
              dio: dio,
              online: true,
              locale: locale,
              textScale: 1.3,
              child: const GooglePlacePhotosStrip(
                trailId: 'trail-1',
                googlePlaceId: 'ChIJyV6mATaFSEcRXZsS1JZGsBI',
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Open lightbox too at 320x568 @ 1.3x to verify zero dialog overflow!
          await tester.tap(find.byKey(const ValueKey('google-place-photo-0')));
          await tester.pumpAndSettle();

          expect(
            errors.where((e) => e.toString().contains('overflowed')),
            isEmpty,
            reason:
                'Unexpected RenderFlex overflow in ${locale.languageCode}: $errors',
          );
        },
      );
    }
  });
}
