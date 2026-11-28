import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/util/journal/massifs.dart';

void main() {
  group('CORE-08: massif_catalog canonical fallback', () {
    test('kDefaultRomanianMassifs aliases kDefaultRomaniaMassifs with anchors', () {
      expect(
        identical(kDefaultRomanianMassifs, kDefaultRomaniaMassifs),
        isTrue,
      );
      expect(kDefaultRomanianMassifs, hasLength(32));
      for (final massif in kDefaultRomanianMassifs) {
        expect(
          massif.anchors,
          isNotEmpty,
          reason: 'Massif ${massif.id} must carry canonical peak anchors',
        );
      }
    });
  });
}
