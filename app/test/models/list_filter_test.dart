import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/models/trail.dart';

ListFilter _baseListFilter({String? author, bool? public, bool? shared}) =>
    ListFilter(
      q: '',
      author: author,
      public: public,
      shared: shared,
      sort: ListFilterSort.created,
      sortOrder: SortOrder.desc,
    );

void main() {
  group('ListFilter.toFilterText', () {
    test('null actorId emits only public = true and never author = null or shares = null', () {
      final filter = _baseListFilter(public: true, shared: true);

      final text = filter.toFilterText(actorId: null);

      expect(text, 'public = true');
      expect(text, isNot(contains('null')));
      expect(text, isNot(contains('shares')));
    });

    test('empty actorId emits only public = true even when public/shared flags are set', () {
      final filter = _baseListFilter(public: false, shared: false);

      final text = filter.toFilterText(actorId: '');

      expect(text, 'public = true');
      expect(text, isNot(contains('shares')));
      expect(text, isNot(contains('author =')));
    });

    test('null/empty actorId preserves explicit author filter alongside public = true', () {
      final filter = _baseListFilter(
        author: 'author-42',
        public: true,
        shared: true,
      );

      expect(
        filter.toFilterText(actorId: null),
        'author = author-42 AND public = true',
      );
      expect(
        filter.toFilterText(actorId: ''),
        'author = author-42 AND public = true',
      );
    });

    test('signed-in actorId emits visibility and shares clauses normally', () {
      final filter = _baseListFilter(public: true, shared: true);

      final text = filter.toFilterText(actorId: 'actor-7');

      expect(text, '((public = true OR author = actor-7) OR shares = actor-7)');
    });

    test('signed-in actorId with different explicit author omits OR author = actorId', () {
      final filter = _baseListFilter(
        author: 'author-42',
        public: true,
        shared: false,
      );

      final text = filter.toFilterText(actorId: 'actor-7');

      expect(
        text,
        'author = author-42 AND ((public = true) AND NOT shares = actor-7)',
      );
    });
  });
}
