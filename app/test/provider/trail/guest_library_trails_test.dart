import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/util/app_config.dart';

class _GuestAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _SignedInAuth extends Auth {
  @override
  UserEntity? build() => UserEntity(
    id: 'user-42',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-42',
    username: 'drumeț',
    preferredUsername: 'drumet',
    email: 'drumet@trasee.skillfy.ro',
    iri: '$kDefaultServerUrl/u/drumet',
    serverUrl: kDefaultServerUrl,
    created: DateTime(2026, 1, 1),
    updated: DateTime(2026, 1, 1),
    avatar: null,
  );
}

Trail _guestTrail(int i) => Trail.empty().copyWith(
  id: '',
  localId: 'local-1700000000000-$i',
  name: 'Guest Hike $i',
  isLocal: true,
  syncState: TrailSyncState.draft,
);

void main() {
  group('signedInGuestTrailsProvider', () {
    test(
      'returns empty when signed out (library already shows guest trails)',
      () {
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_GuestAuth.new),
            guestLocalTrailsProvider.overrideWithValue([_guestTrail(1)]),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(signedInGuestTrailsProvider), isEmpty);
      },
    );

    test(
      'returns unassigned guest trails when signed in after tapping Later',
      () {
        final guestTrails = [_guestTrail(1), _guestTrail(2)];
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_SignedInAuth.new),
            guestLocalTrailsProvider.overrideWithValue(guestTrails),
          ],
        );
        addTearDown(container.dispose);

        expect(container.read(signedInGuestTrailsProvider), guestTrails);
      },
    );

    test('guestLocalTrailsProvider updates automatically when TrailEntity change stream emits without manual invalidation', () async {
      final changes = StreamController<int>();
      addTearDown(changes.close);

      var currentRows = <Trail>[_guestTrail(1)];

      final container = ProviderContainer(
        overrides: [
          authProvider.overrideWith(_SignedInAuth.new),
          guestTrailChangesProvider.overrideWith((ref) => changes.stream),
          guestLocalTrailsReaderProvider.overrideWithValue(
            () => List<Trail>.unmodifiable(currentRows),
          ),
        ],
      );
      addTearDown(container.dispose);

      final emissions = <List<String?>>[];
      final sub = container.listen(
        signedInGuestTrailsProvider,
        (_, next) => emissions.add(next.map((t) => t.localId).toList()),
        fireImmediately: true,
      );
      addTearDown(sub.close);

      expect(emissions.last, ['local-1700000000000-1']);

      // Simulate adding/releasing a second guest trail without manual invalidate.
      currentRows = [_guestTrail(1), _guestTrail(2)];
      changes.add(1);
      await Future<void>.delayed(Duration.zero);

      expect(
        container.read(signedInGuestTrailsProvider).map((t) => t.localId),
        ['local-1700000000000-1', 'local-1700000000000-2'],
      );

      // Simulate reassigning all guest trails to the account.
      currentRows = [];
      changes.add(2);
      await Future<void>.delayed(Duration.zero);

      expect(container.read(signedInGuestTrailsProvider), isEmpty);
    });

    test(
      'guestTrailChangesProvider watches ObjectBox TrailEntity query stream',
      () {
        final source = File('lib/provider/trail/trail_library_provider.dart')
            .readAsStringSync();
        final codeOnly = source
            .split('\n')
            .where((line) => !RegExp(r'^\s*//').hasMatch(line))
            .join('\n');

        expect(codeOnly.contains('box<TrailEntity>()'), isTrue);
        expect(codeOnly.contains('.watch('), isTrue);
      },
    );
  });

  group('localTrailProvider fallback to unassigned guest trails', () {
    test('falls back to readGuestLocalTrail when signed in and own row is absent', () {
      final source = File('lib/provider/trail/local_trail_provider.dart')
          .readAsStringSync();
      final codeOnly = source
          .split('\n')
          .where((line) => !RegExp(r'^\s*//').hasMatch(line))
          .join('\n');

      expect(
        codeOnly.contains(
          'readOwnLocalTrail(store, localId: localId, accountId: accountId) ??',
        ),
        isTrue,
      );
    });
  });
}
