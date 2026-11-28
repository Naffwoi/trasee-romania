import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_tag_chips.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/tag.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/theme/theme.dart';

Widget _wrap(
  Widget child, {
  ThemeData? theme,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.lightTheme,
    locale: locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    builder: (context, child) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: Scaffold(
      body: Padding(padding: const EdgeInsets.all(16), child: child),
    ),
  );
}

Waypoint _waypoint(String id, String name) => Waypoint(
  id: id,
  name: name,
  lat: 45.4,
  lon: 25.5,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

void main() {
  group('deriveTrailTagChips', () {
    test('returns empty list for trail with zero backing data', () {
      final trail = Trail.empty().copyWith(id: 'empty-1', name: 'Traseu gol');
      expect(deriveTrailTagChips(trail), isEmpty);
    });

    test('derives train, loop, and water from structured Trail booleans/fields', () {
      final trail = Trail.empty().copyWith(
        id: 'struct-1',
        name: 'Cheile Zărneștiului',
        railStationName: 'Zărnești',
        isLoop: true,
        isWaterGorge: true,
      );
      expect(
        deriveTrailTagChips(trail),
        containsAll(<TrailFeatureTag>[
          TrailFeatureTag.train,
          TrailFeatureTag.loop,
          TrailFeatureTag.water,
        ]),
      );
    });

    test('derives tags from Romanian/English tags and waypoints with diacritic normalization', () {
      final trail = Trail.empty().copyWith(
        id: 'rich-1',
        name: 'Bucegi',
        trainAccessible: true,
        isLoop: true,
        tags: const ['Câini OK', 'Familie'],
        expand: TrailExpand(
          tags: const [Tag(id: 't1', name: 'Priveliști de creastă')],
          waypointsViaTrail: [
            _waypoint('w1', 'Izvorul Rece'),
            _waypoint('w2', 'Cabana Mălăiești'),
          ],
        ),
      );

      expect(
        deriveTrailTagChips(trail),
        unorderedEquals(TrailFeatureTag.values),
      );
    });

    test('avoids false positives on substrings like zăpadă/capăt or pietrele', () {
      final trail = Trail.empty().copyWith(
        id: 'no-false-pos',
        name: 'Pietrele Doamnei',
        tags: const ['Zăpadă', 'Pietrele', 'Capăt traseu'],
        expand: TrailExpand(
          waypointsViaTrail: [_waypoint('w1', 'Petroșani')],
        ),
      );

      expect(deriveTrailTagChips(trail), isEmpty);
    });

    test('dogsOk and family only derive from tags, not waypoint names', () {
      final trail = Trail.empty().copyWith(
        id: 'wpt-only',
        name: 'Plimbare',
        expand: TrailExpand(
          waypointsViaTrail: [
            _waypoint('w1', 'Loc de joacă copii'),
            _waypoint('w2', 'Stână câini'),
          ],
        ),
      );

      expect(deriveTrailTagChips(trail), isEmpty);
    });
  });

  group('TrailTagChips widget', () {
    testWidgets('hides completely when no backing tags exist', (tester) async {
      final trail = Trail.empty().copyWith(id: 'bare-1', name: 'Bare');
      await tester.pumpWidget(_wrap(TrailTagChips(trail: trail)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('trail-tag-chips')), findsNothing);
    });

    testWidgets('renders localized chips with zero overflow at 320x568 @ 1.3x', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final trail = Trail.empty().copyWith(
        id: 'all-tags',
        name: 'Circuit Complet',
        trainAccessible: true,
        isLoop: true,
        isWaterGorge: true,
        tags: const ['Belvedere', 'Cabană', 'Câini OK', 'Copii'],
      );

      await tester.pumpWidget(
        _wrap(TrailTagChips(trail: trail), textScale: 1.3),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('trail-tag-chips')), findsOneWidget);
      expect(find.text('Priveliști'), findsOneWidget);
      expect(find.text('Cu trenul'), findsOneWidget);
      expect(find.text('Apă pe traseu'), findsOneWidget);
      expect(find.text('Circuit'), findsOneWidget);
      expect(find.text('Cabană'), findsOneWidget);
      expect(find.text('Câini OK'), findsOneWidget);
      expect(find.text('Familie'), findsOneWidget);
    });

    testWidgets('renders cleanly in dark and sun modes with English labels', (
      tester,
    ) async {
      final trail = Trail.empty().copyWith(
        id: 'en-tags',
        name: 'Ridge Loop',
        trainAccessible: true,
        isLoop: true,
        tags: const ['viewpoint', 'water', 'shelter', 'dogs', 'family'],
      );

      for (final theme in [AppTheme.darkTheme, AppTheme.sunTheme]) {
        await tester.pumpWidget(
          _wrap(
            TrailTagChips(trail: trail),
            theme: theme,
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('Views'), findsOneWidget);
        expect(find.text('By train'), findsOneWidget);
        expect(find.text('Water on route'), findsOneWidget);
        expect(find.text('Loop'), findsOneWidget);
        expect(find.text('Cabin'), findsOneWidget);
        expect(find.text('Dogs OK'), findsOneWidget);
        expect(find.text('Family'), findsOneWidget);
      }
    });
  });
}
