import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/provider/waypoint/waypoint_provider.dart';
import 'package:hiiko/util/app_config.dart';

class _SignedInAuth extends Auth {
  @override
  Future<UserEntity?> build() async => _makeUser('acct-1');
}

class _UnvalidatedSessionNotifier extends SessionValidatedNotifier {
  @override
  bool build() => false;
}

class _ExpiredSessionAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _ErroredAuth extends Auth {
  @override
  Future<UserEntity?> build() async => throw StateError('session expired');
}

class _SpyOnlineStatus extends OnlineStatus {
  int refreshCalls = 0;

  @override
  bool build() => true;

  @override
  Future<bool> refresh() async {
    refreshCalls++;
    return true;
  }
}

UserEntity _makeUser(String id) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-$id',
  username: 'user-$id',
  preferredUsername: 'user-$id',
  email: '$id@trasee.skillfy.ro',
  iri: '$kDefaultServerUrl/u/$id',
  serverUrl: kDefaultServerUrl,
  created: DateTime(2026, 1, 1),
  updated: DateTime(2026, 1, 1),
  avatar: null,
);

void main() {
  group('isUnauthorizedDrainError', () {
    DioException dioStatus(int statusCode) {
      final req = RequestOptions(path: '/trail/form');
      return DioException(
        requestOptions: req,
        response: Response<dynamic>(
          requestOptions: req,
          statusCode: statusCode,
        ),
        type: DioExceptionType.badResponse,
      );
    }

    test('returns true for HTTP 401 DioException and wrapped waypoint 401', () {
      final err401 = dioStatus(401);
      expect(isUnauthorizedDrainError(err401), isTrue);
      expect(
        isUnauthorizedDrainError(
          WaypointPhotoUploadException(
            Waypoint(
              id: 'wp-1',
              name: 'Peak',
              lat: 45.0,
              lon: 25.0,
              created: DateTime(2026),
              updated: DateTime(2026),
            ),
            err401,
          ),
        ),
        isTrue,
      );
    });

    test(
      'returns false for 500, 403, connection error, or generic exceptions',
      () {
        expect(isUnauthorizedDrainError(dioStatus(500)), isFalse);
        expect(isUnauthorizedDrainError(dioStatus(403)), isFalse);
        expect(
          isUnauthorizedDrainError(
            DioException(
              requestOptions: RequestOptions(path: '/trail/form'),
              type: DioExceptionType.connectionError,
            ),
          ),
          isFalse,
        );
        expect(isUnauthorizedDrainError(Exception('boom')), isFalse);
      },
    );
  });

  group('TrailSync.drainIfOnline skips when auth session is invalid', () {
    test('skips drain when sessionValidatedProvider is false even if cached user exists', () async {
      final spyOnline = _SpyOnlineStatus();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_SignedInAuth.new),
          sessionValidatedProvider.overrideWith(
            _UnvalidatedSessionNotifier.new,
          ),
          onlineStatusProvider.overrideWith(() => spyOnline),
        ],
      );
      addTearDown(container.dispose);

      // objectBoxProvider is not overridden: if drainIfOnline failed to check
      // sessionValidatedProvider first, reading objectBoxProvider would throw.
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(spyOnline.refreshCalls, 0);
      expect(container.read(trailSyncProvider), isEmpty);
    });
    test('skips drain without probing online status when authProvider resolves null', () async {
      final spyOnline = _SpyOnlineStatus();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_ExpiredSessionAuth.new),
          onlineStatusProvider.overrideWith(() => spyOnline),
        ],
      );
      addTearDown(container.dispose);

      // objectBoxProvider is deliberately not overridden: if drainIfOnline
      // failed to check authProvider first, reading objectBoxProvider would
      // throw UnimplementedError.
      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(spyOnline.refreshCalls, 0);
      expect(container.read(trailSyncProvider), isEmpty);
    });

    test('skips drain without throwing when authProvider errors', () async {
      final spyOnline = _SpyOnlineStatus();
      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_ErroredAuth.new),
          onlineStatusProvider.overrideWith(() => spyOnline),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailSyncProvider.notifier).drainIfOnline();

      expect(spyOnline.refreshCalls, 0);
      expect(container.read(trailSyncProvider), isEmpty);
    });

    test('_drainPass checks authProvider before selectDrainCandidates', () {
      final source = File('lib/provider/trail/trail_sync_provider.dart')
          .readAsStringSync();
      final codeOnly = source
          .split('\n')
          .where((line) => !RegExp(r'^\s*//').hasMatch(line))
          .join('\n');

      final start = codeOnly.indexOf('Future<void> _drainPass() async {');
      expect(start, isNot(-1));
      final end = codeOnly.indexOf('\n  }\n', start);
      expect(end, isNot(-1));
      final body = codeOnly.substring(start, end);

      final authIdx = body.indexOf('authProvider');
      final validatedIdx = body.indexOf('sessionValidatedProvider');
      final selectIdx = body.indexOf('selectDrainCandidates(');
      expect(authIdx, greaterThanOrEqualTo(0));
      expect(validatedIdx, greaterThanOrEqualTo(0));
      expect(selectIdx, greaterThan(authIdx));
      expect(selectIdx, greaterThan(validatedIdx));
      expect(body.contains('authUser.id != accountId'), isTrue);
    });

    test('_drainOne handles 401 before recordDrainFailure and aborts pass without incrementing syncAttempts', () {
      final source = File('lib/provider/trail/trail_sync_provider.dart')
          .readAsStringSync();
      final codeOnly = source
          .split('\n')
          .where((line) => !RegExp(r'^\s*//').hasMatch(line))
          .join('\n');

      final start = codeOnly.indexOf('Future<void> _drainOne(');
      expect(start, isNot(-1));
      final end = codeOnly.indexOf('\n  }\n', start);
      expect(end, isNot(-1));
      final body = codeOnly.substring(start, end);

      final catchIdx = body.indexOf('} catch (e, st) {');
      final unauthIdx = body.indexOf('isUnauthorizedDrainError(e)', catchIdx);
      final revertIdx = body.indexOf(
        'revertTrailUploadingToPending(',
        catchIdx,
      );
      final recordFailIdx = body.indexOf('recordDrainFailure(', catchIdx);
      expect(catchIdx, greaterThan(0));
      expect(unauthIdx, greaterThan(catchIdx));
      expect(revertIdx, greaterThan(unauthIdx));
      expect(recordFailIdx, greaterThan(revertIdx));
    });

    test('_deletePhotoDirBestEffort cleans kGuestPhotoBucket in addition to accountId', () {
      final source = File('lib/provider/trail/trail_sync_provider.dart')
          .readAsStringSync();
      final codeOnly = source
          .split('\n')
          .where((line) => !RegExp(r'^\s*//').hasMatch(line))
          .join('\n');

      final start = codeOnly.indexOf('Future<void> _deletePhotoDirBestEffort(');
      expect(start, isNot(-1));
      final end = codeOnly.indexOf('\n  }\n', start);
      expect(end, isNot(-1));
      final body = codeOnly.substring(start, end);

      expect(body.contains('alsoDeleteBucket:'), isTrue);
      expect(body.contains('kGuestPhotoBucket'), isTrue);
    });
  });
}
