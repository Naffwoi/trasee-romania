import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/hiiko_photo.dart';
import 'package:hiiko/components/trail/trail_thumbnail.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';

class _StubAuth extends Auth {
  _StubAuth(this.user);

  final UserEntity? user;

  @override
  Future<UserEntity?> build() async => user;
}

void main() {
  testWidgets(
    'TrailThumbnail resolves network URL against authProvider serverUrl',
    (tester) async {
      final trail = Trail(
        id: 'trail-42',
        name: 'Custom Server Trail',
        created: DateTime(2025, 1, 1),
        updated: DateTime(2025, 1, 1),
        photos: const ['hero.jpg'],
        thumbnail: 0,
      );

      final user = UserEntity(
        id: 'u1',
        collectionId: 'users',
        collectionName: 'users',
        actorId: 'a1',
        username: 'tester',
        preferredUsername: 'tester',
        email: 'tester@example.com',
        iri: 'https://custom.maps.example/users/tester',
        serverUrl: 'https://custom.maps.example',
        created: DateTime(2025, 1, 1),
        updated: DateTime(2025, 1, 1),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [authProvider.overrideWith(() => _StubAuth(user))],
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 120,
                height: 120,
                child: TrailThumbnail(trail: trail, thumb: '200x200'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final photo = tester.widget<HiikoPhoto>(find.byType(HiikoPhoto));
      expect(photo.url, contains('https://custom.maps.example'));
      expect(photo.url, contains('hero.jpg'));
    },
  );
}
