import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/page/trail_time_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/trail/trail_time_check.dart';

Gpx _dummyGpx() {
  final gpx = Gpx();
  gpx.trks = [
    Trk(
      trksegs: [
        Trkseg(
          trkpts: [
            Wpt(lat: 45.4, lon: 25.5, ele: 900),
            Wpt(lat: 45.45, lon: 25.45, ele: 2000),
          ],
        ),
      ],
    ),
  ];
  return gpx;
}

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
  testWidgets(
    'TrailTimeCard shows ok -> tight -> late states, ticks every minute, and hides after sunset',
    (tester) async {
      DateTime currentNow = DateTime(2026, 11, 20, 10, 0);

      TrailTimeCheck? fakeCheck({
        required Gpx gpx,
        required DateTime now,
        double? displayDurationSec,
      }) {
        final sunset = DateTime(2026, 11, 20, 16, 45);
        if (now.isAfter(sunset)) return null;
        final finish = now.add(const Duration(hours: 4));
        final status = finish.isAfter(sunset)
            ? TrailTimeStatus.late
            : sunset.difference(finish) <= const Duration(minutes: 30)
            ? TrailTimeStatus.tight
            : TrailTimeStatus.ok;
        return TrailTimeCheck(
          arriveTop: now.add(const Duration(hours: 2)),
          finishAt: finish,
          sunset: sunset,
          latestStart: DateTime(2026, 11, 20, 12, 45),
          status: status,
          topLat: 45.45,
          topLon: 25.45,
          topEle: 2000,
        );
      }

      await tester.pumpWidget(
        _wrap(
          TrailTimeCard(
            gpx: _dummyGpx(),
            clock: () => currentNow,
            timeCheckFn: fakeCheck,
          ),
        ),
      );
      await tester.pump();

      // 10:00 -> ok
      expect(find.text('Mai am timp?'), findsOneWidget);
      expect(
        find.text('Dacă pleci acum, ajungi sus la 12:00.'),
        findsOneWidget,
      );
      expect(find.text('apus 16:45 · ai timp'), findsOneWidget);

      // Advance clock to 12:30 (tight: finish 16:30 vs sunset 16:45) and tick 1 minute
      currentNow = DateTime(2026, 11, 20, 12, 30);
      await tester.pump(const Duration(minutes: 1));
      expect(
        find.text('Dacă pleci acum, ajungi sus la 14:30.'),
        findsOneWidget,
      );
      expect(find.text('apus 16:45 · grăbește-te'), findsOneWidget);

      // Advance clock to 13:30 (late: finish 17:30 > sunset 16:45) and tick 1 minute
      currentNow = DateTime(2026, 11, 20, 13, 30);
      await tester.pump(const Duration(minutes: 1));
      expect(
        find.text('Nu ajungi înapoi pe lumină. Pleacă până la 12:45.'),
        findsOneWidget,
      );

      // Advance clock past sunset (17:00) -> hidden
      currentNow = DateTime(2026, 11, 20, 17, 0);
      await tester.pump(const Duration(minutes: 1));
      expect(find.text('Mai am timp?'), findsNothing);
    },
  );
}
