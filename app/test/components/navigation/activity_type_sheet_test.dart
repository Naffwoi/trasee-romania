import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/activity_type_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _InMemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  SmartOutdoorPrefs _current = const SmartOutdoorPrefs();
  int updateCalls = 0;

  @override
  Future<SmartOutdoorPrefs> load() async => _current;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    _current = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    updateCalls++;
    _current = transform(_current);
    return _current;
  }
}

bool _isForbiddenGoldOrYellow(Color color) {
  final hsv = HSVColor.fromColor(color);
  return hsv.hue >= 35.0 && hsv.hue <= 60.0 && hsv.saturation > 0.35;
}

Widget _wrapHost({
  required Widget child,
  SmartOutdoorPrefsStore? store,
  SmartOutdoorPrefs? initialPrefs,
  Locale locale = const Locale('ro'),
  Brightness brightness = Brightness.light,
  double textScale = 1.0,
}) {
  return ProviderScope(
    overrides: [
      if (store != null) smartOutdoorPrefsStoreProvider.overrideWithValue(store),
      if (initialPrefs != null)
        initialSmartOutdoorPrefsProvider.overrideWithValue(initialPrefs),
    ],
    child: MaterialApp(
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      builder: (context, appChild) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: appChild!,
      ),
      home: Scaffold(body: child),
    ),
  );
}

void main() {
  group('ActivitySportMode wire activity_type mapping (RD12-1)', () {
    test('apiActivityType maps all ActivitySportMode values to wire strings', () {
      expect(ActivitySportMode.hiking.apiActivityType, 'hike');
      expect(ActivitySportMode.skiTouring.apiActivityType, 'ski_touring');
      expect(ActivitySportMode.alpineSki.apiActivityType, 'resort_ski');
      expect(ActivitySportMode.snowboard.apiActivityType, 'resort_ski');
      expect(ActivitySportMode.snowshoe.apiActivityType, 'snowshoe');
    });

    test('fromApiActivityType maps wire strings and falls back to hiking', () {
      expect(
        ActivitySportMode.fromApiActivityType('ski_touring'),
        ActivitySportMode.skiTouring,
      );
      expect(
        ActivitySportMode.fromApiActivityType('resort_ski'),
        ActivitySportMode.alpineSki,
      );
      expect(
        ActivitySportMode.fromApiActivityType('snowshoe'),
        ActivitySportMode.snowshoe,
      );
      expect(
        ActivitySportMode.fromApiActivityType('hike'),
        ActivitySportMode.hiking,
      );
      expect(
        ActivitySportMode.fromApiActivityType(null),
        ActivitySportMode.hiking,
      );
      expect(
        ActivitySportMode.fromApiActivityType(''),
        ActivitySportMode.hiking,
      );
      expect(
        ActivitySportMode.fromApiActivityType('paragliding'),
        ActivitySportMode.hiking,
      );
      expect(
        ActivitySportMode.fromApiActivityType('  SKI_TOURING  '),
        ActivitySportMode.skiTouring,
      );
    });
  });

  group('ActivityTypeSheet widget (RD12-1)', () {
    late _InMemorySmartOutdoorPrefsStore store;

    setUp(() {
      store = _InMemorySmartOutdoorPrefsStore();
    });

    testWidgets(
      'renders Romanian title, subtitle, tooltipped close button, and all 4 localized options',
      (tester) async {
        await tester.pumpWidget(
          _wrapHost(
            store: store,
            initialPrefs: const SmartOutdoorPrefs(),
            child: const ActivityTypeSheet(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('activity-type-sheet')), findsOneWidget);
        expect(find.text('Ce faci azi?'), findsOneWidget);
        expect(
          find.text(
            'Alege activitatea ca să adaptăm statisticile și profilul turei.',
          ),
          findsOneWidget,
        );

        expect(find.text('Drumeție'), findsOneWidget);
        expect(
          find.text('Traseu pe jos, statistici clasice de drumeție'),
          findsOneWidget,
        );
        expect(find.text('Schi de tură'), findsOneWidget);
        expect(
          find.text('Urcare + coborâri, pante peste 30° marcate'),
          findsOneWidget,
        );
        expect(find.text('Pârtie'), findsOneWidget);
        expect(
          find.text('Schi alpin sau snowboard pe pârtie'),
          findsOneWidget,
        );
        expect(find.text('Rachete de zăpadă'), findsOneWidget);
        expect(
          find.text('Drumeție pe zăpadă cu rachete'),
          findsOneWidget,
        );

        // Close button has non-empty tooltip and >= 48x48 hit target.
        final closeFinder = find.byKey(const ValueKey('activity-type-sheet-close'));
        expect(closeFinder, findsOneWidget);
        final closeBtn = tester.widget<IconButton>(closeFinder);
        expect(closeBtn.tooltip, isNotNull);
        expect(closeBtn.tooltip!.trim(), isNotEmpty);
        final closeSize = tester.getSize(closeFinder);
        expect(closeSize.width, greaterThanOrEqualTo(48));
        expect(closeSize.height, greaterThanOrEqualTo(48));

        // Zero BackdropFilter anywhere in the sheet.
        expect(find.byType(BackdropFilter), findsNothing);
      },
    );

    testWidgets('renders English localization cleanly', (tester) async {
      await tester.pumpWidget(
        _wrapHost(
          store: store,
          initialPrefs: const SmartOutdoorPrefs(),
          locale: const Locale('en'),
          child: const ActivityTypeSheet(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('What are you doing today?'), findsOneWidget);
      expect(find.text('Hike'), findsOneWidget);
      expect(find.text('Ski touring'), findsOneWidget);
      expect(find.text('Resort ski'), findsOneWidget);
      expect(find.text('Snowshoe'), findsOneWidget);
    });

    testWidgets(
      'tapping an option updates smartOutdoorPrefsProvider and persists preferredSportMode',
      (tester) async {
        late ProviderContainer container;
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
              initialSmartOutdoorPrefsProvider.overrideWithValue(
                const SmartOutdoorPrefs(
                  preferredSportMode: ActivitySportMode.hiking,
                ),
              ),
            ],
            child: Consumer(
              builder: (context, ref, _) {
                container = ProviderScope.containerOf(context);
                return const MaterialApp(
                  localizationsDelegates: [
                    AppLocalizations.delegate,
                    GlobalMaterialLocalizations.delegate,
                    GlobalWidgetsLocalizations.delegate,
                    GlobalCupertinoLocalizations.delegate,
                  ],
                  supportedLocales: AppLocalizations.supportedLocales,
                  locale: Locale('ro'),
                  home: Scaffold(body: ActivityTypeSheet()),
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          container.read(preferredSportModeProvider),
          ActivitySportMode.hiking,
        );

        await tester.tap(
          find.byKey(const ValueKey('activity-type-option-ski_touring')),
        );
        await tester.pumpAndSettle();

        expect(
          container.read(preferredSportModeProvider),
          ActivitySportMode.skiTouring,
        );
        expect(store.updateCalls, 1);
        expect((await store.load()).preferredSportMode, ActivitySportMode.skiTouring);

        await tester.tap(
          find.byKey(const ValueKey('activity-type-option-snowshoe')),
        );
        await tester.pumpAndSettle();

        expect(
          container.read(preferredSportModeProvider),
          ActivitySportMode.snowshoe,
        );
        expect(store.updateCalls, 2);
        expect((await store.load()).preferredSportMode, ActivitySportMode.snowshoe);
      },
    );

    testWidgets('uses custom onSelected callback when supplied', (tester) async {
      ActivitySportMode? picked;
      await tester.pumpWidget(
        _wrapHost(
          store: store,
          initialPrefs: const SmartOutdoorPrefs(),
          child: ActivityTypeSheet(
            selectedMode: ActivitySportMode.hiking,
            onSelected: (mode) => picked = mode,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(
        find.byKey(const ValueKey('activity-type-option-resort_ski')),
      );
      await tester.pumpAndSettle();

      expect(picked, ActivitySportMode.alpineSki);
    });

    testWidgets(
      'showActivityTypeSheet opens sheet, persists selection, pops with chosen mode, and supports close button',
      (tester) async {
        ActivitySportMode? result;
        await tester.pumpWidget(
          _wrapHost(
            store: store,
            initialPrefs: const SmartOutdoorPrefs(),
            child: Builder(
              builder: (ctx) => Center(
                child: FilledButton(
                  onPressed: () async {
                    result = await showActivityTypeSheet(ctx);
                  },
                  child: const Text('open-picker'),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('open-picker'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('activity-type-sheet')), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('activity-type-option-snowshoe')),
        );
        await tester.pumpAndSettle();

        expect(result, ActivitySportMode.snowshoe);
        expect(find.byKey(const ValueKey('activity-type-sheet')), findsNothing);

        // Re-open and close via tooltipped close button -> returns null.
        await tester.tap(find.text('open-picker'));
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('activity-type-sheet-close')),
        );
        await tester.pumpAndSettle();

        expect(result, isNull);
        expect(find.byKey(const ValueKey('activity-type-sheet')), findsNothing);
      },
    );

    testWidgets(
      'zero overflow and zero gold/yellow colors at 320x568 @ 1.3x in light and dark mode',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final brightness in const [Brightness.light, Brightness.dark]) {
          await tester.pumpWidget(
            _wrapHost(
              store: store,
              initialPrefs: const SmartOutdoorPrefs(
                preferredSportMode: ActivitySportMode.skiTouring,
              ),
              brightness: brightness,
              textScale: 1.3,
              child: const ActivityTypeSheet(),
            ),
          );
          await tester.pumpAndSettle();

          expect(tester.takeException(), isNull);
          expect(find.byType(BackdropFilter), findsNothing);

          // Ensure no decorated container or icon uses forbidden gold/yellow.
          for (final icon in tester.widgetList<Icon>(find.byType(Icon))) {
            if (icon.color != null) {
              expect(
                _isForbiddenGoldOrYellow(icon.color!),
                isFalse,
                reason: 'Icon color ${icon.color} must not be gold/yellow',
              );
            }
          }
          for (final container
              in tester.widgetList<Container>(find.byType(Container))) {
            final dec = container.decoration;
            if (dec is BoxDecoration) {
              if (dec.color != null) {
                expect(_isForbiddenGoldOrYellow(dec.color!), isFalse);
              }
            }
          }
        }

        // Verify palette tokens used are hiiko tokens (non-gold).
        expect(_isForbiddenGoldOrYellow(HiikoTokens.forest), isFalse);
        expect(_isForbiddenGoldOrYellow(HiikoTokens.mint), isFalse);
        expect(_isForbiddenGoldOrYellow(HiikoTokens.darkPrimary), isFalse);
      },
    );
  });
}
