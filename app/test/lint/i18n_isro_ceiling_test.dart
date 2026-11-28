import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Maximum allowed lines containing `\bisRo\b` across non-generated `lib/**/*.dart`.
///
/// Ratchet ceiling (C5): lower this value as legacy `isRo` usages are migrated to
/// `AppLocalizations`; never raise it.
const int _isRoLineCeiling = 353;

final RegExp _isRoPattern = RegExp(r'\bisRo\b');

Directory _resolveLibDir() {
  final fromApp = Directory('lib');
  if (fromApp.existsSync()) return fromApp;
  final fromRoot = Directory('app/lib');
  if (fromRoot.existsSync()) return fromRoot;
  throw StateError('lib directory not found from ${Directory.current.path}');
}

String _toPosixRelative(String rootPath, String entityPath) {
  final normalizedRoot = rootPath.replaceAll('\\', '/');
  final normalizedPath = entityPath.replaceAll('\\', '/');
  final prefix = normalizedRoot.endsWith('/')
      ? normalizedRoot
      : '$normalizedRoot/';
  return normalizedPath.startsWith(prefix)
      ? normalizedPath.substring(prefix.length)
      : normalizedPath;
}

bool _shouldSkip(String relativePosixPath) {
  if (!relativePosixPath.endsWith('.dart')) return true;
  if (relativePosixPath.endsWith('.g.dart') ||
      relativePosixPath.endsWith('.freezed.dart')) {
    return true;
  }
  final segments = relativePosixPath.split('/');
  if (segments.isNotEmpty && segments.first == 'i18n') return true;
  if (segments.contains('vendor')) return true;
  return false;
}

void main() {
  group('C5: isRo i18n debt ceiling', () {
    test('lib/components/map/map_layers_sheet.dart has zero isRo matches', () {
      final libDir = _resolveLibDir();
      final sheetFile = File(
        '${libDir.path}${Platform.pathSeparator}components'
        '${Platform.pathSeparator}map${Platform.pathSeparator}map_layers_sheet.dart',
      );
      expect(
        sheetFile.existsSync(),
        isTrue,
        reason: 'Missing ${sheetFile.path}',
      );

      final matches = <String>[];
      final lines = sheetFile.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        if (_isRoPattern.hasMatch(lines[i])) {
          matches.add('L${i + 1}: ${lines[i].trim()}');
        }
      }

      expect(
        matches,
        isEmpty,
        reason:
            'map_layers_sheet.dart must use AppLocalizations instead of isRo:\n'
            '${matches.join('\n')}',
      );
    });

    test(
      'non-generated lib/**/*.dart lines matching \\bisRo\\b stay <= $_isRoLineCeiling',
      () {
        final libDir = _resolveLibDir();
        final countsByFile = <String, int>{};
        var totalLines = 0;

        for (final entity in libDir.listSync(recursive: true)) {
          if (entity is! File) continue;
          final relPath = _toPosixRelative(libDir.path, entity.path);
          if (_shouldSkip(relPath)) continue;

          var fileMatches = 0;
          for (final line in entity.readAsLinesSync()) {
            if (_isRoPattern.hasMatch(line)) {
              fileMatches++;
            }
          }
          if (fileMatches > 0) {
            countsByFile['lib/$relPath'] = fileMatches;
            totalLines += fileMatches;
          }
        }

        final sortedSummary = countsByFile.entries.toList()
          ..sort((a, b) => a.key.compareTo(b.key));
        final breakdown = sortedSummary
            .map((e) => '  ${e.value.toString().padLeft(3)}  ${e.key}')
            .join('\n');

        expect(
          totalLines,
          lessThanOrEqualTo(_isRoLineCeiling),
          reason:
              'isRo line count ($totalLines) exceeded ceiling ($_isRoLineCeiling).\n'
              'Use AppLocalizations instead of adding new isRo branches.\n'
              'Current matches:\n$breakdown',
        );
      },
    );
  });
}
