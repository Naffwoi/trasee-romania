import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/models/api_error.dart';
import 'package:hiiko/provider/auth_provider.dart';

Directory _resolveFixturesDir() {
  final fromApp = Directory('../contracts/fixtures');
  if (fromApp.existsSync()) return fromApp;
  final fromRoot = Directory('contracts/fixtures');
  if (fromRoot.existsSync()) return fromRoot;
  throw StateError(
    'contracts/fixtures directory not found from ${Directory.current.path}',
  );
}

void main() {
  group('Error envelope contract fixtures', () {
    test('loads all recorded Go and web error fixtures and validates fields', () {
      final dir = _resolveFixturesDir();
      final files = dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      expect(files, isNotEmpty);

      final byName = <String, ApiErrorEnvelope>{};
      for (final file in files) {
        final name = file.uri.pathSegments.last;
        final decoded = jsonDecode(file.readAsStringSync());
        final envelope = ApiErrorEnvelope.fromJson(decoded);
        expect(
          envelope.code,
          isNotEmpty,
          reason: '$name must produce a non-empty code',
        );
        expect(
          envelope.message,
          isNotEmpty,
          reason: '$name must produce a non-empty message',
        );
        byName[name] = envelope;
      }

      // Specific contract assertions per Wave C spec:
      final consent = byName['go_consent_required.json'];
      expect(consent, isNotNull);
      expect(consent!.code, 'consent_required');
      expect(consent.details?['missing'], equals(['privacy', 'terms']));

      final conflict = byName['go_conflict.json'];
      expect(conflict, isNotNull);
      expect(conflict!.code, 'conflict');
      final serverMap = conflict.details?['server'];
      expect(serverMap, isA<Map>());
      expect((serverMap as Map)['id'], isA<String>());
      expect((serverMap['id'] as String), isNotEmpty);

      final rateLimited = byName['go_rate_limited.json'];
      expect(rateLimited, isNotNull);
      expect(rateLimited!.code, 'rate_limited');
      expect(rateLimited.retryAfterSec, greaterThan(0));

      final badRequest = byName['go_bad_request.json'];
      expect(badRequest, isNotNull);
      expect(badRequest!.fieldErrorCode('name'), 'validation_required');
    });

    test('authErrorMessage reads unified envelope details without legacy data/detail keys', () {
      final l10n = AppLocalizationsEn();
      final req = RequestOptions(path: '/user');
      final err = DioException(
        requestOptions: req,
        response: Response<Map<String, dynamic>>(
          requestOptions: req,
          statusCode: 400,
          data: {
            'code': 'bad_request',
            'message': 'Failed to create record.',
            'details': {
              'email': {'code': 'validation_not_unique'},
            },
          },
        ),
        type: DioExceptionType.badResponse,
      );

      expect(authErrorMessage(err, l10n), l10n.email_not_unique);
    });
  });
}
