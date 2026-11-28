import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

File _resolveFile(String fromApp, String fromRepoRoot) {
  final appRelative = File(fromApp);
  if (appRelative.existsSync()) return appRelative;
  final rootRelative = File(fromRepoRoot);
  if (rootRelative.existsSync()) return rootRelative;
  return appRelative;
}

void main() {
  test(
    'R10: app/assets/data/salvamont_ro.json is byte-identical to web/src/lib/data/salvamont_ro.json',
    () {
      final appFile = _resolveFile(
        'assets/data/salvamont_ro.json',
        'app/assets/data/salvamont_ro.json',
      );
      final webFile = _resolveFile(
        '../web/src/lib/data/salvamont_ro.json',
        'web/src/lib/data/salvamont_ro.json',
      );

      expect(
        appFile.existsSync(),
        isTrue,
        reason: 'Missing ${appFile.path} (cwd: ${Directory.current.path})',
      );
      expect(
        webFile.existsSync(),
        isTrue,
        reason: 'Missing ${webFile.path} (cwd: ${Directory.current.path})',
      );

      final appBytes = appFile.readAsBytesSync();
      final webBytes = webFile.readAsBytesSync();

      expect(appBytes, isNotEmpty);
      expect(
        listEquals(appBytes, webBytes),
        isTrue,
        reason:
            'salvamont_ro.json drifted between app (${appBytes.length} bytes) '
            'and web (${webBytes.length} bytes). Keep both copies byte-identical.',
      );
    },
  );
}
