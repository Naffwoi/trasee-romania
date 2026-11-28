import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_right_controls.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';

void main() {
  Future<void> pump(
    WidgetTester tester, {
    required ValueNotifier<double> bearing,
    required bool follow,
    VoidCallback? onCompass,
    VoidCallback? onRecenter,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: Align(
              alignment: Alignment.centerRight,
              child: NavRightControlsColumn(
                showCompass: true,
                showRecenter: true,
                followEnabled: follow,
                compassBearingListenable: bearing,
                myActiveSosListenable: ValueNotifier<SosAlertModel?>(null),
                onCompassPressed: onCompass ?? () {},
                onRecenterPressed: onRecenter ?? () {},
                onSosPressed: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'rotated map keeps the column at 3 buttons (compass merges into centre slot)',
    (tester) async {
      final bearing = ValueNotifier<double>(0);
      addTearDown(bearing.dispose);
      await pump(tester, bearing: bearing, follow: false);
      final northUpHeight = tester
          .getSize(find.byType(NavRightControlsColumn))
          .height;

      bearing.value = 42;
      await tester.pump();
      final rotatedHeight = tester
          .getSize(find.byType(NavRightControlsColumn))
          .height;
      expect(rotatedHeight, northUpHeight);
      expect(find.byKey(const ValueKey('nav-sos-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-3d-btn')), findsOneWidget);
    },
  );

  testWidgets('centre slot resets north when rotated, even while following', (
    tester,
  ) async {
    final bearing = ValueNotifier<double>(42);
    addTearDown(bearing.dispose);
    var compass = 0;
    var recenter = 0;
    await pump(
      tester,
      bearing: bearing,
      follow: true,
      onCompass: () => compass++,
      onRecenter: () => recenter++,
    );
    await tester.tap(find.byKey(const ValueKey('nav-recenter-btn')));
    await tester.pump();
    expect(compass, 1);
    expect(recenter, 0);
  });
}
