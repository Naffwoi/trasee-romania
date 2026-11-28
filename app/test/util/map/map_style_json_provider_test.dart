import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/local_settings_entity.dart';
import 'package:hiiko/models/map_style_sources.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/map_style_json_provider.dart';
import 'package:hiiko/provider/map_style_sources_provider.dart';

class _StubLocalSettings extends LocalSettingsNotifier {
  _StubLocalSettings(this._entity);
  final LocalSettingsEntity _entity;

  @override
  LocalSettingsEntity build() => _entity;
}

class _StubStyleSources extends MapStyleSourcesNotifier {
  @override
  Future<MapStyleSources> build() async => const MapStyleSources(
    tileUrl: 'https://tiles.example.test/{z}/{x}/{y}.pbf',
    glyphUrl: 'https://glyphs.example.test/{fontstack}/{range}.pbf',
    spriteUrl: 'https://sprites.example.test/v4',
  );
}

class _FakeHttpHeaders implements HttpHeaders {
  final Map<String, List<String>> _values = <String, List<String>>{
    HttpHeaders.contentTypeHeader: <String>['application/json; charset=utf-8'],
  };

  @override
  ContentType? get contentType => ContentType.json;

  @override
  List<String>? operator [](String name) => _values[name.toLowerCase()];

  @override
  String? value(String name) => _values[name.toLowerCase()]?.first;

  @override
  void forEach(void Function(String name, List<String> values) action) {
    _values.forEach(action);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClientResponse extends Stream<List<int>>
    implements HttpClientResponse {
  _FakeHttpClientResponse(this._bodyBytes);

  final List<int> _bodyBytes;

  @override
  int get statusCode => 200;

  @override
  String get reasonPhrase => 'OK';

  @override
  int get contentLength => _bodyBytes.length;

  @override
  bool get isRedirect => false;

  @override
  bool get persistentConnection => false;

  @override
  List<RedirectInfo> get redirects => const <RedirectInfo>[];

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.value(_bodyBytes).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHttpClientRequest implements HttpClientRequest {
  _FakeHttpClientRequest(this._onClose);

  final Future<HttpClientResponse> Function() _onClose;

  @override
  final HttpHeaders headers = _FakeHttpHeaders();

  @override
  Future<HttpClientResponse> close() => _onClose();

  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await stream.drain<void>();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _FakeHttpClient implements HttpClient {
  _FakeHttpClient(this._onRequest);

  final Future<HttpClientResponse> Function(Uri url) _onRequest;

  @override
  Duration? connectionTimeout;

  @override
  Duration idleTimeout = const Duration(seconds: 15);

  @override
  bool autoUncompress = true;

  @override
  Future<HttpClientRequest> openUrl(String method, Uri url) async =>
      _FakeHttpClientRequest(() => _onRequest(url));

  @override
  Future<HttpClientRequest> getUrl(Uri url) => openUrl('GET', url);

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

ProviderContainer _makeRadarContainer() => ProviderContainer(
  overrides: [
    themeModeProvider.overrideWithValue(ThemeMode.light),
    mapStyleSourcesProvider.overrideWith(_StubStyleSources.new),
    localSettingsProvider.overrideWith(
      () => _StubLocalSettings(
        LocalSettingsEntity(
          mapOverlaysJson: jsonEncode(const {'weatherRadar': true}),
        ),
      ),
    ),
  ],
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(resetRainViewerStateForTest);

  test(
    'returns style without radar when RainViewer throws FormatException directly, and skips network for 60 s',
    () async {
      var now = DateTime.utc(2026, 11, 20, 12, 0, 0);
      var calls = 0;
      debugRainViewerNow = () => now;
      debugRainViewerFetcher = () async {
        calls++;
        throw const FormatException('Malformed RainViewer JSON');
      };

      final container = _makeRadarContainer();
      addTearDown(container.dispose);

      final style1 = await container.read(mapStyleJsonProvider.future);
      final decoded1 = jsonDecode(style1) as Map<String, dynamic>;
      expect(
        (decoded1['sources'] as Map).containsKey('rainViewerRadar'),
        isFalse,
      );
      expect(calls, 1);

      // Second read 30 s later (within 60 s failure cooldown) skips network.
      now = now.add(const Duration(seconds: 30));
      container.invalidate(mapStyleJsonProvider);
      final style2 = await container.read(mapStyleJsonProvider.future);
      final decoded2 = jsonDecode(style2) as Map<String, dynamic>;
      expect(
        (decoded2['sources'] as Map).containsKey('rainViewerRadar'),
        isFalse,
      );
      expect(calls, 1);

      // After 61 s cooldown expires, retries again.
      now = now.add(const Duration(seconds: 31));
      container.invalidate(mapStyleJsonProvider);
      await container.read(mapStyleJsonProvider.future);
      expect(calls, 2);
    },
  );

  test(
    'keeps last good radar template when a refresh after 5 minutes fails',
    () async {
      var now = DateTime.utc(2026, 11, 20, 12, 0, 0);
      var shouldFail = false;
      var calls = 0;
      debugRainViewerNow = () => now;
      debugRainViewerFetcher = () async {
        calls++;
        if (shouldFail) {
          throw const FormatException('Transient upstream error');
        }
        return <String, dynamic>{
          'host': 'https://tilecache.rainviewer.com',
          'radar': <String, dynamic>{
            'past': <Map<String, dynamic>>[
              <String, dynamic>{'path': '/v2/radar/1700000000'},
            ],
          },
        };
      };

      final container = _makeRadarContainer();
      addTearDown(container.dispose);

      final style1 = await container.read(mapStyleJsonProvider.future);
      final decoded1 = jsonDecode(style1) as Map<String, dynamic>;
      expect(
        (decoded1['sources'] as Map)['rainViewerRadar'],
        isNotNull,
      );
      expect(calls, 1);

      // Advance past 5-minute TTL and make refresh fail -> keeps last good template.
      now = now.add(const Duration(minutes: 6));
      shouldFail = true;
      container.invalidate(mapStyleJsonProvider);
      final style2 = await container.read(mapStyleJsonProvider.future);
      final decoded2 = jsonDecode(style2) as Map<String, dynamic>;
      final radarSrc =
          (decoded2['sources'] as Map)['rainViewerRadar'] as Map<String, dynamic>?;
      expect(radarSrc, isNotNull);
      expect(
        (radarSrc!['tiles'] as List).single,
        'https://tilecache.rainviewer.com/v2/radar/1700000000/256/{z}/{x}/{y}/2/1_1.png',
      );
      expect(calls, 2);
    },
  );

  test(
    'Dio HTML response on RainViewer falls back without radar and honours 60 s cooldown',
    () async {
      var rainViewerCalls = 0;

      await HttpOverrides.runZoned(
        () async {
          final container = _makeRadarContainer();
          addTearDown(container.dispose);

          final style1 = await container.read(mapStyleJsonProvider.future);
          final decoded1 = jsonDecode(style1) as Map<String, dynamic>;
          expect(
            (decoded1['sources'] as Map).containsKey('rainViewerRadar'),
            isFalse,
          );
          expect(rainViewerCalls, 1);

          container.invalidate(mapStyleJsonProvider);
          final style2 = await container.read(mapStyleJsonProvider.future);
          final decoded2 = jsonDecode(style2) as Map<String, dynamic>;
          expect(
            (decoded2['sources'] as Map).containsKey('rainViewerRadar'),
            isFalse,
          );
          expect(rainViewerCalls, 1);
        },
        createHttpClient: (_) => _FakeHttpClient((url) async {
          if (url.host == 'api.rainviewer.com') {
            rainViewerCalls++;
            return _FakeHttpClientResponse(
              utf8.encode('<html>502 Bad Gateway</html>'),
            );
          }
          return _FakeHttpClientResponse(utf8.encode('{}'));
        }),
      );
    },
  );
}
