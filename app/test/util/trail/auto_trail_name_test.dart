import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/trail/auto_trail_name.dart';

void main() {
  final ro = AppLocalizationsRo();
  final en = AppLocalizationsEn();
  final sampleDate = DateTime(2026, 11, 17, 18, 10);

  group('buildAutoTrailName', () {
    test('formats start and summit with arrow', () {
      expect(
        buildAutoTrailName(
          start: 'Bușteni',
          summit: 'Omu',
          end: null,
          date: sampleDate,
          l10n: ro,
        ),
        'Bușteni → Omu',
      );
    });

    test('returns start place alone for a loop without summit', () {
      expect(
        buildAutoTrailName(
          start: 'Bușteni',
          summit: null,
          end: 'Bușteni',
          date: sampleDate,
          l10n: ro,
        ),
        'Bușteni',
      );
    });

    test('formats start and different end when there is no summit', () {
      expect(
        buildAutoTrailName(
          start: 'Bușteni',
          summit: null,
          end: 'Sinaia',
          date: sampleDate,
          l10n: ro,
        ),
        'Bușteni → Sinaia',
      );
    });

    test('falls back to localized date name when no place or summit', () {
      expect(
        buildAutoTrailName(
          start: null,
          summit: null,
          end: null,
          date: sampleDate,
          l10n: ro,
        ),
        'Tura din 17 noiembrie',
      );
      expect(
        buildAutoTrailName(
          start: null,
          summit: null,
          end: null,
          date: sampleDate,
          l10n: en,
        ),
        'Hike on 17 November',
      );
    });
  });

  group('isPlaceholderTrailName', () {
    test('detects generated trail-ISO timestamp placeholders', () {
      expect(
        isPlaceholderTrailName('trail-2026-11-17T18:10:48.312125'),
        isTrue,
      );
      expect(isPlaceholderTrailName('Vf. Omu'), isFalse);
      expect(isPlaceholderTrailName('Bușteni → Omu'), isFalse);
    });
  });

  group('summitNameNear', () {
    // Peak Omu coordinates: 45.4458, 25.4563
    const omuPeak = PeakEntryModel(
      id: 1,
      name: 'Omu',
      lat: 45.4458,
      lon: 25.4563,
      ele: 2505,
      prominenceM: 800,
      kind: 'peak',
    );

    test('returns peak name when highest point is within 250m (~120m)', () async {
      final finder = OfflinePeakFinder.fromPeaks([omuPeak]);
      // ~0.00108 deg lat is ~120m north of Omu
      final track = [
        Wpt(lat: 45.4000, lon: 25.4500, ele: 900),
        Wpt(lat: 45.4458 + 0.00108, lon: 25.4563, ele: 2500),
        Wpt(lat: 45.4100, lon: 25.4500, ele: 1100),
      ];

      expect(await summitNameNear(track, finder), 'Omu');
    });

    test('returns null when highest point is 400m away', () async {
      final finder = OfflinePeakFinder.fromPeaks([omuPeak]);
      // ~0.0036 deg lat is ~400m north of Omu
      final track = [
        Wpt(lat: 45.4000, lon: 25.4500, ele: 900),
        Wpt(lat: 45.4458 + 0.0036, lon: 25.4563, ele: 2450),
        Wpt(lat: 45.4100, lon: 25.4500, ele: 1100),
      ];

      expect(await summitNameNear(track, finder), isNull);
    });
  });
}
