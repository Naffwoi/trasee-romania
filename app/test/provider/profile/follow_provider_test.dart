import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/profile/follow_provider.dart';
import 'package:hiiko/util/app_config.dart';

UserEntity _makeUser(String id, String actorId) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: actorId,
  username: 'alice',
  preferredUsername: 'alice',
  email: 'alice@example.com',
  iri: '$kDefaultServerUrl/u/alice',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 11, 19),
  updated: DateTime.utc(2026, 11, 19),
);

class _SwitchableAuth extends Auth {
  _SwitchableAuth(this._initial);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;

  void signIn(UserEntity user) {
    state = AsyncData(user);
  }
}

class _FakeFollowAdapter implements HttpClientAdapter {
  _FakeFollowAdapter({this.serverAlreadyFollowing = false, this.putDelay});

  bool serverAlreadyFollowing;
  Completer<void>? getDelay;
  Completer<void>? putDelay;
  int getCalls = 0;
  int putCalls = 0;
  int deleteCalls = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (options.method == 'GET' && options.path.endsWith('/follow')) {
      getCalls++;
      if (getDelay != null && !getDelay!.isCompleted) {
        await getDelay!.future;
      }
      final items = serverAlreadyFollowing
          ? [
              {'id': 'follow-existing-1'},
            ]
          : <Map<String, dynamic>>[];
      return ResponseBody.fromString(
        jsonEncode({'items': items}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.method == 'PUT' && options.path.endsWith('/follow')) {
      putCalls++;
      if (putDelay != null && !putDelay!.isCompleted) {
        await putDelay!.future;
      }
      serverAlreadyFollowing = true;
      return ResponseBody.fromString(
        jsonEncode({'id': 'follow-new-1'}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    if (options.method == 'DELETE' && options.path.contains('/follow/')) {
      deleteCalls++;
      serverAlreadyFollowing = false;
      return ResponseBody.fromString(
        jsonEncode({'acknowledged': true}),
        200,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    return ResponseBody.fromString('{}', 404);
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  test(
    'followProvider watches authProvider and refreshes when user signs in',
    () async {
      final auth = _SwitchableAuth(null);
      final adapter = _FakeFollowAdapter(serverAlreadyFollowing: true);
      final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
        ..httpClientAdapter = adapter;

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(() => auth),
          apiProvider.overrideWithValue(dio),
        ],
      );
      addTearDown(container.dispose);

      container.listen(followProvider('actor-bob'), (_, _) {});
      await container.read(authProvider.future);

      final guestState = await container.read(
        followProvider('actor-bob').future,
      );
      expect(guestState.isFollowing, isFalse);
      expect(adapter.getCalls, 0);

      // Sign in as Alice who already follows Bob on the server.
      auth.signIn(_makeUser('u1', 'actor-alice'));

      final signedInState = await container.read(
        followProvider('actor-bob').future,
      );
      expect(adapter.getCalls, 1);
      expect(signedInState.isFollowing, isTrue);
      expect(signedInState.followRecordId, 'follow-existing-1');
    },
  );

  test('toggle right after guest sign-in does not send duplicate PUT /follow when user already follows target', () async {
    final auth = _SwitchableAuth(null);
    final adapter = _FakeFollowAdapter(serverAlreadyFollowing: true);
    final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth),
        apiProvider.overrideWithValue(dio),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.future);
    container.listen(followProvider('actor-bob'), (_, _) {});
    // Simulate the guest follow button flow: sign in, then immediately call toggle().
    auth.signIn(_makeUser('u1', 'actor-alice'));
    await container.read(followProvider('actor-bob').notifier).toggle();

    expect(adapter.getCalls, 1);
    expect(adapter.putCalls, 0);
    expect(adapter.deleteCalls, 0);
    expect(
      container.read(followProvider('actor-bob')).value?.isFollowing,
      isTrue,
    );
  });

  test('toggle right after guest sign-in sends PUT /follow once when user does not yet follow target', () async {
    final auth = _SwitchableAuth(null);
    final adapter = _FakeFollowAdapter(serverAlreadyFollowing: false);
    final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth),
        apiProvider.overrideWithValue(dio),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.future);
    container.listen(followProvider('actor-bob'), (_, _) {});
    auth.signIn(_makeUser('u1', 'actor-alice'));
    await container.read(followProvider('actor-bob').notifier).toggle();

    expect(adapter.getCalls, 1);
    expect(adapter.putCalls, 1);
    expect(
      container.read(followProvider('actor-bob')).value?.isFollowing,
      isTrue,
    );
  });

  test('L3: toggle called while a follow request is in flight queues the tap instead of dropping it', () async {
    final auth = _SwitchableAuth(_makeUser('u1', 'actor-alice'));
    final putGate = Completer<void>();
    final adapter = _FakeFollowAdapter(
      serverAlreadyFollowing: false,
      putDelay: putGate,
    );
    final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth),
        apiProvider.overrideWithValue(dio),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.future);
    container.listen(followProvider('actor-bob'), (_, _) {});
    final initial = await container.read(followProvider('actor-bob').future);
    expect(initial.isFollowing, isFalse);

    // First tap starts PUT /follow (stays in flight on putGate).
    final firstToggle = container
        .read(followProvider('actor-bob').notifier)
        .toggle();
    await Future<void>.delayed(Duration.zero);
    expect(
      container.read(followProvider('actor-bob')).value?.isLoading,
      isTrue,
    );

    // Second tap arrives while first toggle is still loading -> must queue!
    final secondToggle = container
        .read(followProvider('actor-bob').notifier)
        .toggle();

    putGate.complete();
    await Future.wait([firstToggle, secondToggle]);

    expect(adapter.putCalls, 1);
    expect(adapter.deleteCalls, 1);
    expect(
      container.read(followProvider('actor-bob')).value?.isFollowing,
      isFalse,
    );
  });

  test('L3: toggle called while signed-in followProvider is reloading waits for load and applies toggle', () async {
    final auth = _SwitchableAuth(_makeUser('u1', 'actor-alice'));
    final adapter = _FakeFollowAdapter(serverAlreadyFollowing: true);
    final dio = Dio(BaseOptions(baseUrl: '$kDefaultServerUrl/api/v1'))
      ..httpClientAdapter = adapter;

    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth),
        apiProvider.overrideWithValue(dio),
      ],
    );
    addTearDown(container.dispose);

    await container.read(authProvider.future);
    container.listen(followProvider('actor-bob'), (_, _) {});
    final initial = await container.read(followProvider('actor-bob').future);
    expect(initial.isFollowing, isTrue);

    // Trigger a reload that stays in loading while toggle() is called.
    final reloadGate = Completer<void>();
    adapter.getDelay = reloadGate;
    container.invalidate(followProvider('actor-bob'));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(followProvider('actor-bob')).isLoading, isTrue);

    final toggleFuture = container
        .read(followProvider('actor-bob').notifier)
        .toggle();

    reloadGate.complete();
    await toggleFuture;

    expect(adapter.deleteCalls, 1);
    expect(
      container.read(followProvider('actor-bob')).value?.isFollowing,
      isFalse,
    );
  });
}
