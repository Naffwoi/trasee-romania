import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/trail/trail_marking.dart';

void main() {
  group('trailMarkingFromTags', () {
    test('matches all 4 shapes x 7 colors in Romanian with diacritics', () {
      const roShapes = <TrailMarkingShape, ({String word, bool feminine})>{
        TrailMarkingShape.band: (word: 'Bandă', feminine: true),
        TrailMarkingShape.cross: (word: 'Cruce', feminine: true),
        TrailMarkingShape.triangle: (word: 'Triunghi', feminine: false),
        TrailMarkingShape.dot: (word: 'Punct', feminine: false),
      };
      const roColors = <TrailMarkingColor, ({String m, String f})>{
        TrailMarkingColor.red: (m: 'Roșu', f: 'Roșie'),
        TrailMarkingColor.yellow: (m: 'Galben', f: 'Galbenă'),
        TrailMarkingColor.blue: (m: 'Albastru', f: 'Albastră'),
        TrailMarkingColor.green: (m: 'Verde', f: 'Verde'),
        TrailMarkingColor.black: (m: 'Negru', f: 'Neagră'),
        TrailMarkingColor.orange: (m: 'Portocaliu', f: 'Portocalie'),
        TrailMarkingColor.white: (m: 'Alb', f: 'Albă'),
      };

      var count = 0;
      for (final s in roShapes.entries) {
        for (final c in roColors.entries) {
          final colorWord = s.value.feminine ? c.value.f : c.value.m;
          final tag = '${s.value.word} $colorWord';
          final parsed = trailMarkingFromTags([tag]);
          expect(
            parsed,
            TrailMarking(shape: s.key, color: c.key),
            reason: 'Failed to parse "$tag"',
          );
          count++;
        }
      }
      expect(count, 28);
    });

    test('matches all 4 shapes x 7 colors in English and ASCII Romanian', () {
      const enShapes = <TrailMarkingShape, List<String>>{
        TrailMarkingShape.band: ['band', 'stripe', 'banda'],
        TrailMarkingShape.cross: ['cross', 'cruce'],
        TrailMarkingShape.triangle: ['triangle', 'triunghi'],
        TrailMarkingShape.dot: ['dot', 'punct'],
      };
      const enColors = <TrailMarkingColor, String>{
        TrailMarkingColor.red: 'red',
        TrailMarkingColor.yellow: 'yellow',
        TrailMarkingColor.blue: 'blue',
        TrailMarkingColor.green: 'green',
        TrailMarkingColor.black: 'black',
        TrailMarkingColor.orange: 'orange',
        TrailMarkingColor.white: 'white',
      };

      for (final s in enShapes.entries) {
        for (final shapeWord in s.value) {
          for (final c in enColors.entries) {
            final tag = '${c.value}_$shapeWord';
            expect(
              trailMarkingFromTags([tag]),
              TrailMarking(shape: s.key, color: c.key),
              reason: 'Failed to parse "$tag"',
            );
          }
        }
      }
    });

    test('handles mixed tags, reversed order, cedilla diacritics, and background white', () {
      expect(
        trailMarkingFromTags(['Bucegi', 'Cabana Omu', 'Bandă Galbenă']),
        const TrailMarking(
          shape: TrailMarkingShape.band,
          color: TrailMarkingColor.yellow,
        ),
      );
      // Cedilla forms (ş/ţ) and Albastră must not collide with alb (white).
      expect(
        trailMarkingFromTags(['Cruce Albastră']),
        const TrailMarking(
          shape: TrailMarkingShape.cross,
          color: TrailMarkingColor.blue,
        ),
      );
      expect(
        trailMarkingFromTags(['Triunghi Roşu']),
        const TrailMarking(
          shape: TrailMarkingShape.triangle,
          color: TrailMarkingColor.red,
        ),
      );
      // Background white ("pe fond alb" / "red:white:red_stripe") prefers foreground color.
      expect(
        trailMarkingFromTags(['Bandă roșie pe fond alb']),
        const TrailMarking(
          shape: TrailMarkingShape.band,
          color: TrailMarkingColor.red,
        ),
      );
      expect(
        trailMarkingFromTags(['red:white:red_stripe']),
        const TrailMarking(
          shape: TrailMarkingShape.band,
          color: TrailMarkingColor.red,
        ),
      );
    });

    test('returns null for empty, unrelated, or partial tags', () {
      expect(trailMarkingFromTags(const []), isNull);
      expect(trailMarkingFromTags(['Bucegi', 'Family friendly']), isNull);
      // Unrelated tags must not combine across separate tags.
      expect(
        trailMarkingFromTags(['Punct de belvedere', 'Piatra Albă']),
        isNull,
      );
      expect(trailMarkingFromTags(['Roșu']), isNull);
      expect(trailMarkingFromTags(['Triunghi']), isNull);
    });

    test('markingLabel and markingFollow localize cleanly in ro and en', () {
      final ro = lookupAppLocalizations(const Locale('ro'));
      final en = lookupAppLocalizations(const Locale('en'));
      const m = TrailMarking(
        shape: TrailMarkingShape.cross,
        color: TrailMarkingColor.blue,
      );
      expect(markingLabel(ro, m), 'Cruce albastră');
      expect(markingLabel(en, m), 'Blue cross');
      expect(markingFollow(ro, m), isNotEmpty);
      expect(markingFollow(en, m), contains('blue cross'));
    });
  });
}
