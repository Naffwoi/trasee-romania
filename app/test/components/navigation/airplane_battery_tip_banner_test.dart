import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/airplane_battery_tip_banner.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/theme/theme.dart';

Widget _wrap(ValueNotifier<bool> onlineNotifier) {
  return MaterialApp(
    theme: AppTheme.lightTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ro'),
    home: Scaffold(
      body: ValueListenableBuilder<bool>(
        valueListenable: onlineNotifier,
        builder: (context, isOnline, _) => AirplaneBatteryTipBanner(
          isOnline: isOnline,
          isNavigating: true,
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'triggers only after >= 5 continuous minutes offline, resets on brief reconnect, and dismisses permanently for the session',
    (tester) async {
      final online = ValueNotifier<bool>(false);
      addTearDown(online.dispose);

      await tester.pumpWidget(_wrap(online));
      await tester.pump();

      // Not shown at t = 0 or t = 4m59s.
      expect(
        find.byKey(const ValueKey('airplane-battery-tip-banner')),
        findsNothing,
      );
      await tester.pump(const Duration(minutes: 4));
      expect(
        find.byKey(const ValueKey('airplane-battery-tip-banner')),
        findsNothing,
      );

      // Brief signal recovery at 4m resets the 5-minute continuous window.
      online.value = true;
      await tester.pump();
      online.value = false;
      await tester.pump();

      // 4m30s after going offline again -> still < 5 continuous minutes.
      await tester.pump(const Duration(minutes: 4, seconds: 30));
      expect(
        find.byKey(const ValueKey('airplane-battery-tip-banner')),
        findsNothing,
      );

      // Reaching 5 continuous minutes offline triggers the banner!
      await tester.pump(const Duration(seconds: 31));
      expect(
        find.byKey(const ValueKey('airplane-battery-tip-banner')),
        findsOneWidget,
      );
      expect(
        find.text('Sfat montan: economisește 40% baterie'),
        findsOneWidget,
      );

      // Dismissing with X hides it and never shows it again in this session.
      await tester.tap(find.byKey(const ValueKey('airplane-tip-dismiss-btn')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('airplane-battery-tip-banner')),
        findsNothing,
      );

      // Reconnect and go offline for another 10 minutes -> stays hidden.
      online.value = true;
      await tester.pump();
      online.value = false;
      await tester.pump();
      await tester.pump(const Duration(minutes: 10));
      expect(
        find.byKey(const ValueKey('airplane-battery-tip-banner')),
        findsNothing,
      );
    },
  );
}
