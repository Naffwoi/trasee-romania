import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/map/explore_quick_chips.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/category_preference.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/subcategory_preference.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/category_preference_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/subcategory_preference_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/routes/trail_filter_screen.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

class _StubTrailFilter extends TrailFilterNotifier {
  _StubTrailFilter(this._initialFilter);

  final TrailFilter _initialFilter;

  @override
  Future<TrailFilter> build(String filterId) async {
    defaultFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
    return _initialFilter;
  }
}

class _StubMapTrailSearchWithTrails extends MapTrailSearch {
  _StubMapTrailSearchWithTrails(this._trails);

  final List<TrailSearchResult> _trails;

  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => _trails;

  @override
  void searchInBounds(ml.LngLatBounds bounds, {TrailFilter? passedFilter}) {}
}

class _StubCategories extends CategoryNotifier {
  @override
  Future<List<Category>> build() async => const [];
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubCatPrefs extends CategoryPreferenceNotifier {
  @override
  Future<List<CategoryPreference>> build() async => const [];
}

class _StubSubPrefs extends SubcategoryPreferenceNotifier {
  @override
  Future<List<SubcategoryPreference>> build() async => const [];
}

TrailSearchResult _makeDummyTrailSearchResult({
  required String id,
  required double distance,
  int difficulty = 0,
}) {
  return TrailSearchResult(
    id: id,
    author: 'author1',
    authorName: 'Hiker',
    authorAvatar: '',
    name: 'Trail $id',
    description: '',
    location: 'Munți',
    distance: distance,
    elevationGain: 500,
    elevationLoss: 500,
    duration: 3600,
    difficulty: difficulty,
    completed: false,
    date: 1700000000,
    created: 1700000000,
    public: true,
    thumbnail: '',
    likeCount: 0,
    gpx: '',
    geo: const GeoLocation(lat: 45.5, lng: 25.5),
  );
}

void main() {
  testWidgets(
    'ExploreQuickChips with 2 active filters displays reset chip and dismissible chips',
    (tester) async {
      final initialFilter = buildDefaultTrailFilter(
        kOfflineTrailFilterValues,
      ).copyWith(
        difficulty: const [1], // Medie
        tags: const [Tag(id: 'water', name: 'Apă pe traseu')],
      );

      final container = ProviderContainer(
        overrides: [
          trailFilterProvider(
            'map',
          ).overrideWith(() => _StubTrailFilter(initialFilter)),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: Scaffold(body: ExploreQuickChips()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. With 2 active filters, bar displays "Șterge filtrele" + 2 chips with Icons.close deleteIcon
      expect(find.text('Șterge filtrele'), findsOneWidget);
      expect(find.text('Dificultate: Medie'), findsOneWidget);
      expect(find.text('Apă pe traseu'), findsOneWidget);

      final tagChip = find.widgetWithText(InputChip, 'Apă pe traseu');
      expect(tagChip, findsOneWidget);

      final diffChip = find.widgetWithText(InputChip, 'Dificultate: Medie');
      expect(diffChip, findsOneWidget);

      // 2. Tap close on "Apă pe traseu" removes only that filter
      final closeOnTag = find.descendant(
        of: tagChip,
        matching: find.byIcon(Icons.close),
      );
      expect(closeOnTag, findsOneWidget);

      await tester.tap(closeOnTag);
      await tester.pumpAndSettle();

      // Apă pe traseu is removed
      expect(find.text('Apă pe traseu'), findsNothing);

      // Dificultate: Medie remains active
      expect(find.text('Dificultate: Medie'), findsOneWidget);

      // Now only 1 active filter remains (< 2), so "Șterge filtrele" is hidden
      expect(find.text('Șterge filtrele'), findsNothing);

      expect(container.read(trailFilterProvider('map')).value!.tags, isEmpty);
      expect(container.read(trailFilterProvider('map')).value!.difficulty, [1]);
    },
  );

  testWidgets(
    'TrailFilterScreen distance slider updates live hit count on apply button',
    (tester) async {
      final defaultFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
      final trails = [
        _makeDummyTrailSearchResult(id: 't1', distance: 3000), // 3 km
        _makeDummyTrailSearchResult(id: 't2', distance: 12000), // 12 km
        _makeDummyTrailSearchResult(id: 't3', distance: 25000), // 25 km
      ];

      final container = ProviderContainer(
        overrides: [
          trailFilterProvider(
            'map',
          ).overrideWith(() => _StubTrailFilter(defaultFilter)),
          mapTrailSearchProvider(authorId: null, filterId: 'map').overrideWith(
            () => _StubMapTrailSearchWithTrails(trails),
          ),
          unitProvider.overrideWithValue('metric'),
          categoryProvider.overrideWith(_StubCategories.new),
          subcategoryProvider.overrideWith(_StubSubcategories.new),
          categoryPreferenceProvider.overrideWith(_StubCatPrefs.new),
          subcategoryPreferenceProvider.overrideWith(_StubSubPrefs.new),
        ],
      );
      addTearDown(container.dispose);

      await container.read(trailFilterProvider('map').future);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('ro'),
            home: TrailFilterScreen(filterId: 'map'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Initially all 3 trails match distanceMax (100,000m)
      expect(find.text('Arată 3 trasee'), findsOneWidget);

      // Update distance slider to max 15 km (15000m) -> t1 and t2 match
      container
          .read(trailFilterProvider('map').notifier)
          .updateFilter((f) => f.copyWith(distanceMax: 15000));
      await tester.pumpAndSettle();
      expect(find.text('Arată 2 trasee'), findsOneWidget);

      // Update distance slider to max 2 km (2000m) -> 0 match
      container
          .read(trailFilterProvider('map').notifier)
          .updateFilter((f) => f.copyWith(distanceMax: 2000));
      await tester.pumpAndSettle();
      expect(find.text('Arată 0 trasee'), findsOneWidget);

      // Button is still clickable and doesn't block adjusting back
      final buttonFinder = find.widgetWithText(FilledButton, 'Arată 0 trasee');
      expect(buttonFinder, findsOneWidget);
      final button = tester.widget<FilledButton>(buttonFinder);
      expect(button.onPressed, isNotNull);

      // Adjust distance back to 50 km
      container
          .read(trailFilterProvider('map').notifier)
          .updateFilter((f) => f.copyWith(distanceMax: 50000));
      await tester.pumpAndSettle();
      expect(find.text('Arată 3 trasee'), findsOneWidget);
    },
  );
}
