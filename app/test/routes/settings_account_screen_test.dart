import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/base/actor_avatar.dart';
import 'package:hiiko/components/toast_overlay.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/routes/settings_account_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/util/account_routes.dart';

/// Stub Auth notifier that returns a fixture [UserEntity] synchronously so
/// the screen renders without touching ObjectBox or the network.
class _StubAuth extends Auth {
  int logoutCalls = 0;

  @override
  Future<UserEntity?> build() async => UserEntity(
    id: 'user-test-id',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-id',
    username: 'tester',
    preferredUsername: 'tester',
    email: 'tester@example.com',
    iri: 'https://example.com/u/tester',
    serverUrl: 'https://example.com',
    created: DateTime(2024),
    updated: DateTime(2024),
    avatar: null,
  );

  @override
  Future<void> logout() async {
    logoutCalls++;
    state = const AsyncData(null);
  }
}

class _GuestStubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _OnlineTrue extends OnlineStatus {
  @override
  bool build() => true;
}

void main() {
  // Skipped: the bio section now uses HiikoRichTextEditor, which
  // constructs a webview_flutter WebViewController synchronously in
  // initState. No WebViewPlatform is registered in the widget-test
  // environment, so the widget throws before rendering. Needs a fake
  // WebViewPlatform test double to re-enable.
  testWidgets(
    'account screen renders all five sections in fixed order',
    skip: true,
    (tester) async {
      // The screen may carry long content; give the test a tall viewport so
      // the lazily-built ListView mounts all rows at once.
      tester.view.physicalSize = const Size(1080, 4000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            settingsProvider.overrideWithValue(
              const Settings(id: '1', bio: 'hello'),
            ),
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
            home: SettingsAccountScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // AppBar title.
      expect(find.text('Account'), findsOneWidget);

      // Bio section header — also appears as TextField hint text.
      expect(find.text('Add Bio'), findsWidgets);

      // Bio text field.
      expect(find.byType(TextField), findsWidgets);

      // Change email and Change password list tiles.
      expect(find.text('Change email'), findsOneWidget);
      expect(find.text('Change password'), findsOneWidget);

      // Delete account tile — last row.
      expect(find.text('Delete Account'), findsWidgets);

      // TODO: tap-to-save assertions require apiProvider/HTTP override fixtures
      // that the current test harness does not provide. The network paths are
      // covered by acceptance criteria and integration testing.
    },
  );

  group('resolveDeleteAccountErrorMessage', () {
    test('returns Romanian reauth message for ReauthRequiredException', () {
      final ro = AppLocalizationsRo();
      expect(
        resolveDeleteAccountErrorMessage(const ReauthRequiredException(), ro),
        'Pentru siguranță, intră din nou în cont și apoi șterge contul.',
      );
    });

    test('returns reauth message for raw 403 reauth_required DioException', () {
      final en = AppLocalizationsEn();
      final err = DioException(
        requestOptions: RequestOptions(path: '/account/delete'),
        response: Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/account/delete'),
          statusCode: 403,
          data: {'error': 'reauth_required'},
        ),
        type: DioExceptionType.badResponse,
      );
      expect(
        resolveDeleteAccountErrorMessage(err, en),
        en.delete_account_reauth,
      );
    });

    test('returns wrong_username_or_password for InvalidPasswordException', () {
      final en = AppLocalizationsEn();
      expect(
        resolveDeleteAccountErrorMessage(const InvalidPasswordException(), en),
        en.wrong_username_or_password,
      );
    });

    test('returns wrong_username_or_password for 400 invalid_password DioException', () {
      final en = AppLocalizationsEn();
      final err = DioException(
        requestOptions: RequestOptions(path: '/account/delete'),
        response: Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/account/delete'),
          statusCode: 400,
          data: {'error': 'invalid_password'},
        ),
        type: DioExceptionType.badResponse,
      );
      expect(
        resolveDeleteAccountErrorMessage(err, en),
        en.wrong_username_or_password,
      );
    });

    test('returns wrong_username_or_password for other 403 responses', () {
      final en = AppLocalizationsEn();
      final err = DioException(
        requestOptions: RequestOptions(path: '/account/delete'),
        response: Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/account/delete'),
          statusCode: 403,
          data: {'error': 'invalid_password'},
        ),
        type: DioExceptionType.badResponse,
      );
      expect(
        resolveDeleteAccountErrorMessage(err, en),
        en.wrong_username_or_password,
      );
    });

    test('returns error_saving_settings for non-403 failures', () {
      final en = AppLocalizationsEn();
      expect(
        resolveDeleteAccountErrorMessage(Exception('boom'), en),
        en.error_saving_settings,
      );
    });

    test('handles unified ApiErrorEnvelope codes without legacy error key', () {
      final en = AppLocalizationsEn();
      final reauthErr = DioException(
        requestOptions: RequestOptions(path: '/account/delete'),
        response: Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/account/delete'),
          statusCode: 403,
          data: {'code': 'reauth_required', 'message': 'Reauth required'},
        ),
        type: DioExceptionType.badResponse,
      );
      expect(isReauthRequiredError(reauthErr), isTrue);
      expect(resolveDeleteAccountErrorMessage(reauthErr, en), en.delete_account_reauth);

      final invalidPwErr = DioException(
        requestOptions: RequestOptions(path: '/account/delete'),
        response: Response<Map<String, dynamic>>(
          requestOptions: RequestOptions(path: '/account/delete'),
          statusCode: 400,
          data: {'code': 'invalid_password', 'message': 'Invalid password'},
        ),
        type: DioExceptionType.badResponse,
      );
      expect(resolveDeleteAccountErrorMessage(invalidPwErr, en), en.wrong_username_or_password);
    });
  });

  group('DeleteAccountDialog', () {
    testWidgets('allows confirming with empty password for OAuth-only users', (
      tester,
    ) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  result = await showDialog<String>(
                    context: context,
                    builder: (_) => DeleteAccountDialog(
                      l10n: AppLocalizations.of(context)!,
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, 'Șterge contul'));
      await tester.pumpAndSettle();

      expect(result, '');
    });
  });

  group('handleDeleteAccountError', () {
    testWidgets(
      '400 invalid_password shows wrong_username_or_password toast without signing out',
      (tester) async {
        final auth = _StubAuth();
        final router = GoRouter(
          initialLocation: '/settings/account',
          routes: [
            GoRoute(
              path: '/settings/account',
              builder: (context, _) => Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () => handleDeleteAccountError(
                      context,
                      ref,
                      AppLocalizations.of(context)!,
                      const InvalidPasswordException(),
                    ),
                    child: const Text('trigger-err'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AccountRoutes.login,
              builder: (_, _) => const Scaffold(body: Text('login-screen')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authProvider.overrideWith(() => auth)],
            child: MaterialApp.router(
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
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('trigger-err'));
        await tester.pump();
        await tester.pump();

        expect(
          find.text(AppLocalizationsEn().wrong_username_or_password),
          findsOneWidget,
        );
        expect(auth.logoutCalls, 0);
        expect(find.text('login-screen'), findsNothing);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      '403 reauth_required shows delete_account_reauth dialog with action button that logs out and navigates to /login',
      (tester) async {
        final auth = _StubAuth();
        final router = GoRouter(
          initialLocation: '/settings/account',
          routes: [
            GoRoute(
              path: '/settings/account',
              builder: (context, _) => Scaffold(
                body: Consumer(
                  builder: (context, ref, _) => ElevatedButton(
                    onPressed: () => handleDeleteAccountError(
                      context,
                      ref,
                      AppLocalizations.of(context)!,
                      const ReauthRequiredException(),
                    ),
                    child: const Text('trigger-reauth'),
                  ),
                ),
              ),
            ),
            GoRoute(
              path: AccountRoutes.login,
              builder: (_, _) => const Scaffold(body: Text('login-screen')),
            ),
          ],
        );
        addTearDown(router.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [authProvider.overrideWith(() => auth)],
            child: MaterialApp.router(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              routerConfig: router,
              builder: (context, child) => ToastOverlay(child: child!),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('trigger-reauth'));
        await tester.pumpAndSettle();

        expect(
          find.text(
            'Pentru siguranță, intră din nou în cont și apoi șterge contul.',
          ),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('delete-account-reauth-btn')),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('delete-account-reauth-btn')),
        );
        await tester.pumpAndSettle();

        expect(auth.logoutCalls, 1);
        expect(find.text('login-screen'), findsOneWidget);
      },
    );
  });

  group('guest account & local initials avatar', () {
    testWidgets(
      'SettingsAccountScreen as guest renders sign-in prompt and zero "null" or DiceBear text',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_GuestStubAuth.new),
              onlineStatusProvider.overrideWith(_OnlineTrue.new),
              settingsProvider.overrideWithValue(null),
            ],
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: SettingsAccountScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('null'), findsNothing);
        expect(find.text('Ai nevoie de un cont'), findsOneWidget);
        expect(find.text('Intră în cont'), findsOneWidget);
      },
    );

    testWidgets(
      'ActorAvatar with no imageUrl renders local initials without DiceBear',
      (tester) async {
        var networkCalled = false;
        debugAvatarImageProviderFactory = (url) {
          networkCalled = true;
          return NetworkImage(url);
        };
        addTearDown(() => debugAvatarImageProviderFactory = null);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_GuestStubAuth.new),
              onlineStatusProvider.overrideWith(_OnlineTrue.new),
              settingsProvider.overrideWithValue(null),
            ],
            child: const MaterialApp(
              home: Scaffold(
                body: ActorAvatar(
                  actorId: 'actor-2',
                  imageUrl: null,
                  nameSeed: 'Grigore Ursu',
                  radius: 24,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(networkCalled, isFalse);
        expect(find.text('GU'), findsOneWidget);
      },
    );
  });
}
