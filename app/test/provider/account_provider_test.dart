import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/app_config.dart';

UserEntity _makeUser(String id, String username) => UserEntity(
  id: id,
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-$id',
  username: username,
  preferredUsername: username,
  email: '$username@example.com',
  iri: '$kDefaultServerUrl/u/$username',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 11, 19),
  updated: DateTime.utc(2026, 11, 19),
);

class _SwitchableAuth extends Auth {
  _SwitchableAuth(this._initial);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;

  void setUser(UserEntity? user) {
    state = AsyncData(user);
  }
}

class _CountingAccountApi extends AccountApi {
  int profileCalls = 0;
  int emergencyCalls = 0;
  int consentsCalls = 0;
  String? currentUserId;

  @override
  Future<AccountProfile> getProfile() async {
    profileCalls++;
    if (currentUserId == null) throw const UnauthenticatedException();
    return AccountProfile(
      id: currentUserId!,
      email: '$currentUserId@example.com',
      verified: true,
      displayName: 'Name $currentUserId',
      phone: '',
      city: '',
      language: 'ro',
      experienceLevel: 'beginner',
    );
  }

  @override
  Future<EmergencyContact?> getEmergencyContact() async {
    emergencyCalls++;
    if (currentUserId == null) throw const UnauthenticatedException();
    return EmergencyContact(
      name: 'Contact $currentUserId',
      phone: '+40700000001',
      relation: 'Friend',
    );
  }

  @override
  Future<List<ConsentRecord>> getConsents() async {
    consentsCalls++;
    if (currentUserId == null) throw const UnauthenticatedException();
    return [
      ConsentRecord(
        document: 'privacy',
        version: '1.0',
        acceptedAt: DateTime.utc(2026, 11, 19),
      ),
    ];
  }
}

void main() {
  test('accountProfileProvider, emergencyContactProvider, and consentsProvider watch authProvider and refresh after sign-in', () async {
    final auth = _SwitchableAuth(null);
    final api = _CountingAccountApi();
    final container = ProviderContainer(
      overrides: [
        authProvider.overrideWith(() => auth),
        accountApiProvider.overrideWithValue(api),
      ],
    );
    addTearDown(container.dispose);

    // Keep providers alive like widgets watching them.
    container.listen(accountProfileProvider, (_, _) {});
    container.listen(emergencyContactProvider, (_, _) {});
    container.listen(consentsProvider, (_, _) {});

    await container.read(authProvider.future);
    expect(await container.read(accountProfileProvider.future), isNull);
    expect(await container.read(emergencyContactProvider.future), isNull);
    expect(await container.read(consentsProvider.future), isEmpty);

    // Sign in: all three providers must automatically refresh and load data.
    api.currentUserId = 'u1';
    auth.setUser(_makeUser('u1', 'ion'));

    final profile = await container.read(accountProfileProvider.future);
    final emergency = await container.read(emergencyContactProvider.future);
    final consents = await container.read(consentsProvider.future);

    expect(profile?.id, 'u1');
    expect(profile?.displayName, 'Name u1');
    expect(emergency?.name, 'Contact u1');
    expect(consents, hasLength(1));
    expect(consents.first.document, 'privacy');

    // Sign out: providers clear back to null / empty.
    api.currentUserId = null;
    auth.setUser(null);

    expect(await container.read(accountProfileProvider.future), isNull);
    expect(await container.read(emergencyContactProvider.future), isNull);
    expect(await container.read(consentsProvider.future), isEmpty);
  });
}
