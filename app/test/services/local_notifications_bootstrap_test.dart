import 'dart:ui' show Locale;

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_de.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_fr.dart';
import 'package:hiiko/services/local_notifications_bootstrap.dart';

void main() {
  setUp(resetLocalNotificationsInitForTest);
  tearDown(resetLocalNotificationsInitForTest);

  group('ensureLocalNotificationsInitialized', () {
    test('returns false without throwing on unsupported platforms', () async {
      final plugin = FlutterLocalNotificationsPlugin();
      final result = await ensureLocalNotificationsInitialized(
        plugin,
        isSupportedPlatformOverride: false,
      );
      expect(result, isFalse);
      expect(localNotificationsInitCount, 0);
    });

    test(
      'initializes once even for concurrent callers with different flags',
      () async {
        final plugin = FlutterLocalNotificationsPlugin();
        final results = await Future.wait([
          ensureLocalNotificationsInitialized(
            plugin,
            requestSoundPermission: false,
            isSupportedPlatformOverride: true,
            isAndroidOverride: false,
            initializeOverride: (_) async => true,
          ),
          ensureLocalNotificationsInitialized(
            plugin,
            requestSoundPermission: true,
            isSupportedPlatformOverride: true,
            isAndroidOverride: false,
            initializeOverride: (_) async => true,
          ),
          ensureLocalNotificationsInitialized(
            plugin,
            isSupportedPlatformOverride: true,
            isAndroidOverride: false,
            initializeOverride: (_) async => true,
          ),
        ]);
        expect(results, [true, true, true]);
        expect(localNotificationsInitCount, 1);
        // Later callers reuse the same result.
        expect(
          await ensureLocalNotificationsInitialized(
            plugin,
            isSupportedPlatformOverride: true,
            isAndroidOverride: false,
            initializeOverride: (_) async => true,
          ),
          isTrue,
        );
        expect(localNotificationsInitCount, 1);
      },
    );

    test('every caller gets the same permission flags (sound requested)', () {
      expect(localNotificationsRequestsSoundPermission, isTrue);
    });

    Future<List<String>> captureCategoryActionTitles({
      Locale? chosenLocale,
      required Locale deviceLocale,
    }) async {
      InitializationSettings? captured;
      await ensureLocalNotificationsInitialized(
        FlutterLocalNotificationsPlugin(),
        chosenLocale: chosenLocale,
        deviceLocaleOverride: deviceLocale,
        isSupportedPlatformOverride: true,
        isAndroidOverride: false,
        initializeOverride: (s) async {
          captured = s;
          return true;
        },
      );
      return captured!.iOS!.notificationCategories.single.actions
          .map((a) => a.title)
          .toList();
    }

    test('de device without RO override yields English iOS SOS actions', () async {
      expect(
        await captureCategoryActionTitles(deviceLocale: const Locale('de', 'DE')),
        ['Go to them', 'Seen'],
      );
    });

    test('chosenLocale ro on de device yields Romanian iOS SOS actions', () async {
      expect(
        await captureCategoryActionTitles(
          chosenLocale: const Locale('ro'),
          deviceLocale: const Locale('de', 'DE'),
        ),
        ['Du-mă la el', 'Am văzut'],
      );
    });

    test('setLocalNotificationsAppLocale ro on de device yields Romanian', () async {
      setLocalNotificationsAppLocale(const Locale('ro'));
      expect(
        await captureCategoryActionTitles(deviceLocale: const Locale('de', 'DE')),
        ['Du-mă la el', 'Am văzut'],
      );
    });

    test('chosenLocale en on ro device yields English iOS SOS actions', () async {
      expect(
        await captureCategoryActionTitles(
          chosenLocale: const Locale('en'),
          deviceLocale: const Locale('ro', 'RO'),
        ),
        ['Go to them', 'Seen'],
      );
    });

    test('setLocalNotificationsAppLocale en on ro device yields English', () async {
      setLocalNotificationsAppLocale(const Locale('en'));
      expect(
        await captureCategoryActionTitles(deviceLocale: const Locale('ro', 'RO')),
        ['Go to them', 'Seen'],
      );
    });

    test('ro device without override yields Romanian, and reset clears app locale', () async {
      setLocalNotificationsAppLocale(const Locale('en'));
      resetLocalNotificationsInitForTest();
      expect(
        await captureCategoryActionTitles(deviceLocale: const Locale('ro', 'RO')),
        ['Du-mă la el', 'Am văzut'],
      );
    });

    test('de and fr devices resolve to AppLocalizationsDe/Fr and unsupported ja falls back to en (never ro)', () async {
      final deL10n = resolveLocalNotificationsL10nForTest(
        deviceLocaleOverride: const Locale('de', 'DE'),
      );
      expect(deL10n, isA<AppLocalizationsDe>());
      expect(deL10n.localeName, 'de');

      final frL10n = resolveLocalNotificationsL10nForTest(
        deviceLocaleOverride: const Locale('fr', 'FR'),
      );
      expect(frL10n, isA<AppLocalizationsFr>());
      expect(frL10n.localeName, 'fr');

      final chosenFrL10n = resolveLocalNotificationsL10nForTest(
        chosenLocale: const Locale('fr'),
        deviceLocaleOverride: const Locale('ro', 'RO'),
      );
      expect(chosenFrL10n, isA<AppLocalizationsFr>());
      expect(chosenFrL10n.localeName, 'fr');

      final jaL10n = resolveLocalNotificationsL10nForTest(
        deviceLocaleOverride: const Locale('ja', 'JP'),
      );
      expect(jaL10n, isA<AppLocalizationsEn>());
      expect(jaL10n.localeName, 'en');
      expect(
        await captureCategoryActionTitles(deviceLocale: const Locale('ja', 'JP')),
        ['Go to them', 'Seen'],
      );
    });

    test('all 16 AppLocalizations.supportedLocales initialize and localize iOS SOS category directly', () async {
      expect(AppLocalizations.supportedLocales, hasLength(16));
      for (final locale in AppLocalizations.supportedLocales) {
        resetLocalNotificationsInitForTest();
        final resolved = resolveLocalNotificationsL10nForTest(
          chosenLocale: locale,
          deviceLocaleOverride: const Locale('en'),
        );
        expect(resolved.localeName, locale.languageCode);

        final expected = lookupAppLocalizations(locale);
        final titles = await captureCategoryActionTitles(
          chosenLocale: locale,
          deviceLocale: const Locale('en'),
        );
        expect(
          titles,
          [expected.incoming_sos_navigate, expected.incoming_sos_seen],
          reason: 'locale=${locale.languageCode}',
        );
      }
    });
  });
}
