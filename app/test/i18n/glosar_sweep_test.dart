import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

String _stripComments(String source) {
  final withoutBlock = source.replaceAll(RegExp(r'/\*[\s\S]*?\*/'), '');
  return withoutBlock
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('//'))
      .join('\n');
}

void main() {
  const banned = <String>[
    '0-SALVAMONT',
    'SOS Urgență',
    'Vin în ajutor',
    'Grup live',
    'Planifică Tură',
    'Zero-EXIF',
    'Mod Expediție',
    'Caută în această zonă',
  ];

  test('lib/**/*.dart (excluding lib/i18n/) contains no banned glosar terms', () {
    final libDir = Directory('lib');
    expect(libDir.existsSync(), isTrue);

    final violations = <String>[];
    for (final entity in libDir.listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final normalized = entity.path.replaceAll('\\', '/');
      if (normalized.startsWith('lib/i18n/') ||
          normalized.contains('/lib/i18n/')) {
        continue;
      }
      final codeOnly = _stripComments(entity.readAsStringSync());
      for (final term in banned) {
        if (codeOnly.contains(term)) {
          violations.add('$normalized: "$term"');
        }
      }
    }

    expect(violations, isEmpty, reason: 'Banned glosar strings found: $violations');
  });

  test('app_ro.arb has expected glosar translations', () {
    final arbFile = File('lib/i18n/app_ro.arb');
    expect(arbFile.existsSync(), isTrue);
    final arb = jsonDecode(arbFile.readAsStringSync()) as Map<String, dynamic>;

    expect(arb['time_in_motion'], 'Timp');
    expect(arb['library'], 'Salvate');
    expect(arb['trail_source_planner'], 'Desenează un traseu');
    expect(arb['difficult'], 'Greu');
  });
}
