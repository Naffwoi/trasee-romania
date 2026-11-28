import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/routes/emergency_contact_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/app_config.dart';

class _SignedInAuth extends Auth {
  @override
  Future<UserEntity?> build() async => UserEntity(
    id: 'user-1',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-1',
    username: 'hiker',
    preferredUsername: 'hiker',
    email: 'hiker@trasee.skillfy.ro',
    iri: '$kDefaultServerUrl/u/hiker',
    serverUrl: kDefaultServerUrl,
    created: DateTime.utc(2026, 1, 1),
    updated: DateTime.utc(2026, 1, 1),
  );
}

class _AlwaysOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _GuestAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _AlwaysOffline extends OnlineStatus {
  @override
  bool build() => false;
}

class _FakeAccountApi extends AccountApi {
  _FakeAccountApi({
    this.initialContact,
    this.initialConsents = const [],
    List<String> privacyVersions = const ['2026-11-v2'],
    this.consentRequiredFailuresRemaining = 0,
    this.versionMismatchFailuresRemaining = 0,
  }) : _privacyVersions = List<String>.from(privacyVersions);

  final EmergencyContact? initialContact;
  final List<ConsentRecord> initialConsents;
  final List<String> _privacyVersions;
  int consentRequiredFailuresRemaining;
  int versionMismatchFailuresRemaining;

  final recordedConsents = <({String document, String version})>[];
  Completer<void>? recordGate;
  int legalFetchCount = 0;
  int saveAttempts = 0;
  EmergencyContact? savedContact;

  @override
  Future<LegalDocument> getLegalDocument(String doc) async {
    legalFetchCount++;
    final version = _privacyVersions.length > 1
        ? _privacyVersions.removeAt(0)
        : _privacyVersions.first;
    return LegalDocument(
      document: doc,
      version: version,
      title: 'Privacy Policy',
      bodyMd: 'Privacy text',
    );
  }

  @override
  Future<EmergencyContact?> getEmergencyContact() async => initialContact;

  @override
  Future<List<ConsentRecord>> getConsents() async => initialConsents;

  @override
  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    recordedConsents.add((document: document, version: version));
    if (recordGate != null) await recordGate!.future;
    if (versionMismatchFailuresRemaining > 0) {
      versionMismatchFailuresRemaining--;
      final req = RequestOptions(path: '/account/consents');
      throw DioException(
        requestOptions: req,
        response: Response(
          requestOptions: req,
          statusCode: 409,
          data: {
            'error': 'version_mismatch',
            'expected_version': _privacyVersions.first,
          },
        ),
        type: DioExceptionType.badResponse,
      );
    }
    return ConsentRecord(
      document: document,
      version: version,
      acceptedAt: DateTime.utc(2026, 11, 19),
    );
  }

  @override
  Future<EmergencyContact> saveEmergencyContact(
    EmergencyContact contact,
  ) async {
    saveAttempts++;
    if (consentRequiredFailuresRemaining > 0) {
      consentRequiredFailuresRemaining--;
      throw const ConsentRequiredException();
    }
    savedContact = contact;
    return contact;
  }
}

Widget _wrapScreen(_FakeAccountApi api) {
  final router = GoRouter(
    initialLocation: '/home',
    routes: [
      GoRoute(
        path: '/home',
        builder: (context, _) => Scaffold(
          body: ElevatedButton(
            onPressed: () => context.push('/emergency'),
            child: const Text('Open'),
          ),
        ),
      ),
      GoRoute(
        path: '/emergency',
        builder: (_, _) => const EmergencyContactScreen(),
      ),
    ],
  );
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_SignedInAuth.new),
      onlineStatusProvider.overrideWith(_AlwaysOnline.new),
      accountApiProvider.overrideWithValue(api),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('en'),
    ),
  );
}

Future<void> _openEmergencyScreen(
  WidgetTester tester,
  _FakeAccountApi api,
) async {
  await tester.pumpWidget(_wrapScreen(api));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

void main() {
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
  });

  testWidgets(
    'medical notes field is disabled until emergency_medical_consent is ticked '
    'and uses the server /legal/privacy version instead of a hard-coded draft',
    (tester) async {
      final api = _FakeAccountApi(privacyVersions: const ['2026-11-v2']);
      await _openEmergencyScreen(tester, api);

      final medicalFieldFinder = find.byKey(
        const Key('emergency_medical_field'),
      );
      final consentCheckboxFinder = find.byKey(
        const Key('emergency_medical_consent_checkbox'),
      );

      // Before ticking consent, the medical notes input is disabled.
      expect(tester.widget<TextFormField>(medicalFieldFinder).enabled, isFalse);

      // Ticking consent enables the field and records emergency_data consent
      // using the version fetched from /legal/privacy.
      await tester.tap(consentCheckboxFinder);
      await tester.pumpAndSettle();

      expect(tester.widget<TextFormField>(medicalFieldFinder).enabled, isTrue);
      expect(api.legalFetchCount, 1);
      expect(api.recordedConsents, [
        (document: 'emergency_data', version: '2026-11-v2'),
      ]);
    },
  );

  testWidgets(
    'medical notes field starts enabled when emergency_data consent already exists',
    (tester) async {
      final api = _FakeAccountApi(
        initialContact: const EmergencyContact(
          name: 'Elena',
          phone: '+40700111222',
          relation: 'Mother',
          medicalNotes: 'No allergies',
        ),
        initialConsents: [
          ConsentRecord(
            document: 'emergency_data',
            version: '2026-11-v2',
            acceptedAt: DateTime.utc(2026, 11, 19),
          ),
        ],
      );

      await _openEmergencyScreen(tester, api);

      final medicalFieldFinder = find.byKey(
        const Key('emergency_medical_field'),
      );
      expect(tester.widget<TextFormField>(medicalFieldFinder).enabled, isTrue);
      expect(find.text('No allergies'), findsOneWidget);
    },
  );

  testWidgets(
    'on ConsentRequiredException (409), re-posts emergency_data consent and '
    'retries save once',
    (tester) async {
      final api = _FakeAccountApi(
        initialContact: const EmergencyContact(
          name: 'Elena',
          phone: '+40700111222',
          relation: 'Mother',
          medicalNotes: 'Penicillin allergy',
        ),
        initialConsents: [
          ConsentRecord(
            document: 'emergency_data',
            version: 'old-version',
            acceptedAt: DateTime.utc(2026, 1, 1),
          ),
        ],
        privacyVersions: const ['2026-11-v3'],
        consentRequiredFailuresRemaining: 1,
      );

      await _openEmergencyScreen(tester, api);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(api.saveAttempts, 2);
      expect(api.recordedConsents, [
        (document: 'emergency_data', version: '2026-11-v3'),
      ]);
      expect(api.savedContact?.medicalNotes, 'Penicillin allergy');
      // Popped back to /home after the retry succeeded.
      expect(find.text('Open'), findsOneWidget);
    },
  );

  testWidgets(
    'on repeated ConsentRequiredException, retries only once and reports error',
    (tester) async {
      final api = _FakeAccountApi(
        initialContact: const EmergencyContact(
          name: 'Elena',
          phone: '+40700111222',
          relation: 'Mother',
          medicalNotes: 'Penicillin allergy',
        ),
        initialConsents: [
          ConsentRecord(
            document: 'emergency_data',
            version: 'old-version',
            acceptedAt: DateTime.utc(2026, 1, 1),
          ),
        ],
        privacyVersions: const ['2026-11-v3'],
        consentRequiredFailuresRemaining: 5,
      );

      await _openEmergencyScreen(tester, api);

      final element = tester.element(find.byType(EmergencyContactScreen));
      final container = ProviderScope.containerOf(element);

      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(api.saveAttempts, 2);
      expect(api.recordedConsents.length, 1);
      expect(container.read(toastProvider), isNotEmpty);
      expect(find.byType(EmergencyContactScreen), findsOneWidget);
    },
  );

  testWidgets(
    'saving while the checkbox consent POST is still in flight does not '
    'record the consent twice',
    (tester) async {
      final api = _FakeAccountApi(
        initialContact: const EmergencyContact(
          name: 'Elena',
          phone: '+40700111222',
          relation: 'Mother',
          medicalNotes: 'Penicillin allergy',
        ),
      )..recordGate = Completer<void>();

      await _openEmergencyScreen(tester, api);

      await tester.tap(
        find.byKey(const Key('emergency_medical_consent_checkbox')),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(api.recordedConsents, hasLength(1));

      await tester.tap(find.text('Save'));
      await tester.pump(const Duration(milliseconds: 50));

      api.recordGate!.complete();
      await tester.pumpAndSettle();

      expect(api.recordedConsents, hasLength(1));
      expect(api.saveAttempts, 1);
    },
  );

  testWidgets(
    'on 409 version_mismatch when recording consent, re-fetches /legal/privacy '
    'and retries consent once',
    (tester) async {
      final api = _FakeAccountApi(
        privacyVersions: const ['2026-11-v1', '2026-11-v2'],
        versionMismatchFailuresRemaining: 1,
      );

      await _openEmergencyScreen(tester, api);

      await tester.tap(
        find.byKey(const Key('emergency_medical_consent_checkbox')),
      );
      await tester.pumpAndSettle();

      expect(api.legalFetchCount, 2);
      expect(api.recordedConsents, [
        (document: 'emergency_data', version: '2026-11-v1'),
        (document: 'emergency_data', version: '2026-11-v2'),
      ]);
    },
  );

  testWidgets(
    'S0-7 & S0-8: medical consent copy never claims rescuers see notes in SOS and never implies automatic contact notification',
    (tester) async {
      final ro = lookupAppLocalizations(const Locale('ro'));
      final en = lookupAppLocalizations(const Locale('en'));

      expect(ro.emergency_medical_consent, isNot(contains('SOS')));
      expect(ro.emergency_medical_consent, contains('le vezi tu'));
      expect(ro.emergency_medical_consent, contains('salvatorilor'));

      expect(en.emergency_medical_consent, isNot(contains('SOS')));
      expect(en.emergency_medical_consent, contains('show them to rescuers'));
    },
  );

  testWidgets(
    'S0-8: guest offline can edit, save, and reload emergency contact locally via secure storage without server sync',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _FakeAccountApi();

      final router = GoRouter(
        initialLocation: '/home',
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, _) => Scaffold(
              body: ElevatedButton(
                onPressed: () => context.push('/emergency'),
                child: const Text('Open'),
              ),
            ),
          ),
          GoRoute(
            path: '/emergency',
            builder: (_, _) => const EmergencyContactScreen(),
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_GuestAuth.new),
            onlineStatusProvider.overrideWith(_AlwaysOffline.new),
            accountApiProvider.overrideWithValue(api),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Fields must be enabled for offline guests and read-only offline banner must not block editing.
      expect(
        tester
            .widget<TextFormField>(
              find.byKey(const Key('emergency_name_field')),
            )
            .enabled,
        isTrue,
      );
      expect(
        find.text(
          'Ești offline. Setările sunt doar pentru citire până la reconectare.',
        ),
        findsNothing,
      );

      await tester.enterText(
        find.byKey(const Key('emergency_name_field')),
        'Maria',
      );
      await tester.enterText(
        find.byKey(const Key('emergency_phone_field')),
        '+40712345678',
      );
      await tester.enterText(
        find.byKey(const Key('emergency_relation_field')),
        'Soră',
      );
      await tester.tap(
        find.byKey(const Key('emergency_medical_consent_checkbox')),
      );
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('emergency_medical_field')),
        'Asthma',
      );
      await tester.drag(find.byType(ListView), const Offset(0, -300));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Salvează'));
      await tester.pumpAndSettle();

      // Popped back to /home without hitting server endpoints.
      expect(find.text('Open'), findsOneWidget);
      expect(api.saveAttempts, 0);
      expect(api.recordedConsents, isEmpty);

      // Re-open screen -> hydrates saved local contact + medical notes.
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Maria'), findsOneWidget);
      expect(find.text('+40712345678'), findsOneWidget);
      expect(find.text('Soră'), findsOneWidget);
      expect(find.text('Asthma'), findsOneWidget);
    },
  );

  testWidgets(
    'RD5-5 G7: tooltipped back button >= 48dp, forest save button >= 48dp, and zero overflow across viewports',
    (tester) async {
      final api = _FakeAccountApi();
      final sizes = <({Size size, double scale, ThemeData theme})>[
        (size: const Size(320, 568), scale: 1.3, theme: AppTheme.lightTheme),
        (size: const Size(375, 667), scale: 1.0, theme: AppTheme.darkTheme),
        (size: const Size(430, 932), scale: 1.0, theme: AppTheme.sunTheme),
      ];

      for (final entry in sizes) {
        tester.view.physicalSize = entry.size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final errors = <FlutterErrorDetails>[];
        final prevOnError = FlutterError.onError;
        FlutterError.onError = errors.add;
        addTearDown(() => FlutterError.onError = prevOnError);

        final router = GoRouter(
          initialLocation: '/emergency',
          routes: [
            GoRoute(
              path: '/emergency',
              builder: (_, _) => const EmergencyContactScreen(),
            ),
          ],
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_GuestAuth.new),
              onlineStatusProvider.overrideWith(_AlwaysOffline.new),
              accountApiProvider.overrideWithValue(api),
            ],
            child: MaterialApp.router(
              theme: entry.theme,
              routerConfig: router,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              builder: (context, inner) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(entry.scale),
                  disableAnimations: true,
                ),
                child: inner!,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        FlutterError.onError = prevOnError;
        expect(
          errors,
          isEmpty,
          reason: 'Overflow at ${entry.size} @ ${entry.scale}x',
        );

        final backBtnFinder = find.byType(IconButton).first;
        final backBtn = tester.widget<IconButton>(backBtnFinder);
        expect(backBtn.tooltip, isNotNull);
        expect(backBtn.tooltip, isNotEmpty);
        expect(tester.getSize(backBtnFinder).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(backBtnFinder).height, greaterThanOrEqualTo(48));

        final saveBtn = find.byType(FilledButton);
        await tester.scrollUntilVisible(
          saveBtn,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        expect(tester.getSize(saveBtn).height, greaterThanOrEqualTo(48));
      }
    },
  );
}
