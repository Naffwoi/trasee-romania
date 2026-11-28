import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/offline_since_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/sos/sos_controller.dart';
import 'package:hiiko/services/sos/sos_flow.dart';
import 'package:hiiko/services/sos/sos_sender.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;
  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubOfflineSince extends OfflineSinceNotifier {
  @override
  DateTime? build() => null;
}

class _StubEmergencyContact extends EmergencyContactNotifier {
  _StubEmergencyContact(this._contact);
  final EmergencyContact? _contact;
  @override
  Future<EmergencyContact?> build() async => _contact;
}

class _StubConsents extends ConsentsNotifier {
  _StubConsents(this._consents);
  final List<ConsentRecord> _consents;
  @override
  Future<List<ConsentRecord>> build() async => _consents;
}

class _StubForegroundPositionStream extends ForegroundPositionStream {
  @override
  Stream<LocationMarkerPosition?> build() {
    replaying = const Stream<LocationMarkerPosition?>.empty();
    return replaying;
  }

  @override
  void acquire() {}

  @override
  void release() {}
}

class _RecordingSosController extends MySosController {
  final List<SosSendRequest> sent = <SosSendRequest>[];

  @override
  MySosState build() => const MySosState();

  @override
  Future<SosSendResult> send(SosSendRequest request) async {
    sent.add(request);
    final active = SosAlertModel(
      id: 'srv-1',
      clientSosId: '0123456789abcdef',
      lat: request.lat ?? 0,
      lon: request.lon ?? 0,
      message: request.message,
      isMine: true,
    );
    state = state.copyWith(active: active, submitting: false, failed: false);
    return SosSendResult(
      outcome: SosSendOutcome.synced,
      sos: active,
      clientSosId: '0123456789abcdef',
    );
  }
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

UserEntity _signedInUser() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-1',
  username: 'ana',
  preferredUsername: 'Ana',
  email: 'ana@example.test',
  iri: 'https://example.test/users/ana',
  serverUrl: 'https://example.test',
  avatar: '',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Future<_RecordingSosController> _pumpAndSend(
  WidgetTester tester, {
  required UserEntity? user,
  required EmergencyContact? contact,
  required List<ConsentRecord> consents,
}) async {
  final controller = _RecordingSosController();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        authProvider.overrideWith(() => _StubAuth(user)),
        onlineStatusProvider.overrideWith(_StubOnline.new),
        offlineSinceProvider.overrideWith(_StubOfflineSince.new),
        localeProvider.overrideWithValue(const Locale('ro')),
        salvamontDatasetProvider.overrideWith((_) async => _emptySalvamont),
        foregroundPositionStreamProvider.overrideWith(
          _StubForegroundPositionStream.new,
        ),
        trailLiveServiceProvider.overrideWithValue(null),
        emergencyContactProvider.overrideWith(
          () => _StubEmergencyContact(contact),
        ),
        consentsProvider.overrideWith(() => _StubConsents(consents)),
        mySosProvider.overrideWith(() => controller),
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
        home: Scaffold(
          body: Consumer(
            builder: (context, ref, _) => ElevatedButton(
              key: const ValueKey('open-sos-btn'),
              onPressed: () => startSosFromScreen(
                context,
                ref,
                trailId: 'trail-42',
                seedPosition: const ml.Geographic(lat: 45.45, lon: 25.46),
                seedAccuracy: 8,
                seedAt: DateTime.now(),
              ),
              child: const Text('SOS'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('open-sos-btn')));
  await tester.pumpAndSettle();

  final sendNow = find.byKey(const ValueKey('sos-countdown-send-now-btn'));
  expect(sendNow, findsOneWidget);
  await tester.ensureVisible(sendNow);
  await tester.tap(sendNow);
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('buildSosPayloadMessage (D2)', () {
    test('appends medical notes with prefix ONLY when hasMedicalConsent is true', () {
      expect(
        buildSosPayloadMessage(
          userMessage: 'Entorsă gleznă',
          staleNote: 'Poziție veche, de acum 10 min',
          medicalNotes: 'Alergie penicilină, grupă A+',
          hasMedicalConsent: true,
          medicalPrefix: 'Note medicale',
        ),
        'Poziție veche, de acum 10 min · Entorsă gleznă · Note medicale: Alergie penicilină, grupă A+',
      );
    });

    test('omits medical notes completely when hasMedicalConsent is false', () {
      expect(
        buildSosPayloadMessage(
          userMessage: 'Entorsă gleznă',
          staleNote: null,
          medicalNotes: 'Alergie penicilină',
          hasMedicalConsent: false,
          medicalPrefix: 'Note medicale',
        ),
        'Entorsă gleznă',
      );
      expect(
        buildSosPayloadMessage(
          userMessage: '',
          staleNote: null,
          medicalNotes: 'Alergie penicilină',
          hasMedicalConsent: false,
          medicalPrefix: 'Note medicale',
        ),
        '',
      );
    });

    test('omits medical notes when empty or whitespace even with consent', () {
      expect(
        buildSosPayloadMessage(
          userMessage: '',
          staleNote: 'Poziție veche',
          medicalNotes: '   ',
          hasMedicalConsent: true,
          medicalPrefix: 'Note medicale',
        ),
        'Poziție veche',
      );
    });

    test('returns medical notes alone when userMessage and staleNote are empty', () {
      expect(
        buildSosPayloadMessage(
          userMessage: '   ',
          staleNote: '',
          medicalNotes: 'Diabet tip 1',
          hasMedicalConsent: true,
          medicalPrefix: 'Note medicale',
        ),
        'Note medicale: Diabet tip 1',
      );
    });
  });

  group('hasEmergencyMedicalConsent (D2)', () {
    const contactWithNotes = EmergencyContact(
      name: 'Mama',
      phone: '+40722111222',
      relation: 'Mamă',
      medicalNotes: 'Astm, inhalator în rucsac',
    );
    const contactEmptyNotes = EmergencyContact(
      name: 'Mama',
      phone: '+40722111222',
      relation: 'Mamă',
      medicalNotes: '   ',
    );
    final emergencyConsent = ConsentRecord(
      document: 'emergency_data',
      version: '1.0',
      acceptedAt: DateTime.utc(2026, 11, 1),
    );
    final privacyOnlyConsent = ConsentRecord(
      document: 'privacy',
      version: '1.0',
      acceptedAt: DateTime.utc(2026, 11, 1),
    );

    test('signed-in user requires explicit emergency_data consent', () {
      expect(
        hasEmergencyMedicalConsent(
          isSignedIn: true,
          consents: [emergencyConsent],
          contact: contactWithNotes,
        ),
        isTrue,
      );
      expect(
        hasEmergencyMedicalConsent(
          isSignedIn: true,
          consents: [privacyOnlyConsent],
          contact: contactWithNotes,
        ),
        isFalse,
      );
      expect(
        hasEmergencyMedicalConsent(
          isSignedIn: true,
          consents: null,
          contact: contactWithNotes,
        ),
        isFalse,
      );
    });

    test('guest with locally saved medicalNotes reflects checkbox gate', () {
      expect(
        hasEmergencyMedicalConsent(
          isSignedIn: false,
          consents: const [],
          contact: contactWithNotes,
        ),
        isTrue,
      );
      expect(
        hasEmergencyMedicalConsent(
          isSignedIn: false,
          consents: const [],
          contact: contactEmptyNotes,
        ),
        isFalse,
      );
    });
  });

  group('startSosFromScreen D2 GDPR art. 9 integration', () {
    const contact = EmergencyContact(
      name: 'Mama',
      phone: '+40722111222',
      relation: 'Mamă',
      medicalNotes: 'Alergie penicilină',
    );

    testWidgets(
      'signed-in user WITH emergency_data consent includes medicalNotes in SOS payload',
      (tester) async {
        final controller = await _pumpAndSend(
          tester,
          user: _signedInUser(),
          contact: contact,
          consents: [
            ConsentRecord(
              document: 'emergency_data',
              version: '1.0',
              acceptedAt: DateTime.utc(2026, 11, 1),
            ),
          ],
        );
        expect(controller.sent, hasLength(1));
        expect(
          controller.sent.single.message,
          contains('Note medicale: Alergie penicilină'),
        );
      },
    );

    testWidgets(
      'signed-in user WITHOUT emergency_data consent omits medicalNotes from SOS payload',
      (tester) async {
        final controller = await _pumpAndSend(
          tester,
          user: _signedInUser(),
          contact: contact,
          consents: [
            ConsentRecord(
              document: 'privacy',
              version: '1.0',
              acceptedAt: DateTime.utc(2026, 11, 1),
            ),
          ],
        );
        expect(controller.sent, hasLength(1));
        expect(controller.sent.single.message, isNot(contains('Alergie')));
        expect(controller.sent.single.message, isNot(contains('Note medicale')));
      },
    );

    testWidgets(
      'guest with saved local medicalNotes includes medicalNotes in SOS payload',
      (tester) async {
        final controller = await _pumpAndSend(
          tester,
          user: null,
          contact: contact,
          consents: const [],
        );
        expect(controller.sent, hasLength(1));
        expect(
          controller.sent.single.message,
          contains('Note medicale: Alergie penicilină'),
        );
      },
    );
  });
}
