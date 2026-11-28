import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/routes/settings_appearance_screen.dart';
import 'package:hiiko/theme/colors.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _MemoryOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _MemoryOutdoorPrefsStore(this._prefs);

  SmartOutdoorPrefs _prefs;
  int saveCount = 0;

  SmartOutdoorPrefs get current => _prefs;

  @override
  Future<SmartOutdoorPrefs> load() async => _prefs;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    saveCount++;
    _prefs = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(_prefs);
    await save(next);
    return next;
  }
}

double wcagContrastRatio(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

void main() {
  group('AppTheme colorScheme.error WCAG contrast (>= 4.5:1)', () {
    test('lightTheme fixes pale #FEF2F2 error bug and meets WCAG AA >= 4.5:1', () {
      final light = AppTheme.lightTheme;
      final scheme = light.colorScheme;

      expect(scheme.error, const Color(0xFFB62F24));
      expect(scheme.onError, Colors.white);
      expect(scheme.errorContainer, const Color(0xFFF8E5E2));
      expect(scheme.onErrorContainer, const Color(0xFF8F2219));

      expect(
        wcagContrastRatio(scheme.error, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        wcagContrastRatio(scheme.error, scheme.onError),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        wcagContrastRatio(scheme.onErrorContainer, scheme.errorContainer),
        greaterThanOrEqualTo(4.5),
      );
    });

    test('darkTheme error #F87171 meets WCAG AA >= 4.5:1 on backgroundDark', () {
      final dark = AppTheme.darkTheme;
      final scheme = dark.colorScheme;

      expect(scheme.error, const Color(0xFFF87171));
      expect(scheme.onError, const Color(0xFF450A0A));
      expect(scheme.errorContainer, const Color(0xFF5C1915));
      expect(scheme.onErrorContainer, const Color(0xFFFEE2E2));

      expect(
        wcagContrastRatio(scheme.error, AppColors.backgroundDark),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        wcagContrastRatio(scheme.error, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        wcagContrastRatio(scheme.error, scheme.onError),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        wcagContrastRatio(scheme.onErrorContainer, scheme.errorContainer),
        greaterThanOrEqualTo(4.5),
      );
    });
  });

  group('OutdoorTokens variants and WCAG contrast', () {
    test('sunMode provides 21:1 inkPrimary vs canvas, opaque border, and >= 4.5:1 statuses', () {
      const sun = OutdoorTokens.sun();

      expect(sun.isSunMode, isTrue);
      expect(OutdoorTokens.sunMode(), equals(sun));
      expect(sun.canvas, const Color(0xFFFFFFFF));
      expect(sun.surfaceCard, const Color(0xFFFFFFFF));
      expect(sun.inkPrimary, const Color(0xFF000000));
      expect(sun.inkSecondary, const Color(0xFF000000));
      expect(wcagContrastRatio(sun.inkPrimary, sun.canvas), closeTo(21.0, 0.01));

      expect(sun.hairlineBorder.a, equals(1.0));
      expect(wcagContrastRatio(sun.hairlineBorder, sun.canvas), greaterThanOrEqualTo(10.0));
      expect(sun.borderWidth, equals(1.5));

      expect(sun.actionPrimary, const Color(0xFF0F3F35));
      expect(sun.statusDanger, const Color(0xFF991B1B));

      expect(wcagContrastRatio(sun.actionPrimary, sun.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(sun.actionPrimary, sun.onActionPrimary), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(sun.statusSafe, sun.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(sun.statusWarning, sun.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(sun.statusDanger, sun.surfaceCard), greaterThanOrEqualTo(7.0));
      expect(wcagContrastRatio(sun.statusInfo, sun.surfaceCard), greaterThanOrEqualTo(4.5));
    });

    test('light and dark OutdoorTokens semantic statuses meet >= 4.5:1 on surfaceCard', () {
      const light = OutdoorTokens.light();
      const dark = OutdoorTokens.dark();

      expect(light.isSunMode, isFalse);
      expect(light.borderWidth, equals(1.0));
      expect(wcagContrastRatio(light.inkPrimary, light.canvas), greaterThanOrEqualTo(12.0));
      expect(wcagContrastRatio(light.inkSecondary, light.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(light.actionPrimary, light.surfaceCard), greaterThanOrEqualTo(7.0));
      expect(wcagContrastRatio(light.actionPrimary, light.onActionPrimary), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(light.statusSafe, light.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(light.statusWarning, light.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(light.statusDanger, light.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(light.statusInfo, light.surfaceCard), greaterThanOrEqualTo(4.5));

      expect(dark.isSunMode, isFalse);
      expect(dark.canvas, AppColors.backgroundDark);
      expect(wcagContrastRatio(dark.inkPrimary, dark.canvas), greaterThanOrEqualTo(12.0));
      expect(wcagContrastRatio(dark.inkSecondary, dark.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(dark.actionPrimary, dark.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(dark.actionPrimary, dark.onActionPrimary), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(dark.statusSafe, dark.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(dark.statusWarning, dark.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(dark.statusDanger, dark.surfaceCard), greaterThanOrEqualTo(4.5));
      expect(wcagContrastRatio(dark.statusInfo, dark.surfaceCard), greaterThanOrEqualTo(4.5));
    });

    test('copyWith and lerp interpolate OutdoorTokens cleanly', () {
      const light = OutdoorTokens.light();
      const sun = OutdoorTokens.sun();

      final copied = light.copyWith(isSunMode: true, canvas: const Color(0xFFFAFAFA));
      expect(copied.isSunMode, isTrue);
      expect(copied.canvas, const Color(0xFFFAFAFA));
      expect(copied.actionPrimary, light.actionPrimary);

      final mid = light.lerp(sun, 0.75);
      expect(mid.isSunMode, isTrue);
      expect(light.lerp(null, 0.5), same(light));
    });

    test('tabularMetricStyle attaches tabularFigures while preserving base style', () {
      const base = TextStyle(fontSize: 24, fontWeight: FontWeight.w700);
      final styled = tabularMetricStyle(base);

      expect(styled.fontSize, 24);
      expect(styled.fontWeight, FontWeight.w700);
      expect(styled.fontFeatures, contains(const FontFeature.tabularFigures()));
    });

    test('DI-10 shouldSuggestSunMode suggests non-forced sun mode during daytime/bright nav', () {
      expect(
        shouldSuggestSunMode(
          localTime: DateTime(2026, 7, 15, 13, 0),
          isNavigationActive: true,
          sunModeEnabled: false,
        ),
        isTrue,
      );
      expect(
        shouldSuggestSunMode(
          localTime: DateTime(2026, 7, 15, 21, 30),
          isNavigationActive: true,
          sunModeEnabled: false,
        ),
        isFalse,
      );
      expect(
        shouldSuggestSunMode(
          localTime: DateTime(2026, 7, 15, 21, 30),
          isNavigationActive: true,
          sunModeEnabled: false,
          ambientLux: 15000,
        ),
        isTrue,
      );
      expect(
        shouldSuggestSunMode(
          localTime: DateTime(2026, 7, 15, 13, 0),
          isNavigationActive: false,
          sunModeEnabled: false,
        ),
        isFalse,
      );
      expect(
        shouldSuggestSunMode(
          localTime: DateTime(2026, 7, 15, 13, 0),
          isNavigationActive: true,
          sunModeEnabled: true,
        ),
        isFalse,
      );
    });
  });

  group('ThemeExtension<OutdoorTokens> presence and SettingsAppearanceScreen Sun Mode', () {
    testWidgets('Theme.of(context).extension<OutdoorTokens>() is non-null in light, dark, and sun themes', (tester) async {
      final themes = <String, (ThemeData, bool)>{
        'light': (AppTheme.lightTheme, false),
        'dark': (AppTheme.darkTheme, false),
        'sun': (AppTheme.sunTheme, true),
      };

      for (final entry in themes.entries) {
        OutdoorTokens? captured;
        await tester.pumpWidget(
          MaterialApp(
            key: ValueKey(entry.key),
            theme: entry.value.$1,
            home: Builder(
              builder: (context) {
                captured = Theme.of(context).extension<OutdoorTokens>();
                return const SizedBox.shrink();
              },
            ),
          ),
        );

        expect(captured, isNotNull, reason: '${entry.key} theme must expose OutdoorTokens');
        expect(captured!.isSunMode, entry.value.$2, reason: '${entry.key} isSunMode mismatch');
      }
    });

    testWidgets('SettingsAppearanceScreen toggles Sun Mode, persists via SmartOutdoorPrefsStore, and applies OutdoorTokens.sun()', (tester) async {
      final store = _MemoryOutdoorPrefsStore(
        const SmartOutdoorPrefs(
          sunModeEnabled: false,
          voiceMinIntervalSeconds: 35,
          userWeightKg: 82.0,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeModeProvider.overrideWithValue(ThemeMode.light),
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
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
            theme: AppTheme.lightTheme,
            home: const SettingsAppearanceScreen(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Mod Soare (contrast maxim)'), findsOneWidget);
      final switchTileFinder = find.byKey(const ValueKey('sun-mode-toggle'));
      expect(switchTileFinder, findsOneWidget);

      SwitchListTile tile = tester.widget<SwitchListTile>(switchTileFinder);
      expect(tile.value, isFalse);

      final beforeCtx = tester.element(switchTileFinder);
      expect(Theme.of(beforeCtx).extension<OutdoorTokens>()?.isSunMode, isFalse);

      await tester.tap(switchTileFinder);
      await tester.pumpAndSettle();

      tile = tester.widget<SwitchListTile>(switchTileFinder);
      expect(tile.value, isTrue);

      final afterCtx = tester.element(switchTileFinder);
      final tokensAfter = Theme.of(afterCtx).extension<OutdoorTokens>();
      expect(tokensAfter, isNotNull);
      expect(tokensAfter!.isSunMode, isTrue);
      expect(tokensAfter.inkPrimary, const Color(0xFF000000));

      expect(store.saveCount, 1);
      expect(store.current.sunModeEnabled, isTrue);
      expect(store.current.voiceMinIntervalSeconds, 35);
      expect(store.current.userWeightKg, 82.0);
    });

    test('sunModeProvider hydrates and persists atomically via real SmartOutdoorPrefsStore', () async {
      final tempDir = await Directory.systemTemp.createTemp('sun_mode_hydrate_');
      addTearDown(() async {
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      });

      final store = SmartOutdoorPrefsStore(directory: () async => tempDir);
      await store.save(
        const SmartOutdoorPrefs(
          sunModeEnabled: true,
          voiceMinIntervalSeconds: 45,
          packWeightKg: 9.5,
        ),
      );

      final container = ProviderContainer(
        overrides: [smartOutdoorPrefsStoreProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      final values = <bool>[];
      final sub = container.listen<bool>(
        sunModeProvider,
        (_, next) => values.add(next),
        fireImmediately: true,
      );
      addTearDown(sub.close);

      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(sunModeProvider), isTrue);
      expect(values.last, isTrue);

      await container.read(sunModeProvider.notifier).setEnabled(false);
      expect(container.read(sunModeProvider), isFalse);

      final reloaded = await store.load();
      expect(reloaded.sunModeEnabled, isFalse);
      expect(reloaded.voiceMinIntervalSeconds, 45);
      expect(reloaded.packWeightKg, 9.5);
    });

    testWidgets('app-wide root theme wiring overrides dark ThemeMode with sunTheme when sunModeProvider is enabled', (tester) async {
      final store = _MemoryOutdoorPrefsStore(const SmartOutdoorPrefs(sunModeEnabled: false));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            themeModeProvider.overrideWithValue(ThemeMode.dark),
            smartOutdoorPrefsStoreProvider.overrideWithValue(store),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              final configuredThemeMode = ref.watch(themeModeProvider);
              final sunMode = ref.watch(sunModeProvider);
              return MaterialApp(
                theme: AppTheme.createTheme(Brightness.light, sunMode: sunMode),
                darkTheme: sunMode
                    ? AppTheme.sunTheme
                    : AppTheme.createTheme(Brightness.dark),
                themeMode: sunMode ? ThemeMode.light : configuredThemeMode,
                home: Scaffold(
                  body: Builder(
                    builder: (innerCtx) {
                      return TextButton(
                        key: const ValueKey('toggle-root-sun'),
                        onPressed: () => ref.read(sunModeProvider.notifier).toggle(),
                        child: Text(
                          '${Theme.of(innerCtx).brightness.name}:${OutdoorTokens.of(innerCtx).isSunMode}',
                        ),
                      );
                    },
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('dark:false'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('toggle-root-sun')));
      await tester.pumpAndSettle();

      expect(find.text('light:true'), findsOneWidget);
    });
  });
}
