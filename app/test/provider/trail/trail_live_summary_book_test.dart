import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';

void main() {
  test('summary book evicts least recently used trails beyond capacity', () {
    final book = TrailLiveSummaryBook(capacity: 3);
    final t = DateTime(2026, 11, 19);
    for (final id in ['a', 'b', 'c']) {
      book.recordFetch(id, t);
      book.recordGood(id, const TrailLiveSummary(activeHikers30m: 1));
    }
    // Touch "a" so "b" becomes the oldest.
    book.recordFetch('a', t);
    book.recordGood('a', const TrailLiveSummary(activeHikers30m: 2));
    book.recordFetch('d', t);
    book.recordGood('d', const TrailLiveSummary(activeHikers30m: 3));

    expect(book.fetchedAt.keys, ['c', 'a', 'd']);
    expect(book.lastGood.keys, ['c', 'a', 'd']);
  });

  test('default capacity is 200', () {
    final book = TrailLiveSummaryBook();
    for (var i = 0; i < 500; i++) {
      book.recordFetch('t$i', DateTime(2026));
    }
    expect(book.fetchedAt.length, kTrailLiveSummaryBookCapacity);
    expect(book.fetchedAt.containsKey('t499'), isTrue);
    expect(book.fetchedAt.containsKey('t0'), isFalse);
  });
}
