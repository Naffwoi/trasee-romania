import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/util/format.dart';

// ---------------------------------------------------------------------------
// Tests for formatElapsed (stats formatters).
//
// Mirrors the import/group/test structure of
// test/provider/navigation_provider_test.dart.
// ---------------------------------------------------------------------------

void main() {
  group('formatDistance', () {
    test('metric (default) formats meters < 1000 and km with Romanian comma', () {
      expect(formatDistance(640.4), '640 m');
      expect(formatDistance(999), '999 m');
      expect(formatDistance(1000), '1 km');
      expect(formatDistance(9450), '9,5 km');
      expect(formatDistance(12400), '12,4 km');
      expect(formatDistance(100400), '100 km');
      expect(formatDistance(1200400), '1 200 km');
    });

    test('imperial converts meters to miles (×0.000621371)', () {
      expect(formatDistance(1000, unit: 'imperial', fractionDigits: 2), '0.62 mi');
      expect(formatDistance(9500, unit: 'imperial'), '5.9 mi');
    });

    group('formatCoordinates', () {
      test('always uses dot decimal separator and 5 decimals', () {
        expect(formatCoordinates(45.418, 25.531), '45.41800, 25.53100');
        expect(formatCoordinates(45.48395, 25.59129), '45.48395, 25.59129');
        expect(
          formatCoordinates(45.4457, 25.4563, separator: ' · '),
          '45.44570 · 25.45630',
        );
        expect(formatCoordinates(double.nan, 25.5), '-');
      });
    });

    test('SAFE-07: locale-aware metric formatting defaults to RO comma', () {
      expect(formatDistance(640.4, fractionDigits: 1, locale: 'ro'), '640 m');
      expect(formatDistance(1250, fractionDigits: 1, locale: 'ro'), '1,3 km');
      expect(formatDistance(1250, fractionDigits: 1, locale: 'en'), '1.3 km');
      expect(formatDistance(1250, fractionDigits: 1), '1,3 km');
      expect(formatDistance(1250, fractionDigits: 2), '1,25 km');
      expect(
        formatDistance(1250, fractionDigits: 1, asciiDot: true),
        '1.3 km',
      );
      expect(
        formatDistance(1250, fractionDigits: 2, asciiDot: true),
        '1.25 km',
      );
    });
  });

  group('formatElevation', () {
    test('metric (default) formats meters with space grouping', () {
      expect(formatElevation(100), '100 m');
      expect(formatElevation(880), '880 m');
      expect(formatElevation(1420), '1 420 m');
      expect(formatElevation(2505), '2 505 m');
    });

    test('imperial converts meters to feet (×3.28084)', () {
      // 100 * 3.28084 = 328.084 → "328 ft"
      expect(formatElevation(100, unit: 'imperial'), '328 ft');
    });
  });

  group('formatDuration / formatDurationSeconds', () {
    test('formats Romanian H h MM, H h, and M min', () {
      expect(formatDurationSeconds(null), '-');
      expect(formatDurationSeconds(0), '0 min');
      expect(formatDurationSeconds(30), '1 min');
      expect(formatDurationSeconds(45 * 60), '45 min');
      expect(formatDurationSeconds(2 * 3600 + 38 * 60), '2 h 38');
      expect(formatDurationSeconds(7 * 3600 + 2 * 60), '7 h 02');
      expect(formatDuration(const Duration(hours: 4)), '4 h');
    });
  });

  group('formatElapsed', () {
    test('seconds only → MM:SS with zero padding', () {
      expect(formatElapsed(const Duration(seconds: 5)), '00:05');
    });

    test('minutes and seconds → MM:SS zero padded', () {
      expect(
        formatElapsed(const Duration(minutes: 3, seconds: 7)),
        '03:07',
      );
    });

    test('hours present → H:MM:SS with minutes/seconds zero padded', () {
      expect(
        formatElapsed(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });

    test('zero duration → 00:00', () {
      expect(formatElapsed(Duration.zero), '00:00');
    });
  });

  group('formatNavElapsed', () {
    test('uses M:SS under 1 hour, H:MM:SS at >= 1 hour, and clamps negative to 0:00', () {
      expect(formatNavElapsed(const Duration(seconds: -4)), '0:00');
      expect(formatNavElapsed(Duration.zero), '0:00');
      expect(formatNavElapsed(const Duration(seconds: 5)), '0:05');
      expect(
        formatNavElapsed(const Duration(minutes: 3, seconds: 7)),
        '3:07',
      );
      expect(
        formatNavElapsed(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('formatClock', () {
    test('zero-pads single-digit hours and minutes', () {
      expect(formatClock(DateTime(2026, 1, 1, 0, 0)), '00:00');
      expect(formatClock(DateTime(2026, 5, 10, 7, 5)), '07:05');
      expect(formatClock(DateTime(2026, 5, 10, 9, 45)), '09:45');
      expect(formatClock(DateTime(2026, 5, 10, 14, 3)), '14:03');
    });

    test('formats 24-hour afternoon/evening and UTC timestamps', () {
      expect(formatClock(DateTime(2026, 12, 31, 23, 59)), '23:59');
      expect(formatClock(DateTime.utc(2026, 6, 15, 6, 8)), '06:08');
    });
  });

  group('trailDisplayDuration', () {
    Trail buildTrail({double duration = 0, double? movingDuration}) {
      return Trail(
        id: 'trail-1',
        name: 'Sample Trail',
        duration: duration,
        movingDuration: movingDuration,
        created: DateTime(2026),
        updated: DateTime(2026),
      );
    }

    test('movingDuration null returns duration', () {
      final trail = buildTrail(duration: 3600, movingDuration: null);
      expect(trailDisplayDuration(trail), 3600);
    });

    test('movingDuration 0 returns duration (a zero moving time is not a value)', () {
      final trail = buildTrail(duration: 3600, movingDuration: 0);
      expect(trailDisplayDuration(trail), 3600);
    });

    test('movingDuration 1800 and duration 3600 returns 1800', () {
      final trail = buildTrail(duration: 3600, movingDuration: 1800);
      expect(trailDisplayDuration(trail), 1800);
    });

    test('movingDuration 1800 and duration 0 returns 1800', () {
      final trail = buildTrail(duration: 0, movingDuration: 1800);
      expect(trailDisplayDuration(trail), 1800);
    });
  });

  // Convention per 24-UI-SPEC.md: one decimal place, unit steps at KB/MB/GB
  // (e.g. "45 MB", "2.4 GB"); bare "N B" below 1 KB.
  group('formatBytes', () {
    test('0 bytes formats as "0 B"', () {
      expect(formatBytes(0), '0 B');
    });

    test('512 bytes formats as "512 B"', () {
      expect(formatBytes(512), '512 B');
    });

    test('1024 bytes formats as "1.0 KB"', () {
      expect(formatBytes(1024), '1.0 KB');
    });

    test('1536 bytes formats as "1.5 KB"', () {
      expect(formatBytes(1536), '1.5 KB');
    });

    test('1 MB formats as "1.0 MB"', () {
      expect(formatBytes(1024 * 1024), '1.0 MB');
    });

    test('2.4 GB formats as "2.4 GB"', () {
      expect(formatBytes((2.4 * 1024 * 1024 * 1024).round()), '2.4 GB');
    });
  });

  // -------------------------------------------------------------------------
  // Mirrors web/src/lib/util/format_util.test.ts case for case. When one side
  // gains a case, the other should gain it too — the two implementations only
  // stay interchangeable as long as both suites agree.
  // -------------------------------------------------------------------------

  group('formatHtmlAsText', () {
    test('returns an empty string for missing input', () {
      expect(formatHtmlAsText(null), '');
      expect(formatHtmlAsText(''), '');
    });

    test('strips inline markup but keeps the text', () {
      expect(formatHtmlAsText('<p>a <strong>bold</strong> word</p>'),
          'a bold word');
    });

    test('separates block elements by a blank line', () {
      expect(formatHtmlAsText('<p>one</p><p>two</p>'), 'one\n\ntwo');
      expect(formatHtmlAsText('<ul><li>one</li><li>two</li></ul>'), 'one\n\ntwo');
    });

    test('turns line breaks into single newlines', () {
      expect(formatHtmlAsText('one<br>two<br />three'), 'one\ntwo\nthree');
    });

    test('keeps torn markup out of the output', () {
      // What `summary.substring(0, bioMaxLength)` used to produce (web #1128)
      expect(formatHtmlAsText('<p>text <strong>bold and it'),
          'text bold and it');
    });

    test('survives attribute values containing angle brackets', () {
      expect(
        formatHtmlAsText('<a href="/x?a=1&b=2" title="a > b">link</a>'),
        'link',
      );
    });

    test('drops script and style content', () {
      expect(
        formatHtmlAsText("<p>keep</p><script>alert('x')</script>"),
        'keep',
      );
      expect(formatHtmlAsText('<style>p { color: red; }</style>keep'), 'keep');
    });

    test('decodes named and numeric entities', () {
      expect(formatHtmlAsText('a &amp; b'), 'a & b');
      expect(formatHtmlAsText('&lt;p&gt;'), '<p>');
      expect(
        formatHtmlAsText('&quot;q&quot; &#39;a&#39; &#x27;b&#x27;'),
        '"q" \'a\' \'b\'',
      );
      expect(formatHtmlAsText('caf&#233; &#x2014; open'), 'café — open');
    });

    test('decodes entities exactly once', () {
      // The author wrote "&lt;p&gt;", which the editor stored as
      // "&amp;lt;p&amp;gt;". Decoding twice would turn that back into a tag
      // and lose it.
      expect(formatHtmlAsText('<p>&amp;lt;p&amp;gt; stays</p>'),
          '&lt;p&gt; stays');
    });

    test('leaves unknown entities alone', () {
      expect(
        formatHtmlAsText('&unknownentity; &#xZZ;'),
        '&unknownentity; &#xZZ;',
      );
    });

    test('collapses redundant whitespace', () {
      expect(formatHtmlAsText('<p>a</p><p></p><p></p><p>b</p>'), 'a\n\nb');
      expect(formatHtmlAsText('<p>  padded  </p>'), 'padded');
      expect(formatHtmlAsText('a    b'), 'a  b');
    });
  });

  group('formatHtmlAsTextPreview', () {
    test('reports untruncated text unchanged', () {
      final result = formatHtmlAsTextPreview('<p>short</p>', 100);

      expect(result.text, 'short');
      expect(result.truncated, isFalse);
    });

    test('truncates to the visible character count, not the HTML length', () {
      // 30 characters of text behind far more than 30 characters of markup
      final html = '<p><strong><em>${'a' * 30}</em></strong></p>';
      final result = formatHtmlAsTextPreview(html, 10);

      expect(result.text, 'a' * 10);
      expect(result.truncated, isTrue);
    });

    test('counts code points so the cutoff never splits an astral character',
        () {
      final result = formatHtmlAsTextPreview('<p>🏔️🏔️🏔️</p>', 2);

      expect(result.truncated, isTrue);
      expect(result.text.runes.length, 2);
      expect(result.text, '🏔️');
    });

    test('treats a boundary-length description as untruncated', () {
      final result = formatHtmlAsTextPreview('<p>${'a' * 100}</p>', 100);

      expect(result.truncated, isFalse);
    });

    test('handles missing descriptions', () {
      final result = formatHtmlAsTextPreview(null, 100);

      expect(result.text, '');
      expect(result.truncated, isFalse);
    });
  });
}
