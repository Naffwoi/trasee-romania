import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/route_planner/route_alerts_banner.dart';
import 'package:hiiko/components/trail/highlight_category_ui.dart';
import 'package:hiiko/components/trail/trail_highlights_section.dart';
import 'package:hiiko/components/trail/trail_view_viewer_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/trail/filter.dart';

Widget _wrapApp(Widget child, {Locale locale = const Locale('en')}) {
  return MaterialApp(
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    theme: ThemeData.light().copyWith(extensions: [OutdoorTokens.light()]),
    home: Scaffold(body: child),
  );
}

void main() {
  group('TRAIL-02 matchesTrailCategoryFilter', () {
    test('selecting a subcategory narrows its parent category', () {
      final hiking = Category(id: 'cat-hike', name: 'Hiking');
      final cycling = Category(id: 'cat-bike', name: 'Cycling');
      final ridgeSub = Subcategory(
        id: 'sub-ridge',
        name: 'Ridge',
        category: 'cat-hike',
      );
      final filter = TrailFilter(
        q: '',
        category: [hiking, cycling],
        subcategory: [ridgeSub],
        difficulty: const [0, 1, 2],
        tags: const [],
        distanceMin: 0,
        distanceMax: 100000,
        distanceLimit: 100000,
        elevationGainMin: 0,
        elevationGainMax: 5000,
        elevationGainLimit: 5000,
        elevationLossMin: 0,
        elevationLossMax: 5000,
        elevationLossLimit: 5000,
        near: TrailNear(radius: 0),
        sort: TrailFilterSort.created,
        sortOrder: SortOrder.desc,
      );

      // Same parent category, different subcategory -> excluded.
      expect(
        matchesTrailCategoryFilter(
          filter,
          categoryId: 'cat-hike',
          subcategoryId: 'sub-valley',
        ),
        isFalse,
      );
      // Matching selected subcategory -> included.
      expect(
        matchesTrailCategoryFilter(
          filter,
          categoryId: 'cat-hike',
          subcategoryId: 'sub-ridge',
        ),
        isTrue,
      );
      // Other selected parent category without selected subcategories -> included.
      expect(
        matchesTrailCategoryFilter(
          filter,
          categoryId: 'cat-bike',
          subcategoryId: null,
        ),
        isTrue,
      );
    });
  });

  group('TRAIL-19 HighlightCategoryUi', () {
    test('maps every HighlightCategory to an icon and non-empty localized label', () {
      final en = lookupAppLocalizations(const Locale('en'));
      final ro = lookupAppLocalizations(const Locale('ro'));

      for (final cat in HighlightCategory.values) {
        expect(cat.icon, isNotNull);
        expect(cat.localizedLabel(en), isNotEmpty);
        expect(cat.localizedLabel(ro), isNotEmpty);
      }
      expect(
        HighlightCategory.viewpoint.localizedLabel(en),
        en.report_kind_viewpoint,
      );
      expect(
        HighlightCategory.spring.localizedLabel(ro),
        ro.report_kind_spring,
      );
      expect(
        HighlightCategory.shelter.localizedLabel(ro),
        ro.report_kind_shelter,
      );
    });
  });

  group('TRAIL-21 vote guards, rollback & tip error handling', () {
    final sampleHighlight = TrailHighlight(
      id: 'hl-1',
      trailId: 'trail-1',
      category: HighlightCategory.viewpoint,
      title: 'Belvedere',
      lat: 45.4,
      lon: 25.5,
      ele: 1800,
      alongTrackStartM: 1200,
      alongTrackEndM: 1200,
      upvotes: 3,
      tips: const [
        TrailHighlightTip(
          id: 'tip-1',
          highlightId: 'hl-1',
          tip: 'Great sunrise view over the main ridge.',
          upvotes: 1,
        ),
      ],
    );

    testWidgets('TrailHighlightsSection blocks double-tap votes and rolls back on failure', (
      tester,
    ) async {
      var calls = 0;
      final completer = Completer<void>();

      await tester.pumpWidget(
        _wrapApp(
          TrailHighlightsSection(
            trailId: 'trail-1',
            highlights: [sampleHighlight],
            onUpvoteHighlight: (_) {
              calls++;
              return completer.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('trail-highlight-upvote-hl-1'));
      await tester.tap(btn);
      await tester.pump();
      // Second tap while in-flight must be ignored.
      await tester.tap(btn);
      await tester.pump();
      expect(calls, 1);

      // Optimistic count increased from 3 -> 4.
      expect(find.textContaining('4'), findsOneWidget);

      // Fail the vote -> optimistic state rolls back to 3.
      completer.completeError(Exception('network error'));
      await tester.pumpAndSettle();
      expect(find.textContaining('3'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('TrailHighlightsSection catches tip submission failure gracefully', (
      tester,
    ) async {
      await tester.pumpWidget(
        _wrapApp(
          TrailHighlightsSection(
            trailId: 'trail-1',
            highlights: [sampleHighlight],
            onAddTip: (_, _, _) async => throw Exception('500'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('trail-highlight-add-tip-btn-hl-1')),
      );
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const ValueKey('trail-highlight-tip-input-hl-1')),
        'Bring extra water before climbing the upper ridge',
      );
      await tester.tap(
        find.byKey(const ValueKey('trail-highlight-tip-submit-hl-1')),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
    });

    testWidgets('TrailViewViewerSheet blocks duplicate upvote and rolls back on error', (
      tester,
    ) async {
      var calls = 0;
      final completer = Completer<void>();
      final photo = TrailViewPhoto(
        id: 'photo-1',
        trailId: 'trail-1',
        lat: 45.4,
        lon: 25.5,
        ele: 1800,
        alongTrackM: 1200,
        capturedMonth: 7,
        upvotes: 2,
      );

      await tester.pumpWidget(
        _wrapApp(
          TrailViewViewerSheet(
            photos: [photo],
            onUpvote: (_) {
              calls++;
              return completer.future;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('trail-view-upvote-btn'));
      await tester.tap(btn);
      await tester.pump();
      await tester.tap(btn);
      await tester.pump();
      expect(calls, 1);

      completer.completeError(Exception('vote failed'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(SnackBar), findsOneWidget);
    });
  });

  group('PLAN-13 RouteAlertsBanner memoization', () {
    testWidgets('updates dry-stretch alert when waterPoints change', (
      tester,
    ) async {
      // ~10 km straight segment along lat 45.4.
      final polylines = <List<Geographic>>[
        const [
          Geographic(lat: 45.4, lon: 25.4),
          Geographic(lat: 45.4, lon: 25.53),
        ],
      ];

      await tester.pumpWidget(
        _wrapApp(
          RouteAlertsBanner(
            report: null,
            polylines: polylines,
            waterPoints: const [],
            initiallyExpanded: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('route-alerts-banner')), findsOneWidget);

      // Add a water source in the middle -> max dry stretch drops below 6 km.
      await tester.pumpWidget(
        _wrapApp(
          RouteAlertsBanner(
            report: null,
            polylines: polylines,
            waterPoints: const [(lat: 45.4, lon: 25.465)],
            initiallyExpanded: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('route-alerts-banner')), findsNothing);
    });
  });
}
