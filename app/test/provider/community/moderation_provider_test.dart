import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/community/moderation_provider.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

UserEntity _signedInUser() => UserEntity(
  id: 'u-me',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-me',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Dio _mockDio(
  Future<Response<dynamic>> Function(RequestOptions options) handler,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, interceptorHandler) async {
        try {
          final res = await handler(options);
          interceptorHandler.resolve(res);
        } on DioException catch (e) {
          interceptorHandler.reject(e);
        }
      },
    ),
  );
  return dio;
}

void main() {
  test('reportContent posts to /moderation/reports and hides target locally', () async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(
        requestOptions: options,
        statusCode: 201,
        data: {
          'id': 'rep-1',
          'target_type': 'comment',
          'target_id': 'c-1',
          'reason': 'spam',
          'status': 'open',
          'open_report_count': 1,
          'hidden': false,
        },
      );
    });

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(_signedInUser())),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    final result = await container
        .read(moderationProvider.notifier)
        .reportContent(
          targetType: ContentReportTargetType.comment,
          targetId: 'c-1',
          reason: ContentReportReason.spam,
          note: 'Link spam',
        );

    expect(result, ModerationReportResult.submitted);
    expect(requests.length, 1);
    expect(requests.first.method, 'POST');
    expect(requests.first.path, '/moderation/reports');
    expect(requests.first.data, {
      'target_type': 'comment',
      'target_id': 'c-1',
      'reason': 'spam',
      'note': 'Link spam',
    });
    expect(
      container
          .read(moderationProvider)
          .isTargetHidden(ContentReportTargetType.comment, 'c-1'),
      isTrue,
    );
  });

  test('reportContent maps HTTP 429 to rateLimited without hiding target', () async {
    final dio = _mockDio((options) async {
      throw DioException(
        requestOptions: options,
        response: Response(
          requestOptions: options,
          statusCode: 429,
          data: {'code': 'rate_limited'},
        ),
        type: DioExceptionType.badResponse,
      );
    });

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(_signedInUser())),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    final result = await container
        .read(moderationProvider.notifier)
        .reportContent(
          targetType: ContentReportTargetType.trail,
          targetId: 't-1',
          reason: ContentReportReason.inappropriate,
        );

    expect(result, ModerationReportResult.rateLimited);
    expect(
      container
          .read(moderationProvider)
          .isTargetHidden(ContentReportTargetType.trail, 't-1'),
      isFalse,
    );
  });

  test('blockAuthor optimistically adds actor before POST completes and keeps on success', () async {
    var observedOptimisticDuringRequest = false;
    late ProviderContainer container;
    final dio = _mockDio((options) async {
      observedOptimisticDuringRequest = container
          .read(moderationProvider)
          .isAuthorBlocked('actor-bad');
      return Response(
        requestOptions: options,
        statusCode: 201,
        data: {'id': 'blk-1', 'blocked': 'actor-bad'},
      );
    });

    container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(_signedInUser())),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    final ok = await container
        .read(moderationProvider.notifier)
        .blockAuthor('actor-bad');

    expect(ok, isTrue);
    expect(observedOptimisticDuringRequest, isTrue);
    expect(container.read(moderationProvider).isAuthorBlocked('actor-bad'), isTrue);
  });

  test('blockAuthor rolls back optimistic block when POST fails', () async {
    final dio = _mockDio((options) async {
      throw DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 500),
        type: DioExceptionType.badResponse,
      );
    });

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(_signedInUser())),
        apiProvider.overrideWith(() => _StubApi(dio)),
      ],
    );
    addTearDown(container.dispose);

    final ok = await container
        .read(moderationProvider.notifier)
        .blockAuthor('actor-bad');

    expect(ok, isFalse);
    expect(
      container.read(moderationProvider).isAuthorBlocked('actor-bad'),
      isFalse,
    );
  });
}
