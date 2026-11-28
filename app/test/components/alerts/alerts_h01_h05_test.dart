import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/alerts/h01_alert_ahead_card.dart';
import 'package:hiiko/components/alerts/h02_report_sheet_card.dart';
import 'package:hiiko/components/alerts/h03_map_alert_card.dart';
import 'package:hiiko/components/alerts/h04_now_on_trail_card.dart';
import 'package:hiiko/components/alerts/h05_ridge_wind_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/routes/alerts_preview_screen.dart';

Widget _wrap(Widget child) {
  return MaterialApp(
    locale: const Locale('ro'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  testWidgets('H01AlertAheadCard renders title, note, advice, and vote buttons',
      (tester) async {
    var stillThereTapped = false;
    await tester.pumpWidget(
      _wrap(
        H01AlertAheadCard(
          title: 'Urs în față',
          meta: 'la 400 m · acum 25 min',
          note: 'Pe potecă',
          advice: 'Nu fugi.',
          onStillThere: () => stillThereTapped = true,
        ),
      ),
    );

    expect(find.text('Urs în față'), findsOneWidget);
    expect(find.text('„Pe potecă”'), findsOneWidget);
    expect(find.text('Nu fugi.'), findsOneWidget);
    expect(find.text('Încă e acolo'), findsOneWidget);
    expect(find.text('Nu mai e'), findsOneWidget);

    await tester.tap(find.text('Încă e acolo'));
    expect(stillThereTapped, isTrue);
  });

  testWidgets('H01AlertAheadCard shows thanks state when voted', (tester) async {
    await tester.pumpWidget(
      _wrap(
        const H01AlertAheadCard(
          title: 'Urs în față',
          meta: 'la 400 m',
          advice: 'Nu fugi.',
          voted: true,
          helpedCount: 3,
        ),
      ),
    );

    expect(
      find.text('Mulțumim! Ai ajutat 3 drumeți din spate.'),
      findsOneWidget,
    );
  });

  testWidgets('H02ReportSheetCard renders 3x3 grid and submit button',
      (tester) async {
    String? selected;
    await tester.pumpWidget(
      _wrap(
        H02ReportSheetCard(
          options: const [
            H02ReportOption(
              id: 'bear',
              label: 'Urs',
              ttlLabel: '3 h',
              icon: Icons.pets,
              isHazard: true,
            ),
            H02ReportOption(
              id: 'spring',
              label: 'Izvor',
              ttlLabel: 'Rămâne',
              icon: Icons.water_drop_outlined,
              isHazard: false,
            ),
          ],
          selectedId: 'bear',
          onSelect: (id) => selected = id,
          onSubmit: () {},
        ),
      ),
    );

    expect(find.text('Ce ai văzut?'), findsOneWidget);
    expect(find.text('Trimite'), findsOneWidget);
    await tester.tap(find.text('Izvor'));
    expect(selected, 'spring');
  });

  testWidgets('H03MapAlertCard renders trail, alerts pill, and hikers row',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        const H03MapAlertCard(
          title: 'Bușteni – Vf. Omu',
          meta: '★ 4,8 · Greu · 12,4 km · 6 h 10',
          alertCount: 2,
          hikersCount: 12,
        ),
      ),
    );

    expect(find.text('Bușteni – Vf. Omu'), findsOneWidget);
    expect(find.text('2 alerte pe traseu'), findsOneWidget);
    expect(find.text('12 drumeți pe traseu acum'), findsOneWidget);
    expect(find.text('ultimele 30 min'), findsOneWidget);
  });

  testWidgets('H04NowOnTrailCard renders count, chart, and report button',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        H04NowOnTrailCard(
          hikersCount: 12,
          hourlyCounts: const [2, 4, 7, 11, 14, 12],
          currentHourIndex: 4,
          onReportTap: () {},
        ),
      ),
    );

    expect(find.text('12'), findsOneWidget);
    expect(find.text('Când e aglomerat'), findsOneWidget);
    expect(find.text('Raportează ceva'), findsOneWidget);
  });

  testWidgets('H05RidgeWindCard and H05FreezingTrailChip render canvas copy',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        const Column(
          children: [
            H05FreezingTrailChip(),
            H05RidgeWindCard(gustKmh: 65, peakHour: 14, minutesToRidge: 40),
          ],
        ),
      ),
    );

    expect(find.text('Îngheț pe traseu · ia colțari'), findsOneWidget);
    expect(
      find.text('Rafale de 65 km/h după ora 14. Ești la 40 min de creastă.'),
      findsOneWidget,
    );
    expect(find.text('Ocolește creasta'), findsOneWidget);
    expect(find.text('Am înțeles'), findsOneWidget);
  });

  testWidgets('AlertsPreviewScreen renders all 5 cards in debug mode',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ro'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const AlertsPreviewScreen(),
      ),
    );

    expect(find.text('Previzualizare alerte H01–H05'), findsOneWidget);
    expect(find.text('Urs în față'), findsOneWidget);
  });
}
