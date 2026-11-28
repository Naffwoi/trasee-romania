import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no direct moveCamera/animateCamera/fitBounds outside safe_camera.dart', () {
    final pattern = RegExp(r'[.?]\s*(moveCamera|animateCamera|fitBounds)\(');
    final offenders = <String>[];
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      if (f.path.endsWith('safe_camera.dart')) continue;
      final lines = f.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//') || line.startsWith('///')) continue;
        if (pattern.hasMatch(lines[i])) offenders.add('${f.path}:${i + 1}');
      }
    }
    expect(offenders, isEmpty);
  });
}
