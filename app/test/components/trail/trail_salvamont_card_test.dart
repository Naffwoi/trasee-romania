import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/trail_salvamont_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/util/emergency/gsm_viewshed.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

void main() {
  late SalvamontDataset dataset;

  setUpAll(() {
    final raw = File('assets/data/salvamont_ro.json').readAsStringSync();
    dataset = SalvamontDataset.fromJson(
      jsonDecode(raw) as Map<String, dynamic>,
    );
  });

  testWidgets(
    'TrailSalvamontCard renders Salvamont base title, distance (+ signal when GSM covered), primary Sună · 0725 826 668, outlined 112, and Alte numere Salvamont link',
    (tester) async {
      final predealTrail = Trail.mock().copyWith(lat: 45.5040, lon: 25.5760);

      Future<void> pumpCard({required bool? gsmCovered}) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              salvamontDatasetProvider.overrideWith((ref) async => dataset),
              localeProvider.overrideWithValue(const Locale('ro')),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: TrailSalvamontCard(
                    trail: predealTrail,
                    hasFullGsmSignalOverride: gsmCovered,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpCard(gsmCovered: true);
      expect(find.textContaining('Salvamont '), findsWidgets);
      expect(find.textContaining('de traseu'), findsOneWidget);
      expect(find.textContaining('semnal bun pe tot traseul'), findsOneWidget);
      expect(find.text('Sună · 0725 826 668'), findsOneWidget);
      expect(find.byKey(const ValueKey('salvamont-call-112')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('salvamont-local-toggle')),
        findsOneWidget,
      );

      await pumpCard(gsmCovered: false);
      expect(find.textContaining('semnal bun pe tot traseul'), findsNothing);
    },
  );

  testWidgets(
    'TrailSalvamontCard with no DEM loaded never shows semnal bun and renders neutral distance state',
    (tester) async {
      final predealTrail = Trail.mock().copyWith(lat: 45.5040, lon: 25.5760);
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.5040, lon: 25.5760, ele: 1200),
                  Wpt(lat: 45.5060, lon: 25.5780, ele: 1250),
                  Wpt(lat: 45.5080, lon: 25.5800, ele: 1300),
                  Wpt(lat: 45.5100, lon: 25.5820, ele: 1350),
                ],
              ),
            ],
          ),
        ];

      final spatialIndex = EmergencySpatialIndex.fromJson(const {
        'v': 1,
        'towers': [
          // Nearby tower that would look clear on fake flat 1200m terrain.
          [4552000, 2558000, 1400, 40, 15, 1],
        ],
        'peaks': <Object>[],
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salvamontDatasetProvider.overrideWith((ref) async => dataset),
            localeProvider.overrideWithValue(const Locale('ro')),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: TrailSalvamontCard(
                  trail: predealTrail,
                  gpx: gpx,
                  spatialIndex: spatialIndex,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('de traseu'), findsOneWidget);
      expect(find.textContaining('semnal bun pe tot traseul'), findsNothing);

      // Even with an explicit DemTileGrid that has no loaded elevation data,
      // never claim good signal.
      final emptyDem = DemTileGrid(customSampler: (_, _) => null);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salvamontDatasetProvider.overrideWith((ref) async => dataset),
            localeProvider.overrideWithValue(const Locale('ro')),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: SingleChildScrollView(
                child: TrailSalvamontCard(
                  trail: predealTrail,
                  gpx: gpx,
                  demGrid: emptyDem,
                  spatialIndex: spatialIndex,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('de traseu'), findsOneWidget);
      expect(find.textContaining('semnal bun pe tot traseul'), findsNothing);
    },
  );

  group('unknown signal state (H.1-8)', () {
    const roUnknown = 'Semnal: nu știm (lipsesc datele de teren)';
    const enUnknown = 'Signal: unknown (missing terrain data)';

    final trail = Trail.mock().copyWith(lat: 45.5040, lon: 25.5760);
    final gpx = Gpx()
      ..trks = [
        Trk(
          trksegs: [
            Trkseg(
              trkpts: [
                Wpt(lat: 45.5040, lon: 25.5760, ele: 1200),
                Wpt(lat: 45.5060, lon: 25.5780, ele: 1250),
                Wpt(lat: 45.5080, lon: 25.5800, ele: 1300),
                Wpt(lat: 45.5100, lon: 25.5820, ele: 1350),
              ],
            ),
          ],
        ),
      ];
    final spatialIndex = EmergencySpatialIndex.fromJson(const {
      'v': 1,
      'towers': [
        [4552000, 2558000, 1400, 40, 15, 1],
      ],
      'peaks': <Object>[],
    });

    Future<void> pump(
      WidgetTester tester, {
      String lang = 'ro',
      DemTileGrid? dem,
      bool? override,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salvamontDatasetProvider.overrideWith((ref) async => dataset),
            localeProvider.overrideWithValue(Locale(lang)),
          ],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale(lang),
            home: Scaffold(
              body: SingleChildScrollView(
                child: TrailSalvamontCard(
                  trail: trail,
                  gpx: gpx,
                  demGrid: dem,
                  spatialIndex: spatialIndex,
                  hasFullGsmSignalOverride: override,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets(
      'demGrid == null (RO) shows only the distance, no signal text at all',
      (tester) async {
        await pump(tester);
        expect(find.textContaining('de traseu'), findsOneWidget);
        expect(find.textContaining('nu știm'), findsNothing);
        expect(find.textContaining(roUnknown), findsNothing);
        expect(find.textContaining('semnal'), findsNothing);
        expect(find.textContaining('Semnal'), findsNothing);
        final text = tester
            .widgetList<Text>(find.textContaining('de traseu'))
            .single
            .data!;
        // Exactly salvamont_distance_only(distStr): no " · signal" suffix.
        expect(text, isNot(contains(' · ')));
      },
    );

    testWidgets('emptyDem (terrainUnknown) renders "nu știm"', (tester) async {
      await pump(tester, dem: DemTileGrid(customSampler: (_, _) => null));
      expect(find.textContaining(roUnknown), findsOneWidget);
      expect(find.textContaining('semnal bun pe tot traseul'), findsNothing);
    });

    testWidgets('demGrid == null (EN) hides the signal line completely', (
      tester,
    ) async {
      await pump(tester, lang: 'en');
      expect(find.textContaining(enUnknown), findsNothing);
      expect(find.textContaining('Signal'), findsNothing);
      expect(find.textContaining('unknown'), findsNothing);
    });

    testWidgets(
      'demGrid == null stays hidden after a rebuild and a non-null override wins',
      (tester) async {
        await pump(tester);
        expect(find.textContaining('nu știm'), findsNothing);
        await pump(tester, override: true);
        expect(
          find.textContaining('semnal bun pe tot traseul'),
          findsOneWidget,
        );
        await pump(tester, override: null);
        expect(find.textContaining('nu știm'), findsNothing);
        expect(find.textContaining('semnal bun'), findsNothing);
      },
    );

    testWidgets(
      'non-null demGrid with no elevation coverage still renders "nu știm"',
      (tester) async {
        await pump(tester, dem: DemTileGrid(customSampler: (_, _) => null));
        expect(find.textContaining(roUnknown), findsOneWidget);
      },
    );

    testWidgets('real DemTileGrid with clear LOS still renders semnal bun', (
      tester,
    ) async {
      await pump(tester, dem: DemTileGrid(customSampler: (_, _) => 1000.0));
      expect(find.textContaining('semnal bun pe tot traseul'), findsOneWidget);
      expect(find.textContaining(roUnknown), findsNothing);
    });

    testWidgets('explicit override false keeps neutral distance-only output', (
      tester,
    ) async {
      await pump(tester, override: false);
      expect(find.textContaining('de traseu'), findsOneWidget);
      expect(find.textContaining(roUnknown), findsNothing);
      expect(find.textContaining('semnal bun pe tot traseul'), findsNothing);
    });
  });

  group('H.2-6b: locale resolves via resolveAppLocale, never hardcoded ro', () {
    final trail = Trail.mock().copyWith(lat: 45.5040, lon: 25.5760);

    // No AppLocalizations delegate: the card has to resolve texts itself.
    Future<void> pumpBare(
      WidgetTester tester, {
      required Locale? appLocale,
      required Locale device,
      Locale? pref,
    }) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            salvamontDatasetProvider.overrideWith((ref) async => dataset),
            localeProvider.overrideWithValue(pref),
          ],
          child: MaterialApp(
            // Nested Localizations (framework delegates only): the
            // Localizations locale is [appLocale], even when unsupported, and
            // no contextual AppLocalizations exists.
            home: Localizations(
              locale: appLocale ?? const Locale('en'),
              delegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              child: Scaffold(
                body: SingleChildScrollView(
                  child: TrailSalvamontCard(
                    trail: trail,
                    hasFullGsmSignalOverride: true,
                    deviceLocale: () => device,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final supported in AppLocalizations.supportedLocales) {
      testWidgets('app locale ${supported.languageCode} (no delegate)', (
        tester,
      ) async {
        await pumpBare(
          tester,
          appLocale: supported,
          device: const Locale('ja'),
        );
        final l10n = lookupAppLocalizations(supported);
        expect(find.text(l10n.salvamont_call_short), findsOneWidget);
        expect(find.textContaining(l10n.salvamont_signal_good), findsOneWidget);
      });
    }

    testWidgets('unsupported app locale falls to the device locale (de)', (
      tester,
    ) async {
      await pumpBare(
        tester,
        appLocale: const Locale('ja'),
        device: const Locale('de'),
      );
      final de = lookupAppLocalizations(const Locale('de'));
      expect(find.text(de.salvamont_call_short), findsOneWidget);
    });

    testWidgets('unsupported app + device locale (ja) renders English', (
      tester,
    ) async {
      await pumpBare(
        tester,
        appLocale: const Locale('ja'),
        device: const Locale('ja'),
      );
      final en = lookupAppLocalizations(const Locale('en'));
      final ro = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(en.salvamont_call_short), findsOneWidget);
      expect(find.textContaining(ro.salvamont_signal_good), findsNothing);
    });

    testWidgets('chosen locale pref (fr) wins over the Localizations locale', (
      tester,
    ) async {
      await pumpBare(
        tester,
        appLocale: const Locale('de'),
        device: const Locale('ja'),
        pref: const Locale('fr'),
      );
      final fr = lookupAppLocalizations(const Locale('fr'));
      expect(find.text(fr.salvamont_call_short), findsOneWidget);
    });
  });
}
