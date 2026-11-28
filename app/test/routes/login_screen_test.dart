import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/welcome/oauth_provider_buttons.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/oauth_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/welcome/server_compatibility_provider.dart';
import 'package:hiiko/routes/login_screen.dart';
import 'package:hiiko/util/oauth_app_state.dart';

class _SignedOutAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _FailingOAuthAuth extends Auth {
  _FailingOAuthAuth(this.errorToEmit);

  final Object errorToEmit;

  @override
  Future<UserEntity?> build() async => null;

  @override
  Future<UserEntity?> loginWithOAuth(OAuthProvider provider) async {
    state = AsyncError(errorToEmit, StackTrace.current);
    return null;
  }
}

void main() {
  testWidgets(
    'LoginScreen renders OAuthProviderButtons from argument-free authMethodsProvider',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const googleProvider = OAuthProvider(
        name: 'google',
        displayName: 'Google',
        state: 'st1',
        codeVerifier: 'cv1',
        url: 'https://accounts.google.com/o/oauth2/auth',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_SignedOutAuth.new),
            selectedServerIncompatibleProvider.overrideWithValue(false),
            authMethodsProvider.overrideWith(
              (ref) async => const AuthMethods(
                signupDisabled: false,
                oauthProviders: [googleProvider],
              ),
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
            home: LoginScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      expect(find.byType(OAuthProviderButtons), findsOneWidget);
      expect(find.text('Google'), findsOneWidget);
    },
  );

  testWidgets(
    'A13: OAuth login failure on LoginScreen emits exactly one localized toast (no double toast)',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const googleProvider = OAuthProvider(
        name: 'google',
        displayName: 'Google',
        state: 'st1',
        codeVerifier: 'cv1',
        url: 'https://accounts.google.com/o/oauth2/auth',
      );
      const oauthError = OAuthAppStateException(
        OAuthAppStateFailure.rateLimited,
      );
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _FailingOAuthAuth(oauthError)),
            selectedServerIncompatibleProvider.overrideWithValue(false),
            authMethodsProvider.overrideWith(
              (ref) async => const AuthMethods(
                signupDisabled: false,
                oauthProviders: [googleProvider],
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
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
                home: LoginScreen(),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Google'));
      await tester.pump();

      final toasts = container.read(toastProvider);
      expect(toasts, hasLength(1));
      expect(
        toasts.single.text,
        oauthError.localizedMessage(lookupAppLocalizations(const Locale('en'))),
      );
    },
  );

  testWidgets(
    'A13: DioException during OAuth login on LoginScreen emits a single toast',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const googleProvider = OAuthProvider(
        name: 'google',
        displayName: 'Google',
        state: 'st1',
        codeVerifier: 'cv1',
        url: 'https://accounts.google.com/o/oauth2/auth',
      );
      final req = RequestOptions(path: '/auth/oauth');
      final dioErr = DioException(
        requestOptions: req,
        response: Response<dynamic>(
          requestOptions: req,
          statusCode: 400,
          data: {'message': 'Failed to authenticate.'},
        ),
        type: DioExceptionType.badResponse,
      );
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _FailingOAuthAuth(dioErr)),
            selectedServerIncompatibleProvider.overrideWithValue(false),
            authMethodsProvider.overrideWith(
              (ref) async => const AuthMethods(
                signupDisabled: false,
                oauthProviders: [googleProvider],
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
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
                home: LoginScreen(),
              );
            },
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));

      await tester.tap(find.text('Google'));
      await tester.pump();

      final toasts = container.read(toastProvider);
      expect(toasts, hasLength(1));
      expect(
        toasts.single.text,
        lookupAppLocalizations(const Locale('en')).wrong_username_or_password,
      );
    },
  );

  group('authErrorMessage', () {
    final l10n = lookupAppLocalizations(const Locale('en'));

    DioException dioWith(Object? data, {int status = 400, String? message}) {
      final req = RequestOptions(path: '/auth/login');
      return DioException(
        requestOptions: req,
        message: message,
        response: Response<dynamic>(
          requestOptions: req,
          statusCode: status,
          data: data,
        ),
        type: DioExceptionType.badResponse,
      );
    }

    test('non-JSON body (proxy HTML 502) falls back to the localized message',
        () {
      expect(
        authErrorMessage(
          dioWith(
            '<html>Bad Gateway</html>',
            status: 502,
            message: 'The request returned an invalid status code of 502.',
          ),
          l10n,
        ),
        l10n.something_went_wrong,
      );
    });

    test('a cancelled request shows nothing', () {
      final err = DioException(
        requestOptions: RequestOptions(path: '/auth/login'),
        type: DioExceptionType.cancel,
        message: 'cancelled',
      );
      expect(authErrorMessage(err, l10n), isNull);
    });

    test('localizes OAuthAppStateException', () {
      const err = OAuthAppStateException(OAuthAppStateFailure.rejected);
      expect(authErrorMessage(err, l10n), err.localizedMessage(l10n));
    });

    test('maps Failed to authenticate. to wrong_username_or_password', () {
      expect(
        authErrorMessage(dioWith({'message': 'Failed to authenticate.'}), l10n),
        l10n.wrong_username_or_password,
      );
    });

    test('maps email and username validation_not_unique codes', () {
      expect(
        authErrorMessage(
          dioWith({
            'data': {
              'email': {'code': 'validation_not_unique'},
            },
          }),
          l10n,
        ),
        l10n.email_not_unique,
      );
      expect(
        authErrorMessage(
          dioWith({
            'detail': {
              'data': {
                'username': {'code': 'validation_not_unique'},
              },
            },
          }),
          l10n,
        ),
        l10n.username_not_unique,
      );
    });

    test('maps connection failures to the localized offline message', () {
      for (final type in [
        DioExceptionType.connectionError,
        DioExceptionType.connectionTimeout,
        DioExceptionType.sendTimeout,
        DioExceptionType.receiveTimeout,
      ]) {
        expect(
          authErrorMessage(
            DioException(
              requestOptions: RequestOptions(path: '/auth/login'),
              type: type,
              message: 'The connection errored: Failed host lookup',
            ),
            l10n,
          ),
          l10n.offline_action_unavailable,
          reason: '$type',
        );
      }
    });

    test('returns null (no toast) when the user cancels the OAuth sheet', () {
      expect(
        authErrorMessage(
          PlatformException(code: 'CANCELED', message: 'User canceled login'),
          l10n,
        ),
        isNull,
      );
    });

    test('falls back cleanly on non-JSON DioException and generic errors', () {
      expect(
        authErrorMessage(dioWith('not-json', message: 'Socket closed'), l10n),
        l10n.something_went_wrong,
      );
      expect(
        authErrorMessage(dioWith('not-json'), l10n),
        l10n.something_went_wrong,
      );
      expect(
        authErrorMessage(Exception('boom'), l10n),
        l10n.something_went_wrong,
      );
    });
  });
}
