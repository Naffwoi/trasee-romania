import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_cabins_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ro'),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('TrailCabinsCard is hidden when empty', (tester) async {
    await tester.pumpWidget(_wrap(const TrailCabinsCard(cabins: [])));
    await tester.pump();

    expect(find.text('Cabane pe drum'), findsNothing);
    expect(tester.getSize(find.byType(TrailCabinsCard)), Size.zero);
  });

  testWidgets(
    'TrailCabinsCard renders max 3 cabins, open/closed chip only when openNow != null, and call semantics',
    (tester) async {
      String? dialed;
      const cabins = [
        TrailCabin(
          name: 'Cabana Mălăiești',
          lat: 45.47,
          lon: 25.44,
          hoursFromStartMinutes: 150,
          openNow: true,
          phone: '+40 745 111 222',
        ),
        TrailCabin(
          name: 'Cabana Babele',
          lat: 45.40,
          lon: 25.47,
          hoursFromStartMinutes: 60,
          openNow: false,
        ),
        TrailCabin(
          name: 'Refugiul Țigănești',
          lat: 45.46,
          lon: 25.43,
          hoursFromStartMinutes: 210,
          openNow: null,
        ),
        TrailCabin(
          name: 'Cabana A Patra Ignorată',
          lat: 45.45,
          lon: 25.45,
          hoursFromStartMinutes: 300,
        ),
      ];

      await tester.pumpWidget(
        _wrap(
          TrailCabinsCard(
            cabins: cabins,
            onCall: (phone) async {
              dialed = phone;
              return true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Cabane pe drum'), findsOneWidget);
      expect(find.text('Cabana Mălăiești'), findsOneWidget);
      expect(find.text('la 2 h 30 min de la start'), findsOneWidget);
      expect(find.text('Deschisă'), findsOneWidget);

      expect(find.text('Cabana Babele'), findsOneWidget);
      expect(find.text('la 1 h de la start'), findsOneWidget);
      expect(find.text('Închisă'), findsOneWidget);

      expect(find.text('Refugiul Țigănești'), findsOneWidget);
      // Only 2 status chips total (Deschisă + Închisă; null openNow has none)
      expect(find.text('Cabana A Patra Ignorată'), findsNothing);

      final callBtn = find.byTooltip('Sună cabana');
      expect(callBtn, findsOneWidget);
      await tester.tap(callBtn);
      await tester.pumpAndSettle();
      expect(dialed, '+40 745 111 222');
    },
  );
}
