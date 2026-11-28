import 'dart:ui' show Locale;
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_condition.dart';

void main() {
  group('TrailCondition', () {
    test('fromWire round-trips all 9 condition wire values and rejects unknown', () {
      const expected = {
        'marcaj_bun': TrailCondition.markingGood,
        'marcaj_sters': TrailCondition.markingFaded,
        'noroi': TrailCondition.mud,
        'gheata': TrailCondition.ice,
        'zapada': TrailCondition.snow,
        'copac_cazut': TrailCondition.fallenTree,
        'izvorul_curge': TrailCondition.springFlows,
        'aglomerat': TrailCondition.crowded,
        'liniste': TrailCondition.quiet,
      };
      expect(TrailCondition.values.length, expected.length);
      for (final entry in expected.entries) {
        final decoded = TrailCondition.fromWire(entry.key);
        expect(decoded, entry.value);
        expect(decoded!.wire, entry.key);
      }
      expect(TrailCondition.fromWire('unknown_value'), isNull);
    });

    test('trailConditionLabel localizes all 9 conditions in ro and en', () {
      final ro = lookupAppLocalizations(const Locale('ro'));
      final en = lookupAppLocalizations(const Locale('en'));
      expect(trailConditionLabel(ro, TrailCondition.markingGood), 'Marcaj bun');
      expect(trailConditionLabel(en, TrailCondition.markingGood), 'Good markings');
      expect(trailConditionLabel(ro, TrailCondition.fallenTree), 'Copac căzut');
      expect(trailConditionLabel(en, TrailCondition.fallenTree), 'Fallen tree');
      for (final c in TrailCondition.values) {
        expect(trailConditionLabel(ro, c), isNotEmpty);
        expect(trailConditionLabel(en, c), isNotEmpty);
      }
    });
  });
}
