import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';

void main() {
  test('RO plurals substitute the number (no literal #)', () {
    final ro = lookupAppLocalizations(const Locale('ro'));
    expect(ro.trail_reviews_count(1), '1 recenzie');
    expect(ro.trail_reviews_count(3), '3 recenzii');
    expect(ro.trail_reviews_count(25), '25 de recenzii');
    expect(ro.ascents_count(3), '3 urcări');
    expect(ro.ascents_count(40), '40 de urcări');
    expect(ro.trail_photos_count(4), '4 poze de la drumeți');
    expect(ro.trail_photos_count(20), '20 de poze de la drumeți');
    expect(ro.reviews_summary('x', 5), 'x · 5 ture făcute');
    expect(ro.reviews_summary('x', 30), 'x · 30 de ture făcute');
    for (final s in [
      ro.trail_reviews_count(7),
      ro.ascents_count(7),
      ro.trail_photos_count(7),
      ro.reviews_summary('x', 7),
    ]) {
      expect(s.contains('#'), isFalse);
    }
  });

  test('EN plurals and duration/waze keys render', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.trail_reviews_count(2), '2 reviews');
    expect(en.duration_hours_minutes(2, 5), '2 h 5 min');
    expect(en.waze_ago_days(3), '3 days ago');
    final ro = lookupAppLocalizations(const Locale('ro'));
    expect(ro.waze_ago_days(25), 'acum 25 de zile');
    expect(ro.sort_by, 'Ordonează');
  });
}
