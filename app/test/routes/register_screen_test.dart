import 'dart:async';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/hiiko_button.dart';
import 'package:hiiko/components/toast_overlay.dart';
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/routes/register_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/services/guest_upload_service.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

class _RecordingAuth extends Auth {
  _RecordingAuth({this.failFirstUsernameWith});

  final Object? failFirstUsernameWith;
  int registerCalls = 0;
  final List<({String username, String email, String password})>
  registerAttempts = [];

  @override
  Future<UserEntity?> build() async => null;

  @override
  Future<UserEntity?> register(
    String username,
    String email,
    String password,
  ) async {
    registerCalls++;
    registerAttempts.add((
      username: username,
      email: email,
      password: password,
    ));
    if (registerCalls == 1 && failFirstUsernameWith != null) {
      state = AsyncError(failFirstUsernameWith!, StackTrace.current);
      return null;
    }
    final user = UserEntity(
      id: 'new-user',
      collectionId: 'users',
      collectionName: 'users',
      actorId: 'actor-1',
      username: username,
      preferredUsername: username,
      email: email,
      iri: '$kDefaultServerUrl/u/$username',
      serverUrl: kDefaultServerUrl,
      created: DateTime.utc(2026, 11, 19),
      updated: DateTime.utc(2026, 11, 19),
    );
    state = AsyncData(user);
    return user;
  }
}

class _FakeAccountApi extends AccountApi {
  _FakeAccountApi({
    this.mismatchFirstTerms = false,
    this.failConsentDocs = const {},
    this.consentDelay,
  });

  final bool mismatchFirstTerms;
  final Set<String> failConsentDocs;
  final Completer<void>? consentDelay;
  int _termsGetCount = 0;
  bool _termsMismatchThrown = false;
  final recordedConsents = <({String document, String version})>[];
  String? updatedDisplayName;

  @override
  Future<LegalDocument> getLegalDocument(String doc) async {
    var version = '0.1-draft';
    if (doc == 'terms') {
      _termsGetCount++;
      if (mismatchFirstTerms && _termsGetCount >= 2) {
        version = '2.0';
      }
    }
    return LegalDocument(
      document: doc,
      version: version,
      title: doc,
      bodyMd: 'Textul politicii este în lucru.',
    );
  }

  @override
  Future<ConsentRecord> recordConsent({
    required String document,
    required String version,
  }) async {
    if (consentDelay != null && !consentDelay!.isCompleted) {
      await consentDelay!.future;
    }
    if (failConsentDocs.contains(document)) {
      throw DioException(
        requestOptions: RequestOptions(path: '/account/consents'),
        response: Response(
          requestOptions: RequestOptions(path: '/account/consents'),
          statusCode: 500,
          data: {'error': 'server_error'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    if (mismatchFirstTerms && document == 'terms' && !_termsMismatchThrown) {
      _termsMismatchThrown = true;
      throw DioException(
        requestOptions: RequestOptions(path: '/account/consents'),
        response: Response(
          requestOptions: RequestOptions(path: '/account/consents'),
          statusCode: 409,
          data: {'error': 'version_mismatch', 'expected_version': '2.0'},
        ),
        type: DioExceptionType.badResponse,
      );
    }
    recordedConsents.add((document: document, version: version));
    return ConsentRecord(
      document: document,
      version: version,
      acceptedAt: DateTime.utc(2026, 11, 19),
    );
  }

  @override
  Future<AccountProfile> updateProfile({
    String? displayName,
    String? phone,
    String? city,
    String? language,
    String? experienceLevel,
  }) async {
    updatedDisplayName = displayName;
    return AccountProfile(
      id: 'new-user',
      email: 'hiker@example.ro',
      verified: false,
      displayName: displayName ?? '',
      phone: '',
      city: '',
      language: 'ro',
      experienceLevel: 'beginner',
    );
  }
}

Widget _wrapScreen({
  required _RecordingAuth auth,
  required _FakeAccountApi api,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => auth),
      accountApiProvider.overrideWithValue(api),
    ],
    child: const MaterialApp(
      localizationsDelegates: [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: Locale('en'),
      home: ToastOverlay(child: RegisterScreen()),
    ),
  );
}

void main() {
  group('usernameFromEmail', () {
    test('generates clean lowercase slug stripping diacritics and symbols', () {
      expect(usernameFromEmail('ion.popescu@example.com'), 'ion.popescu');
      expect(usernameFromEmail('Ștefan.Țăranu@example.com'), 'stefan.taranu');
      expect(usernameFromEmail('Întâi+Ășț-1@example.com'), 'intaiast1');
      expect(usernameFromEmail('.ion@example.com'), 'ion');
    });

    test('pads short or empty local parts to at least 3 valid characters', () {
      final shortSlug = usernameFromEmail('ab@example.com', random: Random(7));
      expect(shortSlug.length, greaterThanOrEqualTo(3));
      expect(RegExp(r'^[a-z0-9_][a-z0-9_.]*$').hasMatch(shortSlug), isTrue);

      final dotSlug = usernameFromEmail('...@example.com', random: Random(7));
      expect(dotSlug.length, greaterThanOrEqualTo(3));
      expect(RegExp(r'^[a-z0-9_][a-z0-9_.]*$').hasMatch(dotSlug), isTrue);
    });

    test('appendRandomUsernameSuffix appends underscore and 4 digits', () {
      final suffixed = appendRandomUsernameSuffix(
        'ion.popescu',
        random: Random(42),
      );
      expect(RegExp(r'^ion\.popescu_\d{4}$').hasMatch(suffixed), isTrue);
    });
  });

  testWidgets(
    'submit button stays disabled until both consent checkboxes are ticked',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _RecordingAuth();
      final api = _FakeAccountApi();

      await tester.pumpWidget(_wrapScreen(auth: auth, api: api));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final submitFinder = find.byKey(const Key('register_submit_button'));
      final termsCheckbox = find.byKey(const Key('register_terms_checkbox'));
      final privacyCheckbox = find.byKey(
        const Key('register_privacy_checkbox'),
      );

      // Initially disabled: neither box ticked.
      expect(tester.widget<HiikoButton>(submitFinder).disabled, isTrue);

      // Tick only Terms -> still disabled.
      await tester.tap(termsCheckbox);
      await tester.pump();
      expect(tester.widget<HiikoButton>(submitFinder).disabled, isTrue);

      // Untick Terms, tick only Privacy -> still disabled.
      await tester.tap(termsCheckbox);
      await tester.tap(privacyCheckbox);
      await tester.pump();
      expect(tester.widget<HiikoButton>(submitFinder).disabled, isTrue);

      // Tick both -> enabled.
      await tester.tap(termsCheckbox);
      await tester.pump();
      expect(tester.widget<HiikoButton>(submitFinder).disabled, isFalse);

      // Fill form with real name + email -> registers email slug and saves display_name.
      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Ștefan Ionescu');
      await tester.enterText(textFields.at(1), 'ion.popescu@example.com');
      await tester.enterText(textFields.at(2), 'supersecret1');
      await tester.tap(submitFinder);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(auth.registerCalls, 1);
      expect(auth.registerAttempts.single.username, 'ion.popescu');
      expect(auth.registerAttempts.single.email, 'ion.popescu@example.com');
      expect(
        api.recordedConsents,
        equals([
          (document: 'terms', version: '0.1-draft'),
          (document: 'privacy', version: '0.1-draft'),
        ]),
      );
      expect(api.updatedDisplayName, 'Ștefan Ionescu');
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'retries once with _4digits when username is taken or invalid-username',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final takenErr = DioException(
        requestOptions: RequestOptions(path: '/user'),
        response: Response(
          requestOptions: RequestOptions(path: '/user'),
          statusCode: 400,
          data: {
            'message': 'Failed to create record.',
            'detail': {
              'data': {
                'username': {'code': 'validation_not_unique'},
              },
            },
          },
        ),
        type: DioExceptionType.badResponse,
      );
      final auth = _RecordingAuth(failFirstUsernameWith: takenErr);
      final api = _FakeAccountApi();

      await tester.pumpWidget(_wrapScreen(auth: auth, api: api));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('register_terms_checkbox')));
      await tester.tap(find.byKey(const Key('register_privacy_checkbox')));
      await tester.pump();

      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Ștefan Ionescu');
      await tester.enterText(textFields.at(1), 'ion.popescu@example.com');
      await tester.enterText(textFields.at(2), 'supersecret1');
      await tester.tap(find.byKey(const Key('register_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(auth.registerCalls, 2);
      expect(auth.registerAttempts[0].username, 'ion.popescu');
      expect(
        RegExp(r'^ion\.popescu_\d{4}$')
            .hasMatch(auth.registerAttempts[1].username),
        isTrue,
      );
      expect(api.updatedDisplayName, 'Ștefan Ionescu');
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'handles 409 version_mismatch retry, clears pendingConsents, and shows register_check_email even after redirect unmounts RegisterScreen',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _RecordingAuth();
      final api = _FakeAccountApi(mismatchFirstTerms: true);
      late ProviderContainer container;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: AccountRoutes.register,
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: AccountRoutes.register,
              builder: (_, _) => const RegisterScreen(),
            ),
            GoRoute(
              path: '/map',
              builder: (_, _) => const Scaffold(body: Text('map-landing')),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context);
              final router = ref.watch(testRouterProvider);
              return MaterialApp.router(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                routerConfig: router,
                builder: (context, child) => ToastOverlay(child: child!),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('register_terms_checkbox')));
      await tester.tap(find.byKey(const Key('register_privacy_checkbox')));
      await tester.pump();

      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Ștefan Ionescu');
      await tester.enterText(textFields.at(1), 'ion.popescu@example.com');
      await tester.enterText(textFields.at(2), 'supersecret1');
      await tester.tap(find.byKey(const Key('register_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // Router redirected away from RegisterScreen to /map.
      expect(find.text('map-landing'), findsOneWidget);
      // Both consents posted (terms retried with 2.0 after 409), no duplicates.
      expect(
        api.recordedConsents,
        equals([
          (document: 'terms', version: '2.0'),
          (document: 'privacy', version: '0.1-draft'),
        ]),
      );
      expect(container.read(pendingConsentsProvider), isEmpty);
      expect(api.updatedDisplayName, 'Ștefan Ionescu');
      // Snackbar is still displayed by the root ToastOverlay!
      expect(
        find.text('Check your email to confirm the account.'),
        findsOneWidget,
      );
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'M2: failed consent recording at registration sets pendingConsentsProvider instead of swallowing',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final auth = _RecordingAuth();
      final api = _FakeAccountApi(failConsentDocs: {'privacy', 'terms'});
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
          ],
          child: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return const MaterialApp(
                localizationsDelegates: [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: Locale('en'),
                home: ToastOverlay(child: RegisterScreen()),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      await tester.tap(find.byKey(const Key('register_terms_checkbox')));
      await tester.tap(find.byKey(const Key('register_privacy_checkbox')));
      await tester.pump();

      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Ștefan Ionescu');
      await tester.enterText(textFields.at(1), 'ion.popescu@example.com');
      await tester.enterText(textFields.at(2), 'supersecret1');
      await tester.tap(find.byKey(const Key('register_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(auth.registerCalls, 1);
      expect(
        container.read(pendingConsentsProvider),
        equals(['privacy', 'terms']),
      );
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets(
    'H1: gated register does NOT auto-confirm an overlaying guest-upload dialog; hikes keep owner == null and prompt stays visible',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      resetGuestUploadPromptState();
      addTearDown(resetGuestUploadPromptState);

      final localHikes = [
        TrailEntity(
          id: 'local-1700000000000-1',
          name: 'Hike 1',
          created: DateTime.utc(2026, 11, 19),
          updated: DateTime.utc(2026, 11, 19),
          owner: null,
          localId: 'local-1700000000000-1',
          syncState: TrailSyncState.draft,
        ),
        TrailEntity(
          id: 'local-1700000000000-2',
          name: 'Hike 2',
          created: DateTime.utc(2026, 11, 19),
          updated: DateTime.utc(2026, 11, 19),
          owner: null,
          localId: 'local-1700000000000-2',
          syncState: TrailSyncState.draft,
        ),
      ];
      final fakeRepo = _InMemoryGuestRepo(localHikes);
      final consentDelay = Completer<void>();
      final auth = _RecordingAuth();
      final api = _FakeAccountApi(consentDelay: consentDelay);
      bool? gateResult;

      final testRouterProvider = Provider.autoDispose<GoRouter>((ref) {
        final refreshListenable = ref.watch(routerListenableProvider);
        return GoRouter(
          initialLocation: '/trail/42',
          refreshListenable: refreshListenable,
          redirect: (context, state) =>
              resolveRouterRedirect(ref, state.uri.toString()),
          routes: [
            GoRoute(
              path: '/trail/:id',
              builder: (context, _) => _GuestPromptShell(
                child: Scaffold(
                  body: Consumer(
                    builder: (context, ref, _) => Column(
                      children: [
                        const Text('trail-42'),
                        ElevatedButton(
                          onPressed: () async {
                            gateResult = await requireAccount(
                              context,
                              ref,
                              AccountReason.like,
                            );
                          },
                          child: const Text('like-btn'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AccountRoutes.register,
              builder: (context, state) => RegisterScreen(
                isGated: state.uri.queryParameters['gate'] == '1',
              ),
            ),
          ],
        );
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => auth),
            accountApiProvider.overrideWithValue(api),
            guestUploadServiceProvider.overrideWithValue(
              GuestUploadService(fakeRepo),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final router = ref.watch(testRouterProvider);
              return MaterialApp.router(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                routerConfig: router,
                builder: (context, child) => ToastOverlay(child: child!),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Open account gate -> tap Create account -> pushes /register?gate=1.
      await tester.tap(find.text('like-btn'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Create account'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(RegisterScreen), findsOneWidget);

      await tester.tap(find.byKey(const Key('register_terms_checkbox')));
      await tester.tap(find.byKey(const Key('register_privacy_checkbox')));
      await tester.pump();

      final textFields = find.byType(TextField);
      await tester.enterText(textFields.at(0), 'Ștefan Ionescu');
      await tester.enterText(textFields.at(1), 'ion.popescu@example.com');
      await tester.enterText(textFields.at(2), 'supersecret1');
      await tester.tap(find.byKey(const Key('register_submit_button')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      // Guest-upload dialog opened while post-register consent is still running.
      expect(
        find.byKey(const ValueKey('guest-upload-yes-btn')),
        findsOneWidget,
      );

      // Now finish consent recording so RegisterScreen tries to close itself.
      consentDelay.complete();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      // CRITICAL H1 ASSERTION: the guest-upload dialog must STILL be open
      // (NOT auto-confirmed by RegisterScreen popping it with `true`), and
      // both local hikes must still have owner == null!
      expect(
        find.byKey(const ValueKey('guest-upload-yes-btn')),
        findsOneWidget,
      );
      expect(localHikes.every((h) => h.owner == null), isTrue);
      expect(fakeRepo.reassignedCount, 0);

      // Dismiss dialog with "Later" -> RegisterScreen then closes and returns
      // to /trail/42 with gateResult == true and hikes still owner == null.
      await tester.tap(find.byKey(const ValueKey('guest-upload-later-btn')));
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(RegisterScreen), findsNothing);
      await tester.pumpAndSettle();
      expect(gateResult, isTrue);
      expect(find.text('trail-42'), findsOneWidget);
      expect(localHikes.every((h) => h.owner == null), isTrue);
      expect(fakeRepo.reassignedCount, 0);
      await tester.pump(const Duration(seconds: 5));
    },
  );
}

class _InMemoryGuestRepo implements GuestTrailRepository {
  _InMemoryGuestRepo(this.entities);

  final List<TrailEntity> entities;
  int reassignedCount = 0;

  @override
  Future<List<Trail>> findUnsyncedGuestTrails({String? forAccountId}) async =>
      entities
          .where((e) => e.owner == null)
          .map(
            (e) => Trail.empty().copyWith(
              id: '',
              localId: e.localId,
              name: e.name,
            ),
          )
          .toList();

  @override
  Future<List<String>> reassignAllToAccount({
    required String accountId,
    required String authorActorId,
  }) async {
    final ids = <String>[];
    for (final e in entities) {
      if (e.owner == null) {
        e.owner = accountId;
        ids.add(e.localId!);
        reassignedCount++;
      }
    }
    return ids;
  }

  @override
  Future<bool> reassignSingleToAccount({
    required String localId,
    required String accountId,
    required String authorActorId,
  }) async => false;

  @override
  Future<void> triggerSyncDrain() async {}
}

class _GuestPromptShell extends ConsumerWidget {
  const _GuestPromptShell({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<AsyncValue<UserEntity?>>(authProvider, (prev, next) {
      if (prev?.value?.id != next.value?.id && next.value != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (context.mounted) {
            unawaited(promptAndUploadGuestTrails(context, ref));
          }
        });
      }
    });
    return child;
  }
}
