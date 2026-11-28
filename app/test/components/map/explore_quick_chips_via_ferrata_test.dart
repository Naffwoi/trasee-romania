import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/explore_quick_chips.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

class _StubTrailFilter extends TrailFilterNotifier {
  @override
  Future<TrailFilter> build(String filterId) async {
    defaultFilter = buildDefaultTrailFilter(kOfflineTrailFilterValues);
    return defaultFilter;
  }
}

class _StubSubcategories extends SubcategoryNotifier {
  _StubSubcategories(this._subs);
  final List<Subcategory> _subs;

  @override
  List<Subcategory> build() => _subs;
}

Widget _wrap({
  required List<Subcategory> subcategories,
  required ProviderContainer container,
}) {
  return UncontrolledProviderScope(
    container: container,
    child: MaterialApp(
      locale: const Locale('ro'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ro')],
      home: const Scaffold(
        body: ExploreQuickChips(filterId: 'map'),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'ExploreQuickChips toggles Via Ferrata subcategory cleanly without duplicate active chip',
    (tester) async {
      const vfSub = Subcategory(
        id: 'sub-via-ferrata',
        category: 'cat-hiking',
        name: 'Via Ferrata',
      );
      final container = ProviderContainer(
        overrides: [
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
          subcategoryProvider.overrideWith(() => _StubSubcategories(const [vfSub])),
          unitProvider.overrideWithValue('metric'),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrap(subcategories: const [vfSub], container: container));
      await tester.pumpAndSettle();

      final vfChip = find.byKey(const ValueKey('explore-chip-via-ferrata'));
      expect(vfChip, findsOneWidget);
      expect(find.text('Via Ferrata'), findsOneWidget);
      expect(container.read(trailFilterProvider('map')).value!.subcategory, isEmpty);

      await tester.tap(vfChip);
      await tester.pump();
      expect(
        container.read(trailFilterProvider('map')).value!.subcategory.map((s) => s.id),
        ['sub-via-ferrata'],
      );
      expect(
        find.byKey(const ValueKey('active-filter-subcategory-sub-via-ferrata')),
        findsNothing,
      );

      await tester.tap(vfChip);
      await tester.pump();
      expect(container.read(trailFilterProvider('map')).value!.subcategory, isEmpty);
    },
  );

  testWidgets(
    'ExploreQuickChips hides Via Ferrata chip when subcategory is absent',
    (tester) async {
      final container = ProviderContainer(
        overrides: [
          trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
          subcategoryProvider.overrideWith(() => _StubSubcategories(const [])),
          unitProvider.overrideWithValue('metric'),
        ],
      );
      addTearDown(container.dispose);

      await tester.pumpWidget(_wrap(subcategories: const [], container: container));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('explore-chip-via-ferrata')), findsNothing);
    },
  );
}
