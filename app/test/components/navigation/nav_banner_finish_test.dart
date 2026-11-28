import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';

Widget _host({
  required bool hasSavableTrack,
  required bool savingTrack,
  required VoidCallback onSaveRecordedTrack,
  required VoidCallback onLeaveNavigation,
}) {
  return ProviderScope(
    child: MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(
        body: NavBanner(
          maneuvers: const [],
          currentIndex: 0,
          isArrived: true,
          unit: 'km',
          isRo: true,
          farPreviewDistanceListenable: ValueNotifier<double?>(null),
          offTrailListenable: ValueNotifier<OffTrailRerouteResult?>(null),
          headingListenable: ValueNotifier<double?>(null),
          fallbackHeading: null,
          hasSavableTrack: hasSavableTrack,
          savingTrack: savingTrack,
          onSaveRecordedTrack: onSaveRecordedTrack,
          onLeaveNavigation: onLeaveNavigation,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'arrived with savable track shows Termină tura button and calls onSaveRecordedTrack',
    (tester) async {
      var saveCalls = 0;
      var leaveCalls = 0;

      await tester.pumpWidget(
        _host(
          hasSavableTrack: true,
          savingTrack: false,
          onSaveRecordedTrack: () => saveCalls++,
          onLeaveNavigation: () => leaveCalls++,
        ),
      );
      await tester.pumpAndSettle();

      final btnFinder = find.byKey(const ValueKey('nav-finish-btn'));
      expect(btnFinder, findsOneWidget);
      expect(tester.widget<Widget>(btnFinder), isA<FilledButton>());
      expect(
        find.descendant(of: btnFinder, matching: find.text('Termină tura')),
        findsOneWidget,
      );

      await tester.tap(btnFinder);
      await tester.pump();

      expect(saveCalls, 1);
      expect(leaveCalls, 0);
    },
  );

  testWidgets(
    'arrived without savable track still shows Termină tura button and calls onLeaveNavigation',
    (tester) async {
      var saveCalls = 0;
      var leaveCalls = 0;

      await tester.pumpWidget(
        _host(
          hasSavableTrack: false,
          savingTrack: false,
          onSaveRecordedTrack: () => saveCalls++,
          onLeaveNavigation: () => leaveCalls++,
        ),
      );
      await tester.pumpAndSettle();

      final btnFinder = find.byKey(const ValueKey('nav-finish-btn'));
      expect(btnFinder, findsOneWidget);
      expect(tester.widget<Widget>(btnFinder), isA<FilledButton>());
      expect(
        find.descendant(of: btnFinder, matching: find.text('Termină tura')),
        findsOneWidget,
      );

      await tester.tap(btnFinder);
      await tester.pump();

      expect(saveCalls, 0);
      expect(leaveCalls, 1);
    },
  );

  testWidgets(
    'arrived while savingTrack is true disables button and shows progress indicator',
    (tester) async {
      var saveCalls = 0;
      var leaveCalls = 0;

      await tester.pumpWidget(
        _host(
          hasSavableTrack: true,
          savingTrack: true,
          onSaveRecordedTrack: () => saveCalls++,
          onLeaveNavigation: () => leaveCalls++,
        ),
      );
      await tester.pump();

      final btnFinder = find.byKey(const ValueKey('nav-finish-btn'));
      expect(btnFinder, findsOneWidget);
      final button = tester.widget<FilledButton>(btnFinder);
      expect(button.onPressed, isNull);
      expect(
        find.descendant(
          of: btnFinder,
          matching: find.byType(CircularProgressIndicator),
        ),
        findsOneWidget,
      );

      await tester.tap(btnFinder, warnIfMissed: false);
      await tester.pump();

      expect(saveCalls, 0);
      expect(leaveCalls, 0);
    },
  );
}
