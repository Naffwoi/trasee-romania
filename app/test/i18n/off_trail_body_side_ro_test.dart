import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';

void main() {
  test('RO off_trail_body_side keeps "ta" inside each select branch', () {
    final l10n = lookupAppLocalizations(const Locale('ro'));
    expect(
      l10n.off_trail_body_side(42, 'other'),
      'Traseul e la 42 m, în apropierea ta',
    );
    expect(
      l10n.off_trail_body_side(42, 'left'),
      'Traseul e la 42 m, în stânga ta',
    );
    expect(
      l10n.off_trail_body_side(42, 'right'),
      'Traseul e la 42 m, în dreapta ta',
    );
  });
}
