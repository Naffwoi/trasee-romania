import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/map_filters_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/theme/theme.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

class _StubTrailFilter extends TrailFilterNotifier {
  @override
  Future<TrailFilter> build(String filterId) async {
    defaultFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
    return defaultFilter;
  }
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubMapTrailSearch extends MapTrailSearch {
  _StubMapTrailSearch(this._trails);
  final List<TrailSearchResult> _trails;

  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => _trails;

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {}
}

TrailSearchResult _trail({
  required String id,
  required int difficulty,
  bool isLoop = false,
  bool trainAccessible = false,
}) => TrailSearchResult(
  id: id,
  author: 'a1',
  authorName: 'Ana',
  authorAvatar: '',
  name: 'Traseu $id',
  description: '',
  location: 'Bucegi',
  distance: 9000,
  elevationGain: 500,
  elevationLoss: 500,
  duration: 10800,
  difficulty: difficulty,
  completed: false,
  date: 1700000000,
  created: 1700000000,
  public: true,
  thumbnail: '',
  likeCount: 0,
  gpx: '',
  geo: const GeoLocation(lat: 45.4, lng: 25.5),
  isLoop: isLoop,
  trainAccessible: trainAccessible,
);

void main() {
  testWidgets(
    'MapFiltersSheet updates difficulty, Tip, switches, live result count, and Resetează',
    (tester) async {
      final trails = [
        _trail(id: 't1', difficulty: 0, trainAccessible: true),
        _trail(id: 't2', difficulty: 1, isLoop: true),
        _trail(id: 't3', difficulty: 2),
      ];

      final container = ProviderContainer(
        overrides: [
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          unitProvider.overrideWithValue('metric'),
          mapTrailSearchProvider(
            authorId: null,
            filterId: 'map',
          ).overrideWith(() => _StubMapTrailSearch(trails)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: const Scaffold(body: MapFiltersSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Filtre'), findsOneWidget);
      expect(find.text('Arată 3 trasee'), findsOneWidget);

      // Select Mediu -> only t2 matches.
      await tester.tap(find.byKey(const ValueKey('filters-difficulty-1')));
      await tester.pumpAndSettle();
      expect(container.read(trailFilterProvider('map')).value!.difficulty, [1]);
      expect(find.text('Arată 1 traseu'), findsOneWidget);

      // Reset -> back to 3 trails.
      await tester.tap(find.byKey(const ValueKey('map-filters-reset-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Arată 3 trasee'), findsOneWidget);

      // Enable train toggle -> only t1 matches.
      await tester.ensureVisible(
        find.byKey(const ValueKey('filters-toggle-train')),
      );
      await tester.tap(find.byKey(const ValueKey('filters-toggle-train')));
      await tester.pumpAndSettle();
      expect(find.text('Arată 1 traseu'), findsOneWidget);
    },
  );

  testWidgets(
    'MapFiltersSheet uses server total from mapTrailSearchTotalProvider with Romanian plurals',
    (tester) async {
      final trails = [
        _trail(id: 't1', difficulty: 0),
        _trail(id: 't2', difficulty: 1),
        _trail(id: 't3', difficulty: 2),
      ];

      final container = ProviderContainer(
        overrides: [
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          unitProvider.overrideWithValue('metric'),
          mapTrailSearchProvider(
            authorId: null,
            filterId: 'map',
          ).overrideWith(() => _StubMapTrailSearch(trails)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);
      container.read(mapTrailSearchTotalProvider.notifier).set(948);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: const Scaffold(body: MapFiltersSheet()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Arată 948 de trasee'), findsOneWidget);

      container.read(mapTrailSearchTotalProvider.notifier).set(27);
      await tester.pumpAndSettle();
      expect(find.text('Arată 27 de trasee'), findsOneWidget);

      container.read(mapTrailSearchTotalProvider.notifier).set(5);
      await tester.pumpAndSettle();
      expect(find.text('Arată 5 trasee'), findsOneWidget);

      container.read(mapTrailSearchTotalProvider.notifier).set(1);
      await tester.pumpAndSettle();
      expect(find.text('Arată 1 traseu'), findsOneWidget);
    },
  );

  test('exploreShowResultsCount formats Romanian and English plurals', () {
    final ro = lookupAppLocalizations(const Locale('ro'));
    expect(ro.exploreShowResultsCount(0), 'Arată 0 trasee');
    expect(ro.exploreShowResultsCount(1), 'Arată 1 traseu');
    expect(ro.exploreShowResultsCount(5), 'Arată 5 trasee');
    expect(ro.exploreShowResultsCount(19), 'Arată 19 trasee');
    expect(ro.exploreShowResultsCount(20), 'Arată 20 de trasee');
    expect(ro.exploreShowResultsCount(27), 'Arată 27 de trasee');
    expect(ro.exploreShowResultsCount(105), 'Arată 105 trasee');
    expect(ro.exploreShowResultsCount(948), 'Arată 948 de trasee');

    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.exploreShowResultsCount(1), 'Show 1 trail');
    expect(en.exploreShowResultsCount(5), 'Show 5 trails');
  });
}
