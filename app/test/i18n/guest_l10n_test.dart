import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';

void main() {
  group('guest_upload_body ICU plurals', () {
    test('English renders singular for 1 and plural for 2 and 20', () {
      final en = AppLocalizationsEn();
      expect(
        en.guest_upload_body(1),
        'You recorded 1 hike without an account.',
      );
      expect(
        en.guest_upload_body(2),
        'You recorded 2 hikes without an account.',
      );
      expect(
        en.guest_upload_body(20),
        'You recorded 20 hikes without an account.',
      );
    });

    test('Romanian renders =1, few (2), and other (20)', () {
      final ro = AppLocalizationsRo();
      expect(ro.guest_upload_body(1), 'Ai înregistrat o tură fără cont.');
      expect(ro.guest_upload_body(2), 'Ai înregistrat 2 ture fără cont.');
      expect(ro.guest_upload_body(20), 'Ai înregistrat 20 de ture fără cont.');
    });
  });

  group('guest section title, session expired, and reauth delete strings', () {
    test('guest_trails_section_title uses Ture fără cont / Hikes without an account', () {
      final ro = AppLocalizationsRo();
      final en = AppLocalizationsEn();
      expect(ro.guest_trails_section_title, 'Ture fără cont');
      expect(en.guest_trails_section_title, 'Hikes without an account');
    });

    test('session_expired_message matches spec copy', () {
      final ro = AppLocalizationsRo();
      final en = AppLocalizationsEn();
      expect(
        ro.session_expired_message,
        'Sesiunea a expirat, intră din nou în cont.',
      );
      expect(
        en.session_expired_message,
        'Your session expired, please sign in again.',
      );
    });

    test('delete_account_reauth matches spec copy', () {
      final ro = AppLocalizationsRo();
      final en = AppLocalizationsEn();
      expect(
        ro.delete_account_reauth,
        'Pentru siguranță, intră din nou în cont și apoi șterge contul.',
      );
      expect(
        en.delete_account_reauth,
        'For your safety, sign in again and then delete the account.',
      );
    });
  });

  group('active_hikers_count Romanian plural', () {
    test('uses few and other forms', () {
      final ro = AppLocalizationsRo();
      expect(ro.active_hikers_count(1), '1 drumeț pe traseu acum');
      expect(ro.active_hikers_count(3), '3 drumeți pe traseu acum');
      expect(ro.active_hikers_count(19), '19 drumeți pe traseu acum');
      expect(ro.active_hikers_count(20), '20 de drumeți pe traseu acum');
      expect(ro.active_hikers_count(100), '100 de drumeți pe traseu acum');
    });
  });

  group('unused enter_server_url_hint removed', () {
    test('no file in lib/i18n references enter_server_url_hint', () {
      final i18nDir = Directory('lib/i18n');
      expect(i18nDir.existsSync(), isTrue);
      for (final entity in i18nDir.listSync()) {
        if (entity is! File) continue;
        final content = entity.readAsStringSync();
        expect(
          content.contains('enter_server_url_hint'),
          isFalse,
          reason: '${entity.path} still references enter_server_url_hint',
        );
      }
    });
  });
}
