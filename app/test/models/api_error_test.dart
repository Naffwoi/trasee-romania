import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/api_error.dart';

void main() {
  group('ApiErrorEnvelope.fromJson', () {
    test('parses new unified envelope shape', () {
      final env = ApiErrorEnvelope.fromJson({
        'code': 'consent_required',
        'message': 'Consent required',
        'details': {
          'missing': ['privacy', 'terms'],
        },
      }, status: 403);

      expect(env.code, 'consent_required');
      expect(env.message, 'Consent required');
      expect(env.details, {
        'missing': ['privacy', 'terms'],
      });
      expect(env.retryAfterSec, isNull);
    });

    test('parses 429 retryAfterSec', () {
      final env = ApiErrorEnvelope.fromJson({
        'code': 'rate_limited',
        'message': 'Too many requests',
        'retryAfterSec': 42,
      }, status: 429);

      expect(env.code, 'rate_limited');
      expect(env.retryAfterSec, 42);
    });

    test('parses legacy Go error shape', () {
      final env = ApiErrorEnvelope.fromJson({
        'error': 'version_mismatch',
        'message': 'Legal document version changed',
      }, status: 409);

      expect(env.code, 'version_mismatch');
      expect(env.message, 'Legal document version changed');
    });

    test('parses legacy PocketBase validation error with data map', () {
      final env = ApiErrorEnvelope.fromJson({
        'status': 400,
        'message': 'Failed to create record.',
        'data': {
          'name': {'code': 'validation_required', 'message': 'Cannot be blank.'},
        },
      }, status: 400);

      expect(env.code, 'bad_request');
      expect(env.message, 'Failed to create record.');
      expect(env.details?['name'], {
        'code': 'validation_required',
        'message': 'Cannot be blank.',
      });
    });

    test('parses legacy SvelteKit detail list', () {
      final env = ApiErrorEnvelope.fromJson({
        'message': 'invalid_params',
        'detail': [
          {
            'path': ['name'],
            'message': 'Required',
          },
        ],
      }, status: 400);

      expect(env.code, 'bad_request');
      expect(env.message, 'invalid_params');
      expect(env.details?['issues'], isA<List<dynamic>>());
    });
  });

  group('ApiErrorEnvelope.fromDio', () {
    test('reads envelope from DioException JSON string and Retry-After header', () {
      final req = RequestOptions(path: '/api/v1/auth/login');
      final res = Response<Object?>(
        requestOptions: req,
        statusCode: 429,
        headers: Headers.fromMap({
          'retry-after': ['15'],
        }),
        data: '{"code":"rate_limited","message":"Slow down"}',
      );
      final err = DioException(
        requestOptions: req,
        response: res,
        type: DioExceptionType.badResponse,
      );

      final env = ApiErrorEnvelope.fromDio(err);
      expect(env, isNotNull);
      expect(env!.code, 'rate_limited');
      expect(env.message, 'Slow down');
      expect(env.retryAfterSec, 15);
    });

    test('returns null when response is missing', () {
      final req = RequestOptions(path: '/api/v1/health');
      final err = DioException(
        requestOptions: req,
        type: DioExceptionType.connectionError,
      );
      expect(ApiErrorEnvelope.fromDio(err), isNull);
    });
  });
}
