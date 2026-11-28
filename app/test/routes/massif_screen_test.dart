import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hiiko/components/me/massif_catalog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/journal/hike_summary.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/routes/massif_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

class _StubOnlineStatus extends OnlineStatus {
  _StubOnlineStatus(this._online);

  final bool _online;

  @override
  bool build() => _online;
}

Trail _trail({
  required String id,
  required String name,
  String? location,
  double distance = 12400,
  double gain = 1420,
  double duration = 18000,
  TrailDifficulty? difficulty = TrailDifficulty.moderate,
  double? lat,
  double? lon,
}) {
  return Trail.empty().copyWith(
    id: id,
    name: name,
    location: location,
    distance: distance,
    elevationGain: gain,
    duration: duration,
    difficulty: difficulty,
    lat: lat,
    lon: lon,
  );
}

Widget _wrapMassif({
  required String massifId,
  bool isOnline = true,
  List<Massif>? massifsOverride,
  List<Trail>? trailsOverride,
  Set<String>? downloadedRegionPaths,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
  GoRouter? router,
}) {
  final lightTheme = ThemeData.light(
    useMaterial3: true,
  ).copyWith(extensions: const [OutdoorTokens.light()]);
  final darkTheme = ThemeData.dark(
    useMaterial3: true,
  ).copyWith(extensions: const [OutdoorTokens.dark()]);

  final Widget app = router != null
      ? MaterialApp.router(
          routerConfig: router,
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: themeMode,
          builder: (context, child) {
            final data = MediaQuery.of(context);
            return MediaQuery(
              data: data.copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
        )
      : MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: locale,
          theme: lightTheme,
          darkTheme: darkTheme,
          themeMode: themeMode,
          builder: (context, child) {
            final data = MediaQuery.of(context);
            return MediaQuery(
              data: data.copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
          home: MassifScreen(
            massifId: massifId,
            massifsOverride: massifsOverride,
            trailsOverride: trailsOverride,
            downloadedRegionPaths: downloadedRegionPaths,
          ),
        );

  return ProviderScope(
    overrides: [
      onlineStatusProvider.overrideWith(() => _StubOnlineStatus(isOnline)),
      unitProvider.overrideWithValue('metric'),
    ],
    child: app,
  );
}

void main() {
  final sampleTrails = <Trail>[
    _trail(
      id: 't-bucegi-1',
      name: 'Bușteni – Vârful Omu',
      location: 'Bucegi',
      difficulty: TrailDifficulty.difficult,
      lat: 45.41,
      lon: 25.53,
    ),
    _trail(
      id: 't-bucegi-2',
      name: 'Sinaia – Cabana Babele',
      location: 'Bucegi',
      difficulty: TrailDifficulty.easy,
      distance: 8400,
      gain: 780,
      duration: 10800,
      lat: 45.40,
      lon: 25.49,
    ),
    _trail(
      id: 't-fagaras-1',
      name: 'Bâlea Lac – Vârful Moldoveanu',
      location: 'Făgăraș',
      lat: 45.60,
      lon: 24.73,
    ),
  ];

  testWidgets(
    'renders massif title, peak meta, filtered trail count, and tooltipped back button',
    (tester) async {
      await tester.pumpWidget(
        _wrapMassif(
          massifId: 'bucegi',
          massifsOverride: kDefaultRomanianMassifs,
          trailsOverride: sampleTrails,
          downloadedRegionPaths: const <String>{},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('massif-screen')), findsOneWidget);
      expect(find.text('Bucegi'), findsWidgets);
      expect(find.textContaining('Vârful Omu'), findsWidgets);
      expect(find.textContaining('2 505 m'), findsWidgets);
      expect(find.text('2 trasee'), findsOneWidget);

      // Filtered to Bucegi trails only.
      expect(find.text('Bușteni – Vârful Omu'), findsOneWidget);
      expect(find.text('Sinaia – Cabana Babele'), findsOneWidget);
      expect(find.text('Bâlea Lac – Vârful Moldoveanu'), findsNothing);

      // Online -> B10 no-signal banner hidden.
      expect(
        find.byKey(const ValueKey('massif-no-signal-banner')),
        findsNothing,
      );

      // Offline CTA shows download label when not downloaded.
      expect(find.text('Descarcă harta fără net'), findsOneWidget);

      // Every IconButton has a non-empty tooltip.
      final iconButtons = tester.widgetList<IconButton>(
        find.byType(IconButton),
      );
      expect(iconButtons, isNotEmpty);
      for (final btn in iconButtons) {
        expect(btn.tooltip, isNotNull);
        expect(btn.tooltip!.trim(), isNotEmpty);
      }
    },
  );

  testWidgets(
    'shows B10 no-signal downloaded banner and ready CTA when offline + downloaded',
    (tester) async {
      await tester.pumpWidget(
        _wrapMassif(
          massifId: 'bucegi',
          isOnline: false,
          massifsOverride: kDefaultRomanianMassifs,
          trailsOverride: sampleTrails,
          downloadedRegionPaths: const {'europe.romania.bucegi'},
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('massif-no-signal-banner')),
        findsOneWidget,
      );
      expect(
        find.text('Fără semnal · harta descărcată funcționează normal'),
        findsOneWidget,
      );
      expect(find.text('Harta masivului e descărcată'), findsOneWidget);
    },
  );

  testWidgets(
    'shows B10 no-signal missing banner when offline + not downloaded',
    (tester) async {
      await tester.pumpWidget(
        _wrapMassif(
          massifId: 'bucegi',
          isOnline: false,
          massifsOverride: kDefaultRomanianMassifs,
          trailsOverride: sampleTrails,
          downloadedRegionPaths: const <String>{},
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('massif-no-signal-banner')),
        findsOneWidget,
      );
      expect(
        find.text('Fără semnal · descarcă masivul când prinzi net'),
        findsOneWidget,
      );
      expect(find.text('Descarcă harta fără net'), findsOneWidget);
    },
  );

  testWidgets(
    'tapping offline CTA navigates to /settings/regions via GoRouter',
    (tester) async {
      final router = GoRouter(
        initialLocation: '/massif/bucegi',
        routes: [
          GoRoute(
            path: '/massif/:id',
            builder: (context, state) => MassifScreen(
              massifId: state.pathParameters['id']!,
              massifsOverride: kDefaultRomanianMassifs,
              trailsOverride: sampleTrails,
              downloadedRegionPaths: const <String>{},
            ),
          ),
          GoRoute(
            path: '/settings/regions',
            builder: (_, _) => const Scaffold(
              body: Center(child: Text('OFFLINE_REGIONS_DEST')),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(_wrapMassif(massifId: 'bucegi', router: router));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('massif-offline-cta')));
      await tester.pumpAndSettle();

      expect(find.text('OFFLINE_REGIONS_DEST'), findsOneWidget);
    },
  );

  for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
    for (final locale in const [Locale('ro'), Locale('en')]) {
      testWidgets(
        'zero overflow at 320x568 @ 1.3x (${themeMode.name}, ${locale.languageCode})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            _wrapMassif(
              massifId: 'bucegi',
              isOnline: false,
              massifsOverride: kDefaultRomanianMassifs,
              trailsOverride: sampleTrails,
              downloadedRegionPaths: const <String>{},
              themeMode: themeMode,
              locale: locale,
              textScale: 1.3,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
