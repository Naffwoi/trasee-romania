import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/app_locale.dart';

void main() {
  final en = lookupAppLocalizations(const Locale('en'));
  final ro = lookupAppLocalizations(const Locale('ro'));
  const device = Locale('ro', 'RO');

  group('resolveAppLocale', () {
    test('a chosen supported locale wins over the device', () {
      expect(resolveAppLocale(const Locale('de'), device), const Locale('de'));
    });

    test('a chosen locale is matched by language code', () {
      expect(
        resolveAppLocale(const Locale('ro', 'RO'), const Locale('en')),
        const Locale('ro'),
      );
    });

    test('device Romanian is used when nothing is chosen', () {
      expect(resolveAppLocale(null, device), const Locale('ro'));
    });

    test('device French is used when nothing is chosen', () {
      expect(
        resolveAppLocale(null, const Locale('fr', 'FR')),
        const Locale('fr'),
      );
    });

    test('an unsupported device language falls back to English', () {
      expect(
        resolveAppLocale(null, const Locale('ja', 'JP')),
        const Locale('en'),
      );
    });

    test('an unsupported chosen locale falls back to the device', () {
      expect(resolveAppLocale(const Locale('ja'), device), const Locale('ro'));
    });
  });

  group('isRomanianLocale', () {
    test('only Romanian counts', () {
      expect(isRomanianLocale(const Locale('ro')), isTrue);
      expect(isRomanianLocale(const Locale('RO', 'RO')), isTrue);
      expect(isRomanianLocale(const Locale('de')), isFalse);
      expect(isRomanianLocale(const Locale('en')), isFalse);
    });
  });

  group('SOS texts follow the one rule', () {
    test('chosen German is not Romanian and reads English', () {
      final resolved = resolveAppLocale(const Locale('de'), device);
      expect(isRomanianLocale(resolved), isFalse);
      expect(
        l10nFor(const Locale('de')).group_hiker_default,
        en.group_hiker_default,
      );
    });

    test('chosen Romanian reads Romanian', () {
      final resolved = resolveAppLocale(const Locale('ro'), const Locale('en'));
      expect(isRomanianLocale(resolved), isTrue);
      expect(
        l10nFor(const Locale('ro')).group_hiker_default,
        ro.group_hiker_default,
      );
      expect(ro.group_hiker_default, isNot(en.group_hiker_default));
    });

    test('no choice and a Romanian device reads Romanian', () {
      final resolved = resolveAppLocale(null, const Locale('ro', 'RO'));
      expect(isRomanianLocale(resolved), isTrue);
      expect(l10nFor(resolved).group_hiker_default, ro.group_hiker_default);
    });

    test('no choice and a French device is not Romanian', () {
      final resolved = resolveAppLocale(null, const Locale('fr', 'FR'));
      expect(isRomanianLocale(resolved), isFalse);
      expect(l10nFor(resolved).group_hiker_default, en.group_hiker_default);
    });
  });

  group('off_trail_body_side (English)', () {
    test('left, right and unknown sides', () {
      expect(
        en.off_trail_body_side(40, 'left'),
        'The trail is 40 m to your left',
      );
      expect(
        en.off_trail_body_side(40, 'right'),
        'The trail is 40 m to your right',
      );
      expect(en.off_trail_body_side(40, 'unknown'), 'The trail is 40 m away');
    });
  });
}
