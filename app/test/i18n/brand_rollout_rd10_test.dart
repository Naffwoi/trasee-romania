import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:xml/xml.dart';

void main() {
  group('RD10-1: ARB brand sweep and key parity', () {
    const arbPaths = <String>[
      'lib/i18n/app_ro.arb',
      'lib/i18n/app_en.arb',
    ];
    // Explicit legal/attribution allowlist for legacy brand terms (currently empty).
    const allowedLegacyKeys = <String>{};
    final legacyBrandPattern = RegExp(
      r'\b(wanderer|culmi|urmea)\b',
      caseSensitive: false,
    );
    final wrongBrandCasePattern = RegExp(r'\bHiiko\b|\bHIIKO\b');

    test('app_ro.arb and app_en.arb contain zero legacy brand strings', () {
      final violations = <String>[];
      for (final path in arbPaths) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: 'Missing $path');
        final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
        for (final entry in data.entries) {
          if (entry.key.startsWith('@')) continue;
          if (allowedLegacyKeys.contains(entry.key)) continue;
          final value = entry.value;
          if (value is! String) continue;
          if (legacyBrandPattern.hasMatch(value)) {
            violations.add('$path:${entry.key} = "$value"');
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason: 'Legacy brand references found in ARB files:\n${violations.join('\n')}',
      );
    });

    test('app_ro.arb and app_en.arb use lowercase hiiko only', () {
      final violations = <String>[];
      for (final path in arbPaths) {
        final data =
            jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
        for (final entry in data.entries) {
          if (entry.key.startsWith('@')) continue;
          final value = entry.value;
          if (value is! String) continue;
          if (wrongBrandCasePattern.hasMatch(value)) {
            violations.add('$path:${entry.key} = "$value"');
          }
        }
      }
      expect(
        violations,
        isEmpty,
        reason: 'Brand must be lowercase hiiko:\n${violations.join('\n')}',
      );
    });

    test('app_ro.arb and app_en.arb maintain 100% key parity', () {
      final ro = jsonDecode(File('lib/i18n/app_ro.arb').readAsStringSync())
          as Map<String, dynamic>;
      final en = jsonDecode(File('lib/i18n/app_en.arb').readAsStringSync())
          as Map<String, dynamic>;

      final roKeys = ro.keys.where((k) => !k.startsWith('@')).toSet();
      final enKeys = en.keys.where((k) => !k.startsWith('@')).toSet();

      expect(roKeys.length, greaterThanOrEqualTo(1542));
      expect(enKeys.length, roKeys.length);
      expect(roKeys.difference(enKeys), isEmpty);
      expect(enKeys.difference(roKeys), isEmpty);
    });
  });

  group('RD10-1: iOS Info.plist and InfoPlist.strings', () {
    Map<String, XmlElement> parsePlistDict(File plistFile) {
      final doc = XmlDocument.parse(plistFile.readAsStringSync());
      final dict = doc.findAllElements('dict').first;
      final children = dict.childElements.toList();
      final result = <String, XmlElement>{};
      for (var i = 0; i + 1 < children.length; i += 2) {
        if (children[i].name.local == 'key') {
          result[children[i].innerText.trim()] = children[i + 1];
        }
      }
      return result;
    }

    test('Info.plist uses hiiko display name, usage strings, and hiiko scheme', () {
      final plistFile = File('ios/Runner/Info.plist');
      expect(plistFile.existsSync(), isTrue);
      final entries = parsePlistDict(plistFile);

      expect(entries['CFBundleDisplayName']?.innerText.trim(), 'hiiko');

      const usageKeys = <String>[
        'NSBluetoothAlwaysUsageDescription',
        'NSCameraUsageDescription',
        'NSLocationAlwaysAndWhenInUseUsageDescription',
        'NSPhotoLibraryUsageDescription',
      ];
      final wandererPattern = RegExp(r'\bwanderer\b', caseSensitive: false);
      for (final key in usageKeys) {
        final value = entries[key]?.innerText ?? '';
        expect(value, isNotEmpty, reason: 'Missing $key in Info.plist');
        expect(
          wandererPattern.hasMatch(value),
          isFalse,
          reason: '$key in Info.plist still references Wanderer: "$value"',
        );
      }

      expect(
        entries['CFBundleIdentifier']?.innerText.trim(),
        r'$(PRODUCT_BUNDLE_IDENTIFIER)',
      );

      final urlTypes = entries['CFBundleURLTypes'];
      expect(urlTypes, isNotNull);
      final schemes = urlTypes!
          .findAllElements('string')
          .map((e) => e.innerText.trim())
          .toList();
      expect(schemes, contains('hiiko'));
    });

    test('en.lproj and ro.lproj InfoPlist.strings declare hiiko with zero Wanderer', () {
      const files = <String>[
        'ios/Runner/en.lproj/InfoPlist.strings',
        'ios/Runner/ro.lproj/InfoPlist.strings',
      ];
      final wandererPattern = RegExp(r'\bwanderer\b', caseSensitive: false);
      for (final path in files) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: 'Missing $path');
        final content = file.readAsStringSync();
        expect(
          content,
          contains('"CFBundleDisplayName" = "hiiko";'),
          reason: '$path missing CFBundleDisplayName = hiiko',
        );
        expect(
          wandererPattern.hasMatch(content),
          isFalse,
          reason: '$path still contains Wanderer',
        );
      }
    });
  });

  group('RD10-1: Android manifest and launcher background', () {
    test('AndroidManifest.xml sets application label and OAuth scheme to hiiko', () {
      final manifestFile = File('android/app/src/main/AndroidManifest.xml');
      expect(manifestFile.existsSync(), isTrue);
      final doc = XmlDocument.parse(manifestFile.readAsStringSync());

      final appElement = doc.findAllElements('application').single;
      expect(
        appElement.getAttribute('label', namespace: '*'),
        'hiiko',
      );

      final oauthDataElements = doc.findAllElements('data').where(
            (e) => e.getAttribute('scheme', namespace: '*') == 'hiiko',
          );
      expect(
        oauthDataElements,
        isNotEmpty,
        reason: 'OAuth custom scheme android:scheme="hiiko" must be configured',
      );
    });

    test('Android colors.xml uses hiiko forest #1F5A4E instead of #242734', () {
      final colorsFile = File('android/app/src/main/res/values/colors.xml');
      expect(colorsFile.existsSync(), isTrue);
      final content = colorsFile.readAsStringSync();
      expect(content.toUpperCase(), contains('#1F5A4E'));
      expect(content.toUpperCase(), isNot(contains('#242734')));
    });
  });

  group('RD10-2 & RD10-4: Brand asset wiring and IBMPlexSans removal', () {
    test('hiiko_wordmark.svg exists and pubspec.yaml declares assets/brand/', () {
      final wordmark = File('assets/brand/hiiko_wordmark.svg');
      expect(wordmark.existsSync(), isTrue);
      expect(wordmark.lengthSync(), greaterThan(0));

      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(
        RegExp(r'^\s*-\s+assets/brand/\s*$', multiLine: true).hasMatch(pubspec),
        isTrue,
        reason: 'pubspec.yaml must declare - assets/brand/',
      );
    });

    test('pubspec.yaml contains no IBMPlexSans and font directory is deleted', () {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      expect(pubspec, isNot(contains('IBMPlexSans')));

      final legacyFontDir = Directory('assets/fonts/IBMPlexSans');
      expect(
        legacyFontDir.existsSync(),
        isFalse,
        reason: 'assets/fonts/IBMPlexSans directory must be deleted',
      );
    });
  });
}
