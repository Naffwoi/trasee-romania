import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/climb_companions_screen.dart';
import 'package:hiiko/routes/nearby_friends_screen.dart';
import 'package:hiiko/routes/official_map_screen.dart';
import 'package:hiiko/routes/ski_slopes_screen.dart';
import 'package:hiiko/routes/snow_day_screen.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    theme: ThemeData(extensions: const [OutdoorTokens.light()]),
    locale: const Locale('ro'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    home: child,
  );
}

void main() {
  testWidgets('S04 NearbyFriendsScreen renders radar and privacy toggles', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const NearbyFriendsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Prieteni aproape'), findsOneWidget);
    expect(find.text('3 prieteni pe munte, lângă tine'), findsOneWidget);
    expect(find.text('Arată-mă prietenilor din apropiere'), findsOneWidget);
    expect(find.text('Pornește înregistrarea de pe ceas'), findsOneWidget);
  });

  testWidgets('S08 OfficialMapScreen renders viewer, legend, and caption', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const OfficialMapScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Harta oficială'), findsOneWidget);
    expect(find.text('Bandă roșie'), findsOneWidget);
    expect(find.text('Harta Salvamont Bucegi, ediția 2025'), findsOneWidget);
  });

  testWidgets('S09 ClimbCompanionsScreen renders ranking and Done button', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const ClimbCompanionsScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Cu cine ai urcat'), findsOneWidget);
    expect(find.text('Cum v-ați descurcat'), findsOneWidget);
    expect(find.text('Compară turele'), findsOneWidget);
    expect(find.text('Gata'), findsOneWidget);
  });

  testWidgets('I04 SnowDayScreen renders stats and segments', (tester) async {
    await tester.pumpWidget(_wrap(const SnowDayScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Ziua pe zăpadă'), findsOneWidget);
    expect(find.text('Porțiunile zilei'), findsOneWidget);
    expect(find.text('Salvează ziua'), findsOneWidget);
  });

  testWidgets('I07 SkiSlopesScreen renders legend and slope sheet', (
    tester,
  ) async {
    await tester.pumpWidget(_wrap(const SkiSlopesScreen()));
    await tester.pumpAndSettle();

    expect(find.text('Poiana Brașov'), findsOneWidget);
    expect(find.text('Lupului'), findsOneWidget);
    expect(find.text('Navighează până la start'), findsOneWidget);
  });
}
