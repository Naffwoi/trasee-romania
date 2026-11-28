import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/app_config.dart';

typedef _Handler = ResponseBody Function(RequestOptions options);

class _MockAdapter implements HttpClientAdapter {
  _MockAdapter(this._handler);

  final _Handler _handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return _handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonResponse(
  Object body,
  int statusCode, [
  Map<String, List<String>> headers = const {},
]) {
  return ResponseBody.fromString(
    jsonEncode(body),
    statusCode,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
      ...headers,
    },
  );
}

void main() {
  Dio createDio(_MockAdapter adapter) {
    final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'));
    dio.httpClientAdapter = adapter;
    return dio;
  }

  group('AccountApi contract routes', () {
    test('GET /account parses AccountProfile', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'GET');
        expect(options.path, '/account');
        return _jsonResponse({
          'id': 'u1',
          'email': 'ion@example.ro',
          'verified': true,
          'display_name': 'Ion Popescu',
          'phone': '+40722111222',
          'city': 'Brașov',
          'language': 'ro',
          'experience_level': 'intermediate',
          'avatar_url': 'https://trasee.skillfy.ro/files/u1/avatar.png',
          'created': '2026-01-15T10:00:00.000Z',
        }, 200);
      });

      final api = AccountApi(dio: createDio(adapter));
      final profile = await api.getProfile();

      expect(profile.id, 'u1');
      expect(profile.email, 'ion@example.ro');
      expect(profile.verified, isTrue);
      expect(profile.displayName, 'Ion Popescu');
      expect(profile.phone, '+40722111222');
      expect(profile.city, 'Brașov');
      expect(profile.language, 'ro');
      expect(profile.experienceLevel, 'intermediate');
      expect(
        profile.avatarUrl,
        'https://trasee.skillfy.ro/files/u1/avatar.png',
      );
      expect(profile.created, DateTime.utc(2026, 1, 15, 10));
      expect(profile.missingConsents, isEmpty);
    });

    test('GET /account parses missing_consents when present', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'GET');
        expect(options.path, '/account');
        return _jsonResponse({
          'id': 'u1',
          'email': 'ion@example.ro',
          'verified': true,
          'display_name': 'Ion Popescu',
          'phone': '',
          'city': '',
          'language': 'ro',
          'experience_level': '',
          'missing_consents': ['terms', 'privacy'],
        }, 200);
      });

      final api = AccountApi(dio: createDio(adapter));
      final profile = await api.getProfile();

      expect(profile.missingConsents, ['terms', 'privacy']);
    });

    test(
      'PATCH /account sends only provided fields and returns updated profile',
      () async {
        final adapter = _MockAdapter((options) {
          expect(options.method, 'PATCH');
          expect(options.path, '/account');
          expect(options.data, {
            'city': 'Cluj-Napoca',
            'experience_level': 'advanced',
          });
          return _jsonResponse({
            'id': 'u1',
            'email': 'ion@example.ro',
            'verified': true,
            'display_name': 'Ion Popescu',
            'phone': '',
            'city': 'Cluj-Napoca',
            'language': 'ro',
            'experience_level': 'advanced',
            'avatar_url': null,
            'created': '2026-01-15T10:00:00.000Z',
          }, 200);
        });

        final api = AccountApi(dio: createDio(adapter));
        final updated = await api.updateProfile(
          city: 'Cluj-Napoca',
          experienceLevel: 'advanced',
        );

        expect(updated.city, 'Cluj-Napoca');
        expect(updated.experienceLevel, 'advanced');
      },
    );

    test('GET /account/emergency returns contact on 200', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'GET');
        expect(options.path, '/account/emergency');
        return _jsonResponse({
          'name': 'Maria Popescu',
          'phone': '+40744000111',
          'relation': 'Soție',
          'medical_notes': 'Alergic la penicilină',
        }, 200);
      });

      final api = AccountApi(dio: createDio(adapter));
      final contact = await api.getEmergencyContact();

      expect(contact, isNotNull);
      expect(contact!.name, 'Maria Popescu');
      expect(contact.phone, '+40744000111');
      expect(contact.relation, 'Soție');
      expect(contact.medicalNotes, 'Alergic la penicilină');
    });

    test('GET /account/emergency returns null on 404', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'GET');
        expect(options.path, '/account/emergency');
        return _jsonResponse({'error': 'not_found'}, 404);
      });

      final api = AccountApi(dio: createDio(adapter));
      final contact = await api.getEmergencyContact();

      expect(contact, isNull);
    });

    test('PUT /account/emergency saves and returns contact', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'PUT');
        expect(options.path, '/account/emergency');
        expect(options.data, {
          'name': 'Maria Popescu',
          'phone': '+40744000111',
          'relation': 'Soție',
          'medical_notes': 'Grupa A+',
        });
        return _jsonResponse(options.data as Map<String, dynamic>, 200);
      });

      final api = AccountApi(dio: createDio(adapter));
      final saved = await api.saveEmergencyContact(
        const EmergencyContact(
          name: 'Maria Popescu',
          phone: '+40744000111',
          relation: 'Soție',
          medicalNotes: 'Grupa A+',
        ),
      );

      expect(saved.medicalNotes, 'Grupa A+');
    });

    test(
      'PUT /account/emergency throws ConsentRequiredException on 409',
      () async {
        final adapter = _MockAdapter((options) {
          expect(options.method, 'PUT');
          expect(options.path, '/account/emergency');
          return _jsonResponse({'error': 'consent_required'}, 409);
        });

        final api = AccountApi(dio: createDio(adapter));
        await expectLater(
          () => api.saveEmergencyContact(
            const EmergencyContact(
              name: 'Maria',
              phone: '0700',
              relation: 'Sister',
              medicalNotes: 'Asthma',
            ),
          ),
          throwsA(isA<ConsentRequiredException>()),
        );
      },
    );

    test('GET /account/consents returns list of ConsentRecord', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'GET');
        expect(options.path, '/account/consents');
        return _jsonResponse([
          {
            'document': 'privacy',
            'version': '0.1-draft',
            'accepted_at': '2026-11-19T12:00:00.000Z',
          },
          {
            'document': 'terms',
            'version': '0.1-draft',
            'accepted_at': '2026-11-19T12:00:01.000Z',
          },
        ], 200);
      });

      final api = AccountApi(dio: createDio(adapter));
      final consents = await api.getConsents();

      expect(consents, hasLength(2));
      expect(consents[0].document, 'privacy');
      expect(consents[0].version, '0.1-draft');
      expect(consents[1].document, 'terms');
    });

    test('POST /account/consents creates and parses ConsentRecord', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'POST');
        expect(options.path, '/account/consents');
        expect(options.data, {
          'document': 'emergency_data',
          'version': '0.1-draft',
        });
        return _jsonResponse({
          'document': 'emergency_data',
          'version': '0.1-draft',
          'accepted_at': '2026-11-19T12:05:00.000Z',
        }, 201);
      });

      final api = AccountApi(dio: createDio(adapter));
      final created = await api.recordConsent(
        document: 'emergency_data',
        version: '0.1-draft',
      );

      expect(created.document, 'emergency_data');
      expect(created.version, '0.1-draft');
      expect(created.acceptedAt, DateTime.utc(2026, 11, 19, 12, 5));
    });

    test('GET /account/export returns zip bytes', () async {
      final fakeZip = Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0x01, 0x02]);
      final adapter = _MockAdapter((options) {
        expect(options.method, 'GET');
        expect(options.path, '/account/export');
        expect(options.responseType, ResponseType.bytes);
        return ResponseBody.fromBytes(
          fakeZip,
          200,
          headers: {
            Headers.contentTypeHeader: ['application/zip'],
          },
        );
      });

      final api = AccountApi(dio: createDio(adapter));
      final bytes = await api.exportData();

      expect(bytes, equals(fakeZip));
    });

    test('POST /account/delete sends password and accepts 202', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'POST');
        expect(options.path, '/account/delete');
        expect(options.data, {'password': 'secret-password'});
        return _jsonResponse({'status': 'deleted'}, 202);
      });

      final api = AccountApi(dio: createDio(adapter));
      await api.deleteAccount('secret-password');

      expect(adapter.requests, hasLength(1));
    });

    test(
      'GET /legal/{doc} parses LegalDocument and detects draft version',
      () async {
        final adapter = _MockAdapter((options) {
          expect(options.method, 'GET');
          expect(options.path, '/legal/privacy');
          return _jsonResponse({
            'document': 'privacy',
            'version': '0.1-draft',
            'title': 'Politica de confidențialitate',
            'body_md': 'Textul politicii este în lucru.',
          }, 200);
        });

        final api = AccountApi(dio: createDio(adapter));
        final doc = await api.getLegalDocument('privacy');

        expect(doc.document, 'privacy');
        expect(doc.version, '0.1-draft');
        expect(doc.isDraft, isTrue);
        expect(doc.title, 'Politica de confidențialitate');
        expect(doc.bodyMd, 'Textul politicii este în lucru.');
      },
    );

    test(
      'throws UnauthenticatedException on 401 across account routes',
      () async {
        final adapter = _MockAdapter(
          (_) => _jsonResponse({'error': 'unauthorized'}, 401),
        );
        final api = AccountApi(dio: createDio(adapter));

        await expectLater(
          () => api.getProfile(),
          throwsA(isA<UnauthenticatedException>()),
        );
        await expectLater(
          () => api.getEmergencyContact(),
          throwsA(isA<UnauthenticatedException>()),
        );
        await expectLater(
          () => api.getConsents(),
          throwsA(isA<UnauthenticatedException>()),
        );
        await expectLater(
          () => api.exportData(),
          throwsA(isA<UnauthenticatedException>()),
        );
        await expectLater(
          () => api.deleteAccount('pass'),
          throwsA(isA<UnauthenticatedException>()),
        );
      },
    );

    test('POST /account/delete throws ReauthRequiredException on 403 reauth_required', () async {
      final adapter = _MockAdapter((options) {
        expect(options.method, 'POST');
        expect(options.path, '/account/delete');
        expect(options.data, {'password': ''});
        return _jsonResponse({'error': 'reauth_required'}, 403);
      });
      final api = AccountApi(dio: createDio(adapter));

      await expectLater(
        () => api.deleteAccount(''),
        throwsA(isA<ReauthRequiredException>()),
      );
    });

    test('POST /account/delete throws InvalidPasswordException on 400 invalid_password', () async {
      final adapter = _MockAdapter(
        (_) => _jsonResponse({'error': 'invalid_password'}, 400),
      );
      final api = AccountApi(dio: createDio(adapter));

      await expectLater(
        () => api.deleteAccount('wrong'),
        throwsA(isA<InvalidPasswordException>()),
      );
    });

    test(
      'POST /account/delete keeps DioException on 403 invalid_password',
      () async {
        final adapter = _MockAdapter(
          (_) => _jsonResponse({'error': 'invalid_password'}, 403),
        );
        final api = AccountApi(dio: createDio(adapter));

        await expectLater(
          () => api.deleteAccount('wrong'),
          throwsA(
            isA<DioException>().having(
              (e) => e.response?.statusCode,
              'statusCode',
              403,
            ),
          ),
        );
      },
    );
    test(
      'maps unified ApiErrorEnvelope codes without legacy error key',
      () async {
        var status = 400;
        var code = 'invalid_password';
        final adapter = _MockAdapter(
          (_) => _jsonResponse({'code': code, 'message': code}, status),
        );
        final api = AccountApi(dio: createDio(adapter));

        await expectLater(
          () => api.deleteAccount('wrong'),
          throwsA(isA<InvalidPasswordException>()),
        );

        status = 403;
        code = 'reauth_required';
        await expectLater(
          () => api.deleteAccount(''),
          throwsA(isA<ReauthRequiredException>()),
        );

        status = 409;
        code = 'consent_required';
        await expectLater(
          () => api.saveEmergencyContact(
            const EmergencyContact(
              name: 'Maria',
              phone: '0700',
              relation: 'Sister',
              medicalNotes: 'Asthma',
            ),
          ),
          throwsA(isA<ConsentRequiredException>()),
        );
      },
    );

    test(
      'device session routes: createDeviceSession, listDevices, revokeDevice, revokeCurrentDevice, revokeOtherDevices',
      () async {
        final adapter = _MockAdapter((options) {
          if (options.method == 'POST' &&
              options.path == '/auth/device-session') {
            expect(options.data, {'name': 'iPhone 16', 'platform': 'ios'});
            return _jsonResponse({
              'id': 'sess-1',
              'token': 'wds_secret_token',
              'created': '2026-11-19T10:00:00Z',
            }, 201);
          }
          if (options.method == 'GET' && options.path == '/account/devices') {
            return _jsonResponse([
              {
                'id': 'sess-1',
                'name': 'iPhone 16',
                'platform': 'ios',
                'created': '2026-11-19T10:00:00Z',
                'last_used_at': '2026-11-19T12:00:00Z',
                'current': true,
              },
              {
                'id': 'sess-2',
                'name': 'Pixel 9',
                'platform': 'android',
                'created': '2026-11-18T08:00:00Z',
                'last_used_at': '',
                'current': false,
              },
            ], 200);
          }
          if (options.method == 'DELETE' &&
              options.path == '/account/devices/sess-2') {
            return ResponseBody.fromString('', 204);
          }
          if (options.method == 'DELETE' &&
              options.path == '/account/devices/current') {
            return ResponseBody.fromString('', 204);
          }
          if (options.method == 'POST' &&
              options.path == '/account/devices/revoke-others') {
            return ResponseBody.fromString('', 204);
          }
          return _jsonResponse({'code': 'not_found', 'message': '404'}, 404);
        });

        final api = AccountApi(dio: createDio(adapter));
        final minted = await api.createDeviceSession(
          name: 'iPhone 16',
          platform: 'ios',
        );
        expect(minted.id, 'sess-1');
        expect(minted.token, 'wds_secret_token');

        final devices = await api.listDevices();
        expect(devices, hasLength(2));
        expect(devices[0].id, 'sess-1');
        expect(devices[0].name, 'iPhone 16');
        expect(devices[0].platform, 'ios');
        expect(devices[0].current, isTrue);
        expect(devices[0].lastUsedAt, DateTime.utc(2026, 11, 19, 12));
        expect(devices[1].id, 'sess-2');
        expect(devices[1].current, isFalse);
        expect(devices[1].lastUsedAt, isNull);

        await api.revokeDevice('sess-2');
        await api.revokeCurrentDevice();
        await api.revokeOtherDevices();

        expect(
          adapter.requests.map((r) => '${r.method} ${r.path}'),
          [
            'POST /auth/device-session',
            'GET /account/devices',
            'DELETE /account/devices/sess-2',
            'DELETE /account/devices/current',
            'POST /account/devices/revoke-others',
          ],
        );
      },
    );
  });

  group('parseConsentRequiredHeader', () {
    test('parses comma-separated docs case-insensitively', () {
      final headers = Headers.fromMap({
        'X-Consent-Required': ['privacy, terms'],
      });
      expect(parseConsentRequiredHeader(headers), ['privacy', 'terms']);
    });

    test('returns empty list when header is missing', () {
      expect(parseConsentRequiredHeader(Headers()), isEmpty);
    });
  });
}
