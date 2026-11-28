import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

Directory _resolveLibDir() {
  final fromApp = Directory('lib');
  if (fromApp.existsSync()) return fromApp;
  final fromRoot = Directory('app/lib');
  if (fromRoot.existsSync()) return fromRoot;
  throw StateError('lib directory not found from ${Directory.current.path}');
}

bool _shouldSkip(String relativePosixPath) {
  if (relativePosixPath.startsWith('util/geo/')) {
    return true;
  }
  if (relativePosixPath.endsWith('.g.dart') ||
      relativePosixPath.endsWith('.freezed.dart')) {
    return true;
  }
  final segments = relativePosixPath.split('/');
  if (segments.contains('vendor')) {
    return true;
  }
  final fileName = segments.last;
  if (fileName.startsWith('app_localizations') && fileName.endsWith('.dart')) {
    return true;
  }
  return false;
}

void main() {
  test(
    'no duplicate Earth radius constant (6371) outside lib/util/geo/',
    () {
      final libDir = _resolveLibDir();
      final libRootPath = libDir.uri.toFilePath();

      final files = libDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

      expect(files, isNotEmpty);

      final violations = <String>[];

      for (final file in files) {
        final fullPath = file.uri.toFilePath();
        final relPath = fullPath.startsWith(libRootPath)
            ? fullPath.substring(libRootPath.length)
            : file.path.replaceAll('\\', '/');

        if (_shouldSkip(relPath)) continue;

        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//')) continue;
          if (line.contains('6371')) {
            violations.add('lib/$relPath:${i + 1}: ${line.trim()}');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason:
            'Import kEarthRadiusM / haversineMeters from '
            'package:hiiko/util/geo/geo_math.dart instead of duplicating '
            'Earth radius constants (6371*).\n'
            'Violations:\n${violations.join('\n')}',
      );
    },
  );
}
