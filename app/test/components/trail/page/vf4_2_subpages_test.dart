import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_download_sheet.dart';
import 'package:hiiko/components/trail/page/trail_group_sheet.dart';
import 'package:hiiko/components/trail/photo_collage.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/routes/photo_gallery_screen.dart';
import 'package:hiiko/routes/trail_getting_there_screen.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/timeago_ro.dart';
import 'package:timeago/timeago.dart' as timeago;

Widget _wrap(Widget child) {
  return MaterialApp(
    locale: const Locale('ro'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(
      extensions: [OutdoorTokens.light()],
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  testWidgets('C07 TrailDownloadSheet renders progress and actions', (
    tester,
  ) async {
    var continued = false;
    await tester.pumpWidget(
      _wrap(
        TrailDownloadSheet(
          trailName: 'Valea Cerbului',
          estimatedMb: 38,
          progress: 0.64,
          isDownloading: true,
          onStartOrContinue: () => continued = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Descarcă traseul'), findsOneWidget);
    expect(find.text('Traseul + 2 km în jur · 38 MB'), findsOneWidget);
    expect(find.text('Se descarcă... 64 %'), findsOneWidget);
    expect(find.text('24 din 38 MB'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('offline-sheet-continue-btn')));
    await tester.pump();
    expect(continued, isTrue);
  });

  testWidgets('C09 TrailGroupSheet renders code, QR and members', (
    tester,
  ) async {
    var started = false;
    await tester.pumpWidget(
      _wrap(
        TrailGroupSheet(
          groupCode: 'MUNTE7',
          onStartGroupHike: () => started = true,
          members: const [
            TrailGroupMember(name: 'Andrei', status: 'gata'),
            TrailGroupMember(name: 'Ioana', status: 'conectată'),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Mergi cu grupul'), findsOneWidget);
    expect(find.text('Codul grupului'), findsOneWidget);
    expect(find.text('În grup · 2'), findsOneWidget);
    expect(find.text('Andrei'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('group-sheet-start-btn')));
    await tester.pump();
    expect(started, isTrue);
  });

  test('HiikoRoTimeagoMessages renders proper Romanian diacritics', () {
    registerHiikoRoTimeago();
    final now = DateTime.utc(2026, 11, 28, 9, 41);
    expect(
      timeago.format(
        now.subtract(const Duration(days: 32)),
        clock: now,
        locale: 'ro',
      ),
      'acum o lună',
    );
    expect(
      timeago.format(
        now.subtract(const Duration(days: 7)),
        clock: now,
        locale: 'ro_RO',
      ),
      'acum o săptămână',
    );
    expect(
      timeago.format(
        now.subtract(const Duration(hours: 1)),
        clock: now,
        locale: 'ro',
      ),
      'acum o oră',
    );
  });

  testWidgets('C04 PhotoGalleryScreen opens 2-column grid and viewer on tap', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ro'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(extensions: [OutdoorTokens.light()]),
        home: const PhotoGalleryScreen(
          photos: [
            PhotoSource.network('https://example.com/1.jpg', dateLabel: '24 oct'),
            PhotoSource.network('https://example.com/2.jpg', dateLabel: '22 oct'),
          ],
          initialIndex: 0,
          title: 'Valea Cerbului',
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('gallery-photo-grid')), findsOneWidget);
    expect(find.text('Poze · 2'), findsOneWidget);
    expect(find.text('Recente'), findsOneWidget);
    expect(find.text('24 oct'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('gallery-grid-tile-1')));
    await tester.pumpAndSettle();
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('C05 TrailGettingThereScreen shows back button and parking distance', (
    tester,
  ) async {
    final trail = Trail.empty().copyWith(
      id: 't-c05',
      name: 'Valea Cerbului',
      location: 'Bușteni, Munții Bucegi',
      railStationName: 'Gara Bușteni',
      railStationDistanceM: 1200,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ro'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        theme: ThemeData(extensions: [OutdoorTokens.light()]),
        home: TrailGettingThereScreen(
          trail: trail,
          parking: const TrailParking(
            distanceM: 350,
            fee: 'Parcare cu plată · 15 lei / zi',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byIcon(Icons.arrow_back_rounded), findsOneWidget);
    expect(find.text('Parcare la 350 m de start'), findsOneWidget);
  });
}
