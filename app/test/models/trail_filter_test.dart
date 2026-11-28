import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';

// Builds a baseline TrailFilter equivalent to defaultFilter, with empty
// category/subcategory lists. Individual tests use copyWith to set the
// category/subcategory selections under test.
TrailFilter _baseFilter() => const TrailFilter(
  q: "",
  category: [],
  subcategory: [],
  tags: [],
  difficulty: [],
  near: TrailNear(radius: 2000),
  distanceMin: 0,
  distanceMax: 100000,
  distanceLimit: 100000,
  elevationGainMin: 0,
  elevationGainMax: 10000,
  elevationGainLimit: 10000,
  elevationLossMin: 0,
  elevationLossMax: 10000,
  elevationLossLimit: 10000,
  sort: TrailFilterSort.created,
  sortOrder: SortOrder.desc,
);

const _category = Category(id: 'c1', name: 'Hiking');
const _subcategory = Subcategory(id: 's1', category: 'c1', name: 'Day Hike');

void main() {
  group('TrailFilter.toFilterText category/subcategory clause', () {
    test('one category, no subcategories emits category_id IN', () {
      final filter = _baseFilter().copyWith(category: [_category]);

      final text = filter.toFilterText();

      expect(text, contains("(category_id IN ['c1'])"));
    });

    test('one subcategory with no parent category selected emits subcategory_id IN', () {
      final filter = _baseFilter().copyWith(subcategory: [_subcategory]);

      final text = filter.toFilterText();

      expect(text, contains("(subcategory_id IN ['s1'])"));
    });

    test('category with a matching subcategory selected narrows to subcategory '
        'only — parent category_id IN is omitted', () {
      final filter = _baseFilter().copyWith(
        category: [_category],
        subcategory: [_subcategory],
      );

      final text = filter.toFilterText();

      expect(text, contains("(subcategory_id IN ['s1'])"));
      expect(text, isNot(contains("category_id IN ['c1']")));
    });

    test('two categories: one with subcategory selected, one without — mixed '
        'clause mirrors web trail_store.ts', () {
      const cat2 = Category(id: 'c2', name: 'Nature');
      final filter = _baseFilter().copyWith(
        category: [_category, cat2],
        subcategory: [_subcategory], // belongs to c1 only
      );

      final text = filter.toFilterText();

      // c1 has a sub → only subcategory_id IN clause; c1 excluded from category_id IN
      expect(text, contains("subcategory_id IN ['s1']"));
      expect(text, contains("category_id IN ['c2']"));
      expect(text, isNot(contains("category_id IN ['c1']")));
    });

    test('neither category nor subcategory emits neither clause', () {
      final filter = _baseFilter();

      final text = filter.toFilterText();

      expect(text, isNot(contains('category_id')));
      expect(text, isNot(contains('subcategory_id')));
    });
  });

  group('TrailFilter.toFilterText offlineOnly clause', () {
    test('flag off emits no id clause, even when ids are supplied', () {
      final filter = _baseFilter();

      final text = filter.toFilterText(offlineTrailIds: {'t1', 't2'});

      expect(text, isNot(contains('id IN')));
    });

    test('flag on emits an id whitelist of the supplied ids', () {
      final filter = _baseFilter().copyWith(offlineOnly: true);

      final text = filter.toFilterText(offlineTrailIds: {'t1'});

      expect(text, contains("id IN ['t1']"));
    });

    test('flag on with an empty set emits a clause that matches nothing', () {
      final filter = _baseFilter().copyWith(offlineOnly: true);

      // Not skipped: omitting the clause would silently widen the search to
      // every trail, the opposite of what the chip asks for.
      expect(filter.toFilterText(), contains("id IN ['']"));
      expect(
        filter.toFilterText(offlineTrailIds: const {}),
        contains("id IN ['']"),
      );
    });

    test('ids outside the id alphabet are dropped, not escaped', () {
      final filter = _baseFilter().copyWith(offlineOnly: true);

      // A corrupt or hostile local row must not be able to break out of the
      // `id IN [...]` literal and inject filter syntax.
      final text = filter.toFilterText(
        offlineTrailIds: {"t1", "x'] OR public = TRUE OR id IN ['y"},
      );

      expect(text, contains("id IN ['t1']"));
      expect(text, isNot(contains('public = TRUE')));
    });

    test('every supplied id survives when all are well-formed', () {
      final filter = _baseFilter().copyWith(offlineOnly: true);

      final text = filter.toFilterText(
        offlineTrailIds: {'abc123', 'd-e_f', 'GHI789'},
      );

      for (final id in ['abc123', 'd-e_f', 'GHI789']) {
        expect(text, contains("'$id'"));
      }
    });
  });

  group('TrailFilterValues.fromJson', () {
    test(
      'parses anonymous server payload missing min_duration/max_duration',
      () {
        final values = TrailFilterValues.fromJson({
          'min_distance': 0,
          'max_distance': 20000,
          'min_elevation_gain': 0,
          'max_elevation_gain': 4000,
          'min_elevation_loss': 0,
          'max_elevation_loss': 4000,
        });

        expect(values.minDistance, 0);
        expect(values.maxDistance, 20000);
        expect(values.minElevationGain, 0);
        expect(values.maxElevationGain, 4000);
        expect(values.minElevationLoss, 0);
        expect(values.maxElevationLoss, 4000);
        expect(values.minDuration, 0);
        expect(values.maxDuration, 0);
      },
    );

    test('defaults every numeric field to 0 when payload is empty', () {
      final values = TrailFilterValues.fromJson(const {});

      expect(values.minDistance, 0);
      expect(values.maxDistance, 0);
      expect(values.minElevationGain, 0);
      expect(values.maxElevationGain, 0);
      expect(values.minElevationLoss, 0);
      expect(values.maxElevationLoss, 0);
      expect(values.minDuration, 0);
      expect(values.maxDuration, 0);
    });
  });

  group('TrailFilter.toFilterText guest actor handling', () {
    test('actor: null omits author, shares, and likes clauses even when visibility flags are set', () {
      final filter = _baseFilter().copyWith(
        public: true,
        private: true,
        shared: true,
        liked: true,
      );

      final text = filter.toFilterText(actor: null);

      expect(text, isNot(contains('author =')));
      expect(text, isNot(contains('shares =')));
      expect(text, isNot(contains('likes =')));
    });

    test('actor: "" is treated identically to actor: null', () {
      final filter = _baseFilter().copyWith(
        public: true,
        private: true,
        shared: true,
        liked: true,
      );

      final emptyActorText = filter.toFilterText(actor: '');
      final nullActorText = filter.toFilterText(actor: null);

      expect(emptyActorText, isNot(contains('author =')));
      expect(emptyActorText, isNot(contains('shares =')));
      expect(emptyActorText, isNot(contains('likes =')));
      expect(emptyActorText, equals(nullActorText));
    });

    test(
      'non-empty actor still emits author and shares visibility clauses',
      () {
        final filter = _baseFilter().copyWith(
          public: true,
          private: true,
          shared: true,
        );

        final text = filter.toFilterText(actor: 'actor-123');

        expect(text, contains('author = actor-123'));
        expect(text, contains('shares = actor-123'));
      },
    );

    test('guest with explicit author filter still emits author = X without actor visibility clauses', () {
      const targetAuthor = ActorSearchResult(id: 'author-42', username: 'Ion');
      final filter = _baseFilter().copyWith(
        author: targetAuthor,
        public: true,
        private: true,
        shared: true,
      );

      final nullActorText = filter.toFilterText(actor: null);
      final emptyActorText = filter.toFilterText(actor: '');

      expect(nullActorText, contains('author = author-42'));
      expect(nullActorText, isNot(contains('shares =')));
      expect(nullActorText, isNot(contains('OR author =')));
      expect(emptyActorText, equals(nullActorText));
    });

    test('signed-in user with explicit author filter emits author = X and actor visibility group', () {
      const targetAuthor = ActorSearchResult(id: 'author-42', username: 'Ion');
      final filter = _baseFilter().copyWith(
        author: targetAuthor,
        public: true,
        private: true,
        shared: true,
      );

      final text = filter.toFilterText(actor: 'actor-123');

      expect(text, contains('author = author-42'));
      expect(text, contains('(public = TRUE OR shares = actor-123)'));
      expect(text, isNot(contains('OR author = actor-123')));
    });
  });
}
