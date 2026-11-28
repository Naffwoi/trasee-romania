import 'package:cookie_jar/cookie_jar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:hiiko/services/device_session_store.dart';
import 'package:hiiko/util/app_config.dart';
import 'package:hiiko/util/image_cache.dart';

void main() {
  late List<http.BaseRequest> requests;
  late CookieFileService service;

  setUp(() async {
    requests = [];
    service = CookieFileService(
      httpClient: MockClient((request) async {
        requests.add(request);
        return http.Response.bytes([0], 200);
      }),
    );

    // Mirrors the Set-Cookie `exportToCookie` sends from hooks.server.ts.
    final jar = CookieJar();
    await jar.saveFromResponse(Uri.parse('https://hiiko.example/api/v1'), [
      Cookie('pb_auth', 'token')..path = '/',
    ]);
    HiikoImageCacheManager.cookieJar = jar;
  });

  tearDown(() {
    HiikoImageCacheManager.cookieJar = null;
    HiikoImageCacheManager.deviceToken = () => DeviceSessionStore.latestToken;
    HiikoImageCacheManager.backendUri = Uri.parse(kDefaultServerUrl);
  });

  group('Device token', () {
    setUp(() {
      HiikoImageCacheManager.cookieJar = null;
      HiikoImageCacheManager.backendUri = Uri.parse('https://hiiko.example');
      HiikoImageCacheManager.deviceToken = () => 'wds_tok';
    });

    test('sends Bearer to the backend host', () async {
      await service.get('https://hiiko.example/api/v1/files/trails/a/p.jpg');
      expect(requests.single.headers['authorization'], 'Bearer wds_tok');
    });

    test('never sends Bearer to other hosts or over http', () async {
      await service.get('https://remote.example/api/v1/files/u/a/avatar.png');
      await service.get('http://hiiko.example/api/v1/files/u/a/avatar.png');
      expect(requests.map((r) => r.headers['authorization']), [null, null]);
    });

    test('sends nothing without a token', () async {
      HiikoImageCacheManager.deviceToken = () => null;
      await service.get('https://hiiko.example/api/v1/files/trails/a/p.jpg');
      expect(requests.single.headers['authorization'], isNull);
    });
  });

  test('sends the session cookie to the instance that set it', () async {
    await service.get(
      'https://hiiko.example/api/v1/files/trails/abc/photo.jpg?thumb=600x0',
    );

    expect(requests.single.headers['cookie'], 'pb_auth=token');
  });

  test('never sends the session cookie to another host', () async {
    await service.get('https://remote.example/api/v1/files/u/a/avatar.png');
    await service.get('https://api.dicebear.com/7.x/initials/png?seed=A');

    expect(requests.map((r) => r.headers['cookie']), [null, null]);
  });

  group('Secure cookies', () {
    setUp(() async {
      final jar = CookieJar();
      await jar.saveFromResponse(Uri.parse('https://hiiko.example/api/v1'), [
        Cookie('pb_auth', 'token')
          ..path = '/'
          ..secure = true,
      ]);
      HiikoImageCacheManager.cookieJar = jar;
    });

    test('are sent over https', () async {
      await service.get('https://hiiko.example/api/v1/files/t/a/p.jpg');

      expect(requests.single.headers['cookie'], 'pb_auth=token');
    });

    // A federated actor chooses its own icon URL, so an image fetch can be
    // pointed at this instance's host over plain http.
    test('are never sent over http', () async {
      await service.get('http://hiiko.example/x.png');

      expect(requests.single.headers['cookie'], isNull);
    });
  });

  test('sends a non-Secure cookie to a plain http instance', () async {
    final jar = CookieJar();
    await jar.saveFromResponse(Uri.parse('http://hiiko.lan/api/v1'), [
      Cookie('pb_auth', 'token')..path = '/',
    ]);
    HiikoImageCacheManager.cookieJar = jar;

    await service.get('http://hiiko.lan/api/v1/files/t/a/p.jpg');

    expect(requests.single.headers['cookie'], 'pb_auth=token');
  });

  test('sends no cookie before a jar is configured', () async {
    HiikoImageCacheManager.cookieJar = null;

    await service.get('https://hiiko.example/api/v1/files/t/a/p.jpg');

    expect(requests.single.headers['cookie'], isNull);
  });
}
