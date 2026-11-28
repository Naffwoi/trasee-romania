import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/routes/settings_screen.dart';

class _GuestAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _SignedInAuth extends Auth {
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
}

Widget _wrapSettings(Auth Function() authFactory) => ProviderScope(
  overrides: [authProvider.overrideWith(authFactory)],
  child: const MaterialApp(
    localizationsDelegates: [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: Locale('en'),
    home: SettingsScreen(),
  ),
);

void main() {
  testWidgets(
    'guest settings screen hides My Account and Logout, shows 8 rows and version line',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrapSettings(_GuestAuth.new));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_CleanSettingsRow',
        ),
        findsNWidgets(10),
      );
      expect(find.text('My Account'), findsNothing);
      expect(find.text('Log out'), findsNothing);
      expect(find.text('Logout'), findsNothing);
      expect(find.byKey(const ValueKey('settings-version-line')), findsOneWidget);

      expect(find.text('Privacy'), findsOneWidget);
      expect(find.text('Language and units'), findsOneWidget);
      expect(find.text('Notifications'), findsOneWidget);
      expect(find.text('Categories'), findsOneWidget);
      expect(find.text('Offline maps'), findsOneWidget);
      expect(find.text('Upcoming climbs'), findsOneWidget);
      expect(find.text('Appearance'), findsOneWidget);
      expect(find.text('About'), findsWidgets);
    },
  );

  testWidgets(
    'signed-in settings screen shows all 11 rows including My Account and Privacy under Account',
    (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrapSettings(_SignedInAuth.new));
      await tester.pumpAndSettle();

      expect(
        find.byWidgetPredicate(
          (w) => w.runtimeType.toString() == '_CleanSettingsRow',
        ),
        findsNWidgets(11),
      );
      expect(find.text('My Account'), findsOneWidget);
      expect(find.byKey(const ValueKey('settings-version-line')), findsOneWidget);
      expect(find.text('Privacy'), findsOneWidget);
    },
  );
}
