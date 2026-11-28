import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/util/packing/packing_list.dart';

void main() {
  group('packingList', () {
    test('always includes core safety and essentials', () {
      for (final season in PackSeason.values) {
        for (final duration in PackDuration.values) {
          for (final altitude in PackAltitude.values) {
            final keys = packingList(season, duration, altitude)
                .map((item) => item.key)
                .toSet();
            expect(
              keys,
              containsAll(<String>[
                'pack_water',
                'pack_food',
                'pack_phone',
                'pack_map',
                'pack_firstaid',
                'pack_whistle',
                'pack_rain',
                'pack_boots',
                'pack_id_cash',
                'pack_trash',
              ]),
            );
          }
        }
      }
    });

    test('summer short low hike excludes winter and multi-day gear', () {
      final keys = packingList(
        PackSeason.summer,
        PackDuration.hours,
        PackAltitude.low,
      ).map((e) => e.key).toSet();

      expect(keys, contains('pack_sun'));
      expect(keys, isNot(contains('pack_crampons')));
      expect(keys, isNot(contains('pack_gaiters')));
      expect(keys, isNot(contains('pack_sleeping')));
      expect(keys, isNot(contains('pack_shelter')));
      expect(keys, isNot(contains('pack_purify')));
      expect(keys, isNot(contains('pack_hat_gloves')));
    });

    test('winter high day hike includes crampons, gaiters, warm layers, headlamp', () {
      final keys = packingList(
        PackSeason.winter,
        PackDuration.day,
        PackAltitude.high,
      ).map((e) => e.key).toSet();

      expect(
        keys,
        containsAll(<String>[
          'pack_crampons',
          'pack_gaiters',
          'pack_hat_gloves',
          'pack_warm',
          'pack_headlamp',
          'pack_poles',
          'pack_sun',
        ]),
      );
      expect(keys, isNot(contains('pack_sleeping')));
      expect(keys, isNot(contains('pack_shelter')));
    });

    test('multi-day hike adds sleeping bag, shelter, and water purification', () {
      final keys = packingList(
        PackSeason.summer,
        PackDuration.days,
        PackAltitude.mid,
      ).map((e) => e.key).toSet();

      expect(
        keys,
        containsAll(<String>[
          'pack_sleeping',
          'pack_shelter',
          'pack_purify',
          'pack_headlamp',
        ]),
      );
      expect(keys, isNot(contains('pack_crampons')));
    });

    test('returns unique keys in stable order', () {
      final items = packingList(
        PackSeason.winter,
        PackDuration.days,
        PackAltitude.high,
      );
      final keys = items.map((e) => e.key).toList();
      expect(keys.toSet().length, keys.length);
    });

    test('defaultPackSeason maps months correctly', () {
      expect(defaultPackSeason(DateTime(2026, 7, 15)), PackSeason.summer);
      expect(defaultPackSeason(DateTime(2026, 1, 15)), PackSeason.winter);
      expect(defaultPackSeason(DateTime(2026, 12, 5)), PackSeason.winter);
      expect(defaultPackSeason(DateTime(2026, 10, 10)), PackSeason.shoulder);
      expect(defaultPackSeason(DateTime(2026, 4, 20)), PackSeason.shoulder);
    });

    test('query parameter parsers handle valid and invalid values', () {
      expect(parsePackSeason('winter'), PackSeason.winter);
      expect(parsePackSeason('summer'), PackSeason.summer);
      expect(parsePackSeason('shoulder'), PackSeason.shoulder);
      expect(parsePackSeason('unknown'), isNull);

      expect(parsePackDuration('hours'), PackDuration.hours);
      expect(parsePackDuration('day'), PackDuration.day);
      expect(parsePackDuration('days'), PackDuration.days);
      expect(parsePackDuration(null), isNull);

      expect(parsePackAltitude('low'), PackAltitude.low);
      expect(parsePackAltitude('mid'), PackAltitude.mid);
      expect(parsePackAltitude('high'), PackAltitude.high);
      expect(parsePackAltitude('extreme'), isNull);
    });

    test('rules match the plan for shoulder/high, poles and headlamp', () {
      Set<String> k(PackSeason s, PackDuration d, PackAltitude a) =>
          packingList(s, d, a).map((e) => e.key).toSet();
      final sh = k(PackSeason.shoulder, PackDuration.day, PackAltitude.high);
      expect(sh, contains('pack_crampons'));
      expect(sh, isNot(contains('pack_gaiters')));
      final shMid = k(PackSeason.shoulder, PackDuration.day, PackAltitude.mid);
      expect(shMid, isNot(contains('pack_hat_gloves')));
      expect(shMid, isNot(contains('pack_crampons')));
      expect(
        k(PackSeason.summer, PackDuration.hours, PackAltitude.mid),
        isNot(contains('pack_poles')),
      );
      expect(
        k(PackSeason.summer, PackDuration.hours, PackAltitude.high),
        containsAll(<String>['pack_poles', 'pack_hat_gloves']),
      );
      expect(
        k(PackSeason.summer, PackDuration.hours, PackAltitude.low),
        isNot(contains('pack_headlamp')),
      );
      expect(
        k(PackSeason.summer, PackDuration.day, PackAltitude.low),
        contains('pack_headlamp'),
      );
    });
  });
}
