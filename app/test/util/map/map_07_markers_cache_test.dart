import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/trail_markers.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/subcategory.dart';

void main() {
  group('MAP-07 UnclusteredTrailMarkersCache', () {
    testWidgets('returns cached marker list when inputs are identical and invalidates on change', (tester) async {
      final cache = UnclusteredTrailMarkersCache();
      final features = <dynamic>[
        <String, dynamic>{
          'properties': <String, dynamic>{'point_count': 1, 'id': 't1'},
          'geometry': <String, dynamic>{
            'coordinates': <double>[25.4, 45.4],
          },
        },
      ];
      final trails = <TrailSearchResult>[
        TrailSearchResult.mock().copyWith(id: 't1', name: 'Trail 1'),
      ];
      final categories = <Category>[];
      final subcategories = <Subcategory>[];

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(primaryColor: Colors.green),
          home: Builder(
            builder: (context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final first = cache.get(
        features: features,
        trails: trails,
        categories: categories,
        subcategories: subcategories,
        context: capturedContext,
        onTrailTap: (_) {},
      );
      final second = cache.get(
        features: features,
        trails: trails,
        categories: categories,
        subcategories: subcategories,
        context: capturedContext,
        onTrailTap: (_) {},
      );
      expect(first, hasLength(1));
      expect(identical(first, second), isTrue);

      // New features list invalidates cache.
      final features2 = List<dynamic>.from(features);
      final third = cache.get(
        features: features2,
        trails: trails,
        categories: categories,
        subcategories: subcategories,
        context: capturedContext,
        onTrailTap: (_) {},
      );
      expect(identical(third, first), isFalse);
    });
  });
}
