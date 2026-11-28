
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/oauth_provider.dart';
import 'package:hiiko/provider/account_provider.dart';
import 'package:hiiko/provider/auth_methods_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/router_provider.dart';
import 'package:hiiko/provider/welcome/server_compatibility_provider.dart';
import 'package:hiiko/provider/welcome/welcome_seen_provider.dart';
import 'package:hiiko/routes/consent_screen.dart';
import 'package:hiiko/routes/login_screen.dart';
import 'package:hiiko/routes/onboarding/onboarding_flow_screen.dart';
import 'package:hiiko/routes/register_screen.dart';
import 'package:hiiko/routes/welcome_screen.dart';
import 'package:hiiko/services/account_api.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/account_routes.dart';
import 'package:hiiko/util/app_config.dart';

class _FakeAuth extends Auth {
  _FakeAuth([this._initial]);

  final UserEntity? _initial;

  @override
  Future<UserEntity?> build() async => _initial;
}

class _StubAccountApi extends AccountApi {
  @override
  Future<LegalDocument> getLegalDocument(String doc) async => LegalDocument(
    document: doc,
    version: '1.0',
    title: doc,
    bodyMd: 'Policy body',
  );
}

UserEntity _signedInUser() => UserEntity(
  id: 'u-upgrade',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'a-upgrade',
  username: 'hiker',
  preferredUsername: 'hiker',
  email: 'hiker@example.ro',
  iri: '$kDefaultServerUrl/u/hiker',
  serverUrl: kDefaultServerUrl,
  created: DateTime.utc(2026, 11, 26),
  updated: DateTime.utc(2026, 11, 26),
);

void main() {
  group('shouldShowOnboarding upgrade guard', () {
    test('returns true only on a genuine fresh install', () {
      expect(
        shouldShowOnboarding(
          welcomeSeen: false,
          hasExistingSession: false,
          onboardingDone: false,
        ),
        isTrue,
      );
    });

    test('returns false for upgraded users with welcomeSeen == true', () {
      expect(
        shouldShowOnboarding(
          welcomeSeen: true,
          hasExistingSession: false,
          onboardingDone: false,
        ),
        isFalse,
      );
    });

    test('returns false for upgraded users with an existing session', () {
      expect(
        shouldShowOnboarding(
          welcomeSeen: false,
          hasExistingSession: true,
          onboardingDone: false,
        ),
        isFalse,
      );
    });

    test('returns false when onboardingDone == true', () {
      expect(
        shouldShowOnboarding(
          welcomeSeen: false,
          hasExistingSession: false,
          onboardingDone: true,
        ),
        isFalse,
      );
    });

    test('returns false whenever multiple flags are true', () {
      expect(
        shouldShowOnboarding(
          welcomeSeen: true,
          hasExistingSession: true,
          onboardingDone: true,
        ),
        isFalse,
      );
    });
  });

  group('resolveNearestOnboardingMassif', () {
    test('falls back to Bucegi when coordinates are absent', () {
      final massif = resolveNearestOnboardingMassif();
      expect(massif.id, 'bucegi');
      expect(massif.name, 'Bucegi');
    });

    test('picks the closest Carpathian massif for given coordinates', () {
      expect(
        resolveNearestOnboardingMassif(lat: 45.60, lon: 24.74).id,
        'fagaras',
      );
      expect(
        resolveNearestOnboardingMassif(lat: 45.36, lon: 22.89).id,
        'retezat',
      );
      expect(
        resolveNearestOnboardingMassif(
          lat: 46.96,
          lon: 25.95,
          massifs: kDefaultRomanianMassifs,
        ).id,
        'ceahlau',
      );
    });
  });

  group('OnboardingFlowScreen end-to-end flow', () {
    testWidgets('A07 uses Continuă, A11 shows single Mai târziu, buttons are pills', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(null)),
            welcomeSeenStoreProvider.overrideWithValue(
              WelcomeSeenStore.inMemory(seen: false),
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
            locale: Locale('ro'),
            home: OnboardingFlowScreen(
              initialStep: OnboardingStep.notifications,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // A11: single "Mai târziu" (bottom only) and pill primary button.
      expect(find.text('Mai târziu'), findsOneWidget);
      final elevated = tester.widget<ElevatedButton>(
        find.byType(ElevatedButton).first,
      );
      expect(
        elevated.style?.shape?.resolve(const <WidgetState>{}),
        isA<StadiumBorder>(),
      );

      // Move to A07 emergency step and verify "Continuă" (not "Continuați").
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(null)),
            welcomeSeenStoreProvider.overrideWithValue(
              WelcomeSeenStore.inMemory(seen: false),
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
            locale: Locale('ro'),
            home: OnboardingFlowScreen(
              key: ValueKey('step-emergency'),
              initialStep: OnboardingStep.emergency,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Continuă'), findsOneWidget);
      expect(find.text('Continuați'), findsNothing);
    });
  });

  group('Router registration for AccountRoutes.onboarding', () {
    test(
      'registers /onboarding and permits guests while redirecting signed-in users appropriately',
      () async {
        final guestContainer = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(null)),
            welcomeSeenStoreProvider.overrideWithValue(
              WelcomeSeenStore.inMemory(seen: false),
            ),
          ],
        );
        addTearDown(guestContainer.dispose);
        await guestContainer.read(authProvider.future);

        final router = guestContainer.read(routerProvider);
        final paths = <String>[];
        void collect(List<RouteBase> routes) {
          for (final route in routes) {
            if (route is GoRoute) {
              paths.add(route.path);
              collect(route.routes);
            } else if (route is ShellRoute) {
              collect(route.routes);
            }
          }
        }

        collect(router.configuration.routes);
        expect(paths, contains(AccountRoutes.onboarding));

        final guestRef = guestContainer.read(Provider<Ref>((ref) => ref));
        expect(
          resolveRouterRedirect(guestRef, AccountRoutes.onboarding),
          isNull,
        );

        final signedInContainer = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(_signedInUser())),
            welcomeSeenStoreProvider.overrideWithValue(
              WelcomeSeenStore.inMemory(seen: false),
            ),
          ],
        );
        addTearDown(signedInContainer.dispose);
        await signedInContainer.read(authProvider.future);
        final signedInRef = signedInContainer.read(Provider<Ref>((ref) => ref));

        // Signed-in upgraded user without pending consents skips /onboarding -> /map.
        expect(
          resolveRouterRedirect(signedInRef, AccountRoutes.onboarding),
          '/map',
        );

        // Signed-in user with pending consents is routed to consent screen.
        signedInContainer.read(pendingConsentsProvider.notifier).setPending([
          'privacy',
        ]);
        expect(
          resolveRouterRedirect(signedInRef, AccountRoutes.onboarding),
          AccountRoutes.consent,
        );
      },
    );
  });

  group('320x568 @ 1.3x zero RenderFlex overflow & tooltips', () {
    Future<void> pumpCompact(
      WidgetTester tester, {
      required Widget child,
      required List<dynamic> overrides,
      Brightness brightness = Brightness.light,
    }) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: overrides.cast(),
          child: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(1.3),
              disableAnimations: true,
            ),
            child: MaterialApp(
              theme: brightness == Brightness.dark
                  ? AppTheme.darkTheme
                  : AppTheme.lightTheme,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: child,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }
    testWidgets(
      'WelcomeScreen, LoginScreen, RegisterScreen, and ConsentScreen have zero overflow at 320x568 @ 1.3x and tooltips on IconButtons',
      (tester) async {
        final baseOverrides = [
          authProvider.overrideWith(() => _FakeAuth(null)),
          selectedServerIncompatibleProvider.overrideWithValue(false),
          authMethodsProvider.overrideWith(
            (ref) async => const AuthMethods(
              signupDisabled: false,
              oauthProviders: [
                OAuthProvider(
                  name: 'google',
                  displayName: 'Google',
                  state: 's',
                  codeVerifier: 'c',
                  url: 'https://example.com/oauth',
                ),
              ],
            ),
          ),
          accountApiProvider.overrideWithValue(_StubAccountApi()),
          welcomeSeenStoreProvider.overrideWithValue(
            WelcomeSeenStore.inMemory(seen: false),
          ),
        ];

        for (final screen in const <Widget>[
          WelcomeScreen(),
          LoginScreen(),
          RegisterScreen(),
          ConsentScreen(),
        ]) {
          await pumpCompact(tester, overrides: baseOverrides, child: screen);
          expect(tester.takeException(), isNull, reason: '${screen.runtimeType}');
          for (final iconButton in tester.widgetList<IconButton>(
            find.byType(IconButton),
          )) {
            expect(
              iconButton.tooltip,
              isNotNull,
              reason: '${screen.runtimeType} IconButton must set tooltip',
            );
            expect(iconButton.tooltip!.trim(), isNotEmpty);
          }
        }
      },
    );
  });
}
