import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/packing_list_screen.dart';

Widget _wrap(Widget child, {Locale locale = const Locale('ro'), ThemeMode themeMode = ThemeMode.light}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    theme: ThemeData.light(useMaterial3: true),
    darkTheme: ThemeData.dark(useMaterial3: true),
    themeMode: themeMode,
    home: child,
  );
}

void main() {
  testWidgets('renders chips, updates items on selection, toggles checkboxes, dials Salvamont', (tester) async {
    var dialed = false;
    await tester.pumpWidget(
      _wrap(
        PackingListScreen(
          initialSeason: 'summer',
          initialDuration: 'hours',
          initialAltitude: 'low',
          onDialSalvamont: () async {
            dialed = true;
            return true;
          },
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Ce iau cu mine'), findsOneWidget);
    expect(find.text('Colțari sau grămpeți'), findsNothing);
    expect(find.text('Sac de dormit'), findsNothing);

    // Switch season to winter -> crampons appear.
    await tester.tap(find.text('Iarnă'));
    await tester.pumpAndSettle();
    expect(find.text('Colțari sau grămpeți'), findsOneWidget);

    // Switch duration to multi-day -> sleeping bag appears.
    await tester.tap(find.text('Mai multe zile'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Sac de dormit'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Sac de dormit'), findsOneWidget);

    // Toggle a checkbox in-memory.
    final waterCheckbox = find.widgetWithText(CheckboxListTile, 'Apă (cel puțin 1,5 l)');
    await tester.scrollUntilVisible(
      waterCheckbox,
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(tester.widget<CheckboxListTile>(waterCheckbox).value, isFalse);
    await tester.tap(waterCheckbox);
    await tester.pumpAndSettle();
    expect(tester.widget<CheckboxListTile>(waterCheckbox).value, isTrue);

    // Tap Salvamont footer -> calls dialer.
    final footer = find.text('Salvamont 0725 826 668');
    await tester.scrollUntilVisible(
      footer,
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(footer);
    await tester.pumpAndSettle();
    expect(dialed, isTrue);
  });

  testWidgets('renders overflow-free in light and dark themes', (tester) async {
    for (final mode in [ThemeMode.light, ThemeMode.dark]) {
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _wrap(
          const PackingListScreen(
            initialSeason: 'winter',
            initialDuration: 'days',
            initialAltitude: 'high',
          ),
          themeMode: mode,
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
  });
}
