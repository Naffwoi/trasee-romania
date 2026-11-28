import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/community/bravo_pill.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/util/account_gate.dart';

class _MutableStubAuth extends Auth {
  _MutableStubAuth(this._user);
  UserEntity? _user;

  @override
  UserEntity? build() => _user;

  void signIn(UserEntity user) {
    _user = user;
    state = AsyncData(user);
  }
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _StubPendingConsents extends PendingConsentsNotifier {
  @override
  List<String> build() => const [];
}

UserEntity _signedInUser() => UserEntity(
  id: 'u1',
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

CommunityPost _trailPost({int likeCount = 3, bool likedByMe = false}) =>
    CommunityPost(
      id: 't1',
      kind: CommunityPostKind.trail,
      trailId: 't1',
      authorName: 'Ana',
      title: 'Vârful Omu',
      created: DateTime(2026, 8, 12),
      likeCount: likeCount,
      likedByMe: likedByMe,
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

Widget _wrap({
  required CommunityPost post,
  required _MutableStubAuth auth,
  required Dio dio,
  AccountGateFn? accountGate,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => auth),
      apiProvider.overrideWith(() => _StubApi(dio)),
      pendingConsentsProvider.overrideWith(_StubPendingConsents.new),
      if (accountGate != null) accountGateProvider.overrideWithValue(accountGate),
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
      home: Scaffold(body: Center(child: BravoPill(post: post))),
    ),
  );
}

void main() {
  testWidgets('signed-in like toggles optimistically and calls PUT /trail-like', (
    tester,
  ) async {
    final requests = <RequestOptions>[];
    final completer = Completer<void>();
    final dio = _mockDio((options) async {
      requests.add(options);
      await completer.future;
      return Response(requestOptions: options, statusCode: 200, data: {});
    });

    await tester.pumpWidget(
      _wrap(
        post: _trailPost(likeCount: 3, likedByMe: false),
        auth: _MutableStubAuth(_signedInUser()),
        dio: dio,
      ),
    );

    expect(find.text('Bravo! · 3'), findsOneWidget);

    await tester.tap(find.byType(BravoPill));
    await tester.pump();

    // Optimistic increment BEFORE HTTP resolves
    expect(find.text('Bravo! · 4'), findsOneWidget);

    completer.complete();
    await tester.pumpAndSettle();

    expect(requests.length, 1);
    expect(requests.first.method, 'PUT');
    expect(requests.first.path, '/trail-like');
    expect(requests.first.data, {'actor': 'actor-me', 'trail': 't1'});
  });

  testWidgets('signed-in unlike calls POST /trail-like/delete and decrements', (
    tester,
  ) async {
    final requests = <RequestOptions>[];
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(requestOptions: options, statusCode: 200, data: {});
    });

    await tester.pumpWidget(
      _wrap(
        post: _trailPost(likeCount: 3, likedByMe: true),
        auth: _MutableStubAuth(_signedInUser()),
        dio: dio,
      ),
    );

    expect(find.text('Bravo! · 3'), findsOneWidget);

    await tester.tap(find.byType(BravoPill));
    await tester.pumpAndSettle();

    expect(find.text('Bravo! · 2'), findsOneWidget);
    expect(requests.length, 1);
    expect(requests.first.method, 'POST');
    expect(requests.first.path, '/trail-like/delete');
    expect(requests.first.data, {'actor': 'actor-me', 'trail': 't1'});
  });

  testWidgets('API error rolls back optimistic count and emits error toast', (
    tester,
  ) async {
    final dio = _mockDio((options) async {
      throw DioException(
        requestOptions: options,
        response: Response(requestOptions: options, statusCode: 500),
      );
    });

    await tester.pumpWidget(
      _wrap(
        post: _trailPost(likeCount: 5, likedByMe: false),
        auth: _MutableStubAuth(_signedInUser()),
        dio: dio,
      ),
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(BravoPill)),
    );

    await tester.tap(find.byType(BravoPill));
    await tester.pumpAndSettle();

    expect(find.text('Bravo! · 5'), findsOneWidget);
    final toasts = container.read(toastProvider);
    expect(toasts, isNotEmpty);
    expect(toasts.last.type, ToastType.error);
  });

  testWidgets('guest goes through accountGateProvider(AccountReason.like) before toggling', (
    tester,
  ) async {
    final requests = <RequestOptions>[];
    final reasons = <AccountReason>[];
    final auth = _MutableStubAuth(null);
    final dio = _mockDio((options) async {
      requests.add(options);
      return Response(requestOptions: options, statusCode: 200, data: {});
    });

    await tester.pumpWidget(
      _wrap(
        post: _trailPost(likeCount: 2, likedByMe: false),
        auth: auth,
        dio: dio,
        accountGate: (context, ref, reason) async {
          reasons.add(reason);
          auth.signIn(_signedInUser());
          return true;
        },
      ),
    );

    await tester.tap(find.byType(BravoPill));
    await tester.pumpAndSettle();

    expect(reasons, [AccountReason.like]);
    expect(find.text('Bravo! · 3'), findsOneWidget);
    final writes = requests.where((r) => r.method != 'GET').toList();
    expect(writes.length, 1);
    expect(writes.first.path, '/trail-like');
  });

  testWidgets('after sign-in through the gate, the real like state is refetched before toggling', (
    tester,
  ) async {
    final requests = <RequestOptions>[];
    final auth = _MutableStubAuth(null);
    final dio = _mockDio((options) async {
      requests.add(options);
      if (options.method == 'GET') {
        return Response(
          requestOptions: options,
          statusCode: 200,
          data: {
            'id': 't1',
            'like_count': 5,
            'expand': {
              'trail_like_via_trail': [
                {'actor': 'actor-me', 'trail': 't1'},
              ],
            },
          },
        );
      }
      return Response(requestOptions: options, statusCode: 200, data: {});
    });

    await tester.pumpWidget(
      _wrap(
        post: _trailPost(likeCount: 5, likedByMe: false),
        auth: auth,
        dio: dio,
        accountGate: (context, ref, reason) async {
          auth.signIn(_signedInUser());
          return true;
        },
      ),
    );

    await tester.tap(find.byType(BravoPill));
    await tester.pumpAndSettle();

    final writes = requests.where((r) => r.method != 'GET').toList();
    expect(writes.single.path, '/trail-like/delete');
    expect(find.text('Bravo! · 4'), findsOneWidget);
  });
}
