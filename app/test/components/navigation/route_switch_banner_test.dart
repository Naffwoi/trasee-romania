import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/off_trail_sheet.dart';
import 'package:hiiko/components/navigation/route_switch_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/navigation/alternate_route_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';

Widget _wrapRo(Widget child) => MaterialApp(
  locale: const Locale('ro'),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  home: Scaffold(body: child),
);

const _route = <NavTrackPoint>[
  NavTrackPoint(lat: 45.0, lon: 25.0, ele: 1000, distanceM: 0, gradePct: 0),
  NavTrackPoint(lat: 45.01, lon: 25.0, ele: 1000, distanceM: 1112, gradePct: 0),
];

void main() {
  testWidgets('longer path: title, km with comma, minutes, both buttons', (
    tester,
  ) async {
    var accepted = 0;
    var kept = 0;
    await tester.pumpWidget(
      _wrapRo(
        RouteSwitchBanner(
          offer: const RouteSwitchOffer(
            route: _route,
            extraM: 1200,
            extraMin: 15,
            destinationName: 'Azuga',
          ),
          onAccept: () => accepted++,
          onKeep: () => kept++,
        ),
      ),
    );
    expect(find.text('Altă potecă spre Azuga'), findsOneWidget);
    expect(
      find.text('Cu 1,2 km și 15 min mai mult decât traseul ales'),
      findsOneWidget,
    );
    expect(find.text('Da, schimb'), findsOneWidget);
    expect(find.text('Rămân pe al meu'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('route-switch-accept')));
    await tester.tap(find.byKey(const ValueKey('route-switch-keep')));
    expect(accepted, 1);
    expect(kept, 1);
  });

  testWidgets('shorter path uses the shorter text', (tester) async {
    await tester.pumpWidget(
      _wrapRo(
        RouteSwitchBanner(
          offer: const RouteSwitchOffer(
            route: _route,
            extraM: -800,
            extraMin: -9,
            destinationName: 'Azuga',
          ),
          onAccept: () {},
          onKeep: () {},
        ),
      ),
    );
    expect(find.text('Cu 0,8 km mai scurt decât traseul ales'), findsOneWidget);
  });

  testWidgets('empty destination falls back to „destinație”', (tester) async {
    await tester.pumpWidget(
      _wrapRo(
        RouteSwitchBanner(
          offer: const RouteSwitchOffer(
            route: _route,
            extraM: 300,
            extraMin: 4,
            destinationName: '',
          ),
          onAccept: () {},
          onKeep: () {},
        ),
      ),
    );
    expect(find.text('Altă potecă spre destinație'), findsOneWidget);
  });

  testWidgets('offline banner: question and Da / Nu', (tester) async {
    var yes = 0;
    var no = 0;
    await tester.pumpWidget(
      _wrapRo(
        RouteSwitchOfflineBanner(
          offer: const RouteSwitchOfflineOffer(destinationName: 'Azuga'),
          onStopAlerts: () => yes++,
          onKeepAlerts: () => no++,
        ),
      ),
    );
    expect(
      find.text('Pari pe altă potecă spre Azuga. Oprim alertele?'),
      findsOneWidget,
    );
    await tester.tap(find.text('Da'));
    await tester.tap(find.text('Nu'));
    expect(yes, 1);
    expect(no, 1);
  });

  testWidgets('fits at 320 px width and 1.3× text without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(
          size: Size(320, 640),
          textScaler: TextScaler.linear(1.3),
        ),
        child: _wrapRo(
          RouteSwitchBanner(
            offer: const RouteSwitchOffer(
              route: _route,
              extraM: 12300,
              extraMin: 125,
              destinationName: 'Cabana cu nume foarte lung',
            ),
            onAccept: () {},
            onKeep: () {},
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('off-trail sheet shows the offer in place of the red banner', (
    tester,
  ) async {
    final offers = ValueNotifier<RouteSwitchOffer?>(null);
    addTearDown(offers.dispose);
    var accepted = 0;
    await tester.pumpWidget(
      _wrapRo(
        OffTrailSheet(
          optionsListenable: ValueNotifier(const OffTrailOptionsSnapshot()),
          routeSwitchOffer: offers,
          onAcceptRouteSwitch: () => accepted++,
        ),
      ),
    );
    expect(find.byKey(const ValueKey('offtrail-sheet-banner')), findsOneWidget);
    offers.value = const RouteSwitchOffer(
      route: _route,
      extraM: 500,
      extraMin: 7,
      destinationName: 'Azuga',
    );
    await tester.pump();
    expect(find.byKey(const ValueKey('offtrail-sheet-banner')), findsNothing);
    expect(find.byKey(const ValueKey('route-switch-banner')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('route-switch-accept')));
    expect(accepted, 1);
  });

  group('PathChangeBanner (D4 Schimbi traseul?)', () {
    testWidgets('renders title, body with positive/negative/same delta, and >=48dp buttons', (
      tester,
    ) async {
      var accepted = 0;
      var kept = 0;

      await tester.pumpWidget(
        _wrapRo(
          PathChangeBanner(
            trailName: 'Valea Cerbului',
            destinationName: 'Vârful Omu',
            estimatedRemaining: const Duration(hours: 1, minutes: 25),
            extraMinutes: 15,
            onAccept: () => accepted++,
            onKeep: () => kept++,
          ),
        ),
      );

      expect(find.byKey(const Key('path-change-banner')), findsOneWidget);
      expect(find.text('Schimbi traseul?'), findsOneWidget);
      expect(
        find.text(
          'Ești pe Valea Cerbului. Ajungi la Vârful Omu în 1 h 25 min (+15 min).',
        ),
        findsOneWidget,
      );
      expect(find.text('Da, schimb'), findsOneWidget);
      expect(find.text('Rămân pe al meu'), findsOneWidget);

      final acceptSize = tester.getSize(
        find.byKey(const Key('path-change-accept')),
      );
      final keepSize = tester.getSize(
        find.byKey(const Key('path-change-keep')),
      );
      expect(acceptSize.height, greaterThanOrEqualTo(48));
      expect(keepSize.height, greaterThanOrEqualTo(48));

      await tester.tap(find.byKey(const Key('path-change-accept')));
      await tester.tap(find.byKey(const Key('path-change-keep')));
      expect(accepted, 1);
      expect(kept, 1);

      // Negative delta
      await tester.pumpWidget(
        _wrapRo(
          PathChangeBanner(
            trailName: 'Jepii Mari',
            destinationName: 'Cabana Caraiman',
            estimatedRemaining: const Duration(minutes: 40),
            extraMinutes: -10,
            onAccept: () {},
            onKeep: () {},
          ),
        ),
      );
      expect(
        find.text(
          'Ești pe Jepii Mari. Ajungi la Cabana Caraiman în 40 min (-10 min).',
        ),
        findsOneWidget,
      );

      // Zero delta
      await tester.pumpWidget(
        _wrapRo(
          PathChangeBanner(
            trailName: 'Jepii Mari',
            destinationName: 'Cabana Caraiman',
            estimatedRemaining: const Duration(hours: 2),
            extraMinutes: 0,
            onAccept: () {},
            onKeep: () {},
          ),
        ),
      );
      expect(
        find.text(
          'Ești pe Jepii Mari. Ajungi la Cabana Caraiman în 2 h (același timp).',
        ),
        findsOneWidget,
      );
    });

    testWidgets('fits at 320x568@1.3x, 375x667, and 430x932 without overflow', (
      tester,
    ) async {
      const specs = <(Size, double)>[
        (Size(320, 568), 1.3),
        (Size(375, 667), 1.0),
        (Size(430, 932), 1.0),
      ];
      for (final (size, scale) in specs) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: _wrapRo(
              Padding(
                padding: const EdgeInsets.all(12),
                child: PathChangeBanner(
                  trailName: 'Poteca de Creastă Vest cu nume foarte lung',
                  destinationName: 'Cabana Omu și Refugiul Salvamont',
                  estimatedRemaining: const Duration(hours: 2, minutes: 35),
                  extraMinutes: 25,
                  onAccept: () {},
                  onKeep: () {},
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }
    });
  });
}
