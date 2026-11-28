import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/routes/settings_climbs_screen.dart';
import 'package:hiiko/routes/settings_screen.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _StubAuth extends Auth {
  @override
  Future<UserEntity?> build() async => null;
}

class _MemoryOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  SmartOutdoorPrefs current = const SmartOutdoorPrefs();

  @override
  Future<SmartOutdoorPrefs> load() async => current;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    current = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    current = transform(current);
    return current;
  }
}

void main() {
  testWidgets(
    'SettingsClimbsScreen renders localized navClimbs* options and persists selection via SmartOutdoorPrefsStore',
    (tester) async {
      final store = _MemoryOutdoorPrefsStore();

      await tester.pumpWidget(
        ProviderScope(
          overrides: [smartOutdoorPrefsStoreProvider.overrideWithValue(store)],
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: SettingsClimbsScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(l10n.navClimbsTitle), findsOneWidget);
      expect(find.text(l10n.navClimbsAutoSwitchLabel), findsOneWidget);
      expect(find.text(l10n.navClimbsAutoSwitchOff), findsOneWidget);
      expect(find.text(l10n.navClimbsAutoSwitchClimbs), findsOneWidget);
      expect(find.text(l10n.navClimbsAutoSwitchBoth), findsOneWidget);

      // Default is climbsOnly.
      final initialGroup = tester.widget<RadioGroup<ClimbsAutoSwitchMode>>(
        find.byKey(const ValueKey('nav-climbs-auto-switch-group')),
      );
      expect(initialGroup.groupValue, ClimbsAutoSwitchMode.climbsOnly);

      // Select "Urcări și coborâri" (both).
      await tester.tap(find.byKey(const ValueKey('nav-climbs-mode-both')));
      await tester.pumpAndSettle();
      expect(store.current.climbsAutoSwitchMode, ClimbsAutoSwitchMode.both);

      // Select "Oprit" (off).
      await tester.tap(find.byKey(const ValueKey('nav-climbs-mode-off')));
      await tester.pumpAndSettle();
      expect(store.current.climbsAutoSwitchMode, ClimbsAutoSwitchMode.off);
    },
  );

  testWidgets(
    'SettingsClimbsScreen supports direct prefsStore injection',
    (tester) async {
      final injectedStore = _MemoryOutdoorPrefsStore()
        ..current = const SmartOutdoorPrefs(
          climbsAutoSwitchMode: ClimbsAutoSwitchMode.off,
        );

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            home: SettingsClimbsScreen(prefsStore: injectedStore),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final initialGroup = tester.widget<RadioGroup<ClimbsAutoSwitchMode>>(
        find.byKey(const ValueKey('nav-climbs-auto-switch-group')),
      );
      expect(initialGroup.groupValue, ClimbsAutoSwitchMode.off);

      await tester.tap(find.byKey(const ValueKey('nav-climbs-mode-both')));
      await tester.pumpAndSettle();
      expect(injectedStore.current.climbsAutoSwitchMode, ClimbsAutoSwitchMode.both);
    },
  );

  test(
    'SmartOutdoorPrefsStore persists ClimbsAutoSwitchMode across disk reloads',
    () async {
      final tempDir = Directory.systemTemp.createTempSync('settings_climbs_disk_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final store1 = SmartOutdoorPrefsStore(directory: () async => tempDir);
      await store1.update(
        (p) => p.copyWith(climbsAutoSwitchMode: ClimbsAutoSwitchMode.both),
      );

      final store2 = SmartOutdoorPrefsStore(directory: () async => tempDir);
      final reloaded = await store2.load();
      expect(reloaded.climbsAutoSwitchMode, ClimbsAutoSwitchMode.both);
    },
  );

  testWidgets(
    'SettingsScreen shows Upcoming climbs row and navigates to /settings/climbs',
    (tester) async {
      final store = _MemoryOutdoorPrefsStore();

      final router = GoRouter(
        initialLocation: '/settings',
        routes: [
          GoRoute(
            path: '/settings',
            builder: (_, _) => const SettingsScreen(),
            routes: [
              GoRoute(
                path: 'climbs',
                builder: (_, _) => const SettingsClimbsScreen(),
              ),
            ],
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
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
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.navClimbsTitle), findsOneWidget);

      await tester.tap(find.text(l10n.navClimbsTitle));
      await tester.pumpAndSettle();

      expect(find.byType(SettingsClimbsScreen), findsOneWidget);
      expect(find.text(l10n.navClimbsAutoSwitchLabel), findsOneWidget);
    },
  );
}
