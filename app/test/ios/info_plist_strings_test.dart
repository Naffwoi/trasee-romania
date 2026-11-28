import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  for (final lang in ['en', 'ro']) {
    test('$lang.lproj/InfoPlist.strings localizes NavigationPreciseLocation', () {
      final s = File('ios/Runner/$lang.lproj/InfoPlist.strings')
          .readAsStringSync();
      expect(
        RegExp(r'"NavigationPreciseLocation"\s*=\s*"[^"]+";').hasMatch(s),
        isTrue,
      );
    });
  }
}
