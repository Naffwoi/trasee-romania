import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/cabin_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

Widget _wrapSheet({
  required Widget child,
  ThemeMode themeMode = ThemeMode.light,
  Locale locale = const Locale('ro'),
  double textScale = 1.0,
}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: ThemeData.light(
      useMaterial3: true,
    ).copyWith(extensions: const [OutdoorTokens.light()]),
    darkTheme: ThemeData.dark(
      useMaterial3: true,
    ).copyWith(extensions: const [OutdoorTokens.dark()]),
    themeMode: themeMode,
    builder: (context, w) {
      final data = MediaQuery.of(context);
      return MediaQuery(
        data: data.copyWith(textScaler: TextScaler.linear(textScale)),
        child: w!,
      );
    },
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets(
    'minimal CabinPoiData renders ONLY non-null fields and hides call CTA when phone is null',
    (tester) async {
      await tester.pumpWidget(
        _wrapSheet(
          child: const CabinSheet(
            data: CabinPoiData(
              name: 'Cabana Omu',
              lat: 45.44572,
              lon: 25.45628,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('cabin-sheet')), findsOneWidget);
      expect(find.text('Cabana Omu'), findsOneWidget);
      expect(find.text('Navighează până aici'), findsOneWidget);
      expect(find.text('Copiază coordonatele'), findsOneWidget);

      // Must NEVER invent fake/null fields.
      expect(find.textContaining('Altitudine'), findsNothing);
      expect(find.byKey(const ValueKey('cabin-sheet-distance')), findsNothing);
      expect(find.byKey(const ValueKey('cabin-sheet-hours')), findsNothing);
      expect(find.byKey(const ValueKey('cabin-sheet-capacity')), findsNothing);
      expect(find.text('Sună cabana'), findsNothing);
      expect(find.byKey(const ValueKey('cabin-sheet-call-btn')), findsNothing);

      // Tooltipped close button present.
      final closeFinder = find.byKey(const ValueKey('cabin-sheet-close-btn'));
      expect(closeFinder, findsOneWidget);
      final closeBtn = tester.widget<IconButton>(closeFinder);
      expect(closeBtn.tooltip, isNotNull);
      expect(closeBtn.tooltip!.trim(), isNotEmpty);
    },
  );

  testWidgets('whitespace-only phone hides "Sună cabana" completely', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapSheet(
        child: const CabinSheet(
          data: CabinPoiData(
            name: 'Refugiul Șaua Strunga',
            lat: 45.43,
            lon: 25.42,
            phone: '   ',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Sună cabana'), findsNothing);
    expect(find.byKey(const ValueKey('cabin-sheet-call-btn')), findsNothing);
  });

  testWidgets(
    'renders all provided non-null fields and dispatches call, navigate, copy, and close callbacks',
    (tester) async {
      String? calledPhone;
      var navigated = false;
      String? copiedCoords;
      var closed = false;

      await tester.pumpWidget(
        _wrapSheet(
          child: CabinSheet(
            data: const CabinPoiData(
              name: 'Cabana Mălăiești',
              lat: 45.47412,
              lon: 25.44281,
              elevationM: 1720,
              phone: ' +40 744 123 456 ',
              openHours: 'May-Oct 07:00-22:00',
              capacity: 42,
              distanceMeters: 2400,
            ),
            onCall: (p) => calledPhone = p,
            onNavigate: () => navigated = true,
            onCopyCoords: (c) => copiedCoords = c,
            onClose: () => closed = true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cabana Mălăiești'), findsOneWidget);
      expect(find.text('Altitudine 1720 m'), findsOneWidget);
      expect(find.text('la 2,4 km'), findsOneWidget);
      expect(find.text('+40 744 123 456'), findsOneWidget);
      expect(find.text('May-Oct 07:00-22:00'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      expect(find.text('Sună cabana'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('cabin-sheet-call-btn')));
      await tester.pumpAndSettle();
      expect(calledPhone, '+40 744 123 456');

      await tester.tap(find.byKey(const ValueKey('cabin-sheet-navigate-btn')));
      await tester.pumpAndSettle();
      expect(navigated, isTrue);

      await tester.tap(
        find.byKey(const ValueKey('cabin-sheet-copy-coords-btn')),
      );
      await tester.pumpAndSettle();
      expect(copiedCoords, '45.47412, 25.44281');

      await tester.tap(find.byKey(const ValueKey('cabin-sheet-close-btn')));
      await tester.pumpAndSettle();
      expect(closed, isTrue);
    },
  );

  testWidgets('showCabinSheet opens modal sheet and closes cleanly on tap', (
    tester,
  ) async {
    await tester.pumpWidget(
      _wrapSheet(
        child: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              onPressed: () => showCabinSheet(
                context,
                data: const CabinPoiData(
                  name: 'Cabana Curmătura',
                  lat: 45.5458,
                  lon: 25.2528,
                  elevationM: 1470,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('cabin-sheet')), findsOneWidget);
    expect(find.text('Cabana Curmătura'), findsOneWidget);
    expect(find.text('Altitudine 1470 m'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('cabin-sheet-close-btn')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('cabin-sheet')), findsNothing);
  });

  for (final themeMode in const [ThemeMode.light, ThemeMode.dark]) {
    for (final locale in const [Locale('ro'), Locale('en')]) {
      testWidgets(
        'zero overflow at 320x568 @ 1.3x (${themeMode.name}, ${locale.languageCode})',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            _wrapSheet(
              themeMode: themeMode,
              locale: locale,
              textScale: 1.3,
              child: const SingleChildScrollView(
                child: CabinSheet(
                  data: CabinPoiData(
                    name: 'Cabana Turnuri din Masivul Făgăraș Nord',
                    lat: 45.60123,
                    lon: 24.71234,
                    elevationM: 1520,
                    phone: '+40 744 987 654',
                    openHours: 'May-Oct 07:00-22:00 (weekend non-stop)',
                    capacity: 36,
                    distanceMeters: 3750,
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        },
      );
    }
  }
}
