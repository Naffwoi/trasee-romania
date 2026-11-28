import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/foreground_position_stream_provider.dart';

Widget _localizedApp({required Locale locale, required Widget child}) =>
    MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(body: child),
    );

void main() {
  testWidgets(
    'SosTriggerDialog opens with null coordinates: 112/Salvamont enabled, locating text shown, broadcast disabled (EN)',
    (tester) async {
      await tester.pumpWidget(
        _localizedApp(
          locale: const Locale('en'),
          child: const SosTriggerDialog(
            isRo: false,
            userLat: null,
            userLon: null,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(SosTriggerDialog), findsOneWidget);

      final call112Finder = find.byKey(const ValueKey('sos-call-112-btn'));
      expect(call112Finder, findsOneWidget);
      final call112Btn = tester.widget<ButtonStyleButton>(call112Finder);
      expect(call112Btn.onPressed, isNotNull);

      final callSalvamontFinder = find.byKey(
        const ValueKey('sos-call-salvamont-btn'),
      );
      expect(callSalvamontFinder, findsOneWidget);
      final callSalvamontBtn = tester.widget<ButtonStyleButton>(
        callSalvamontFinder,
      );
      expect(callSalvamontBtn.onPressed, isNotNull);

      expect(
        find.byKey(const ValueKey('rescue-coordinates-card')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('rescue-coordinates-card')),
          matching: find.text('Finding your location…'),
        ),
        findsOneWidget,
      );

      final submitFinder = find.byKey(
        const ValueKey('sos-broadcast-submit-btn'),
      );
      expect(submitFinder, findsOneWidget);
      final submitBtn = tester.widget<ButtonStyleButton>(submitFinder);
      expect(submitBtn.onPressed, isNotNull);
      expect(
        find.descendant(
          of: submitFinder,
          matching: find.text('Alert people nearby'),
        ),
        findsOneWidget,
      );

      expect(find.byKey(const ValueKey('sos-gsm-viewshed-btn')), findsNothing);
      expect(
        find.byKey(const ValueKey('sos-route-to-salvamont-btn')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'showSosTriggerDialog opens modal sheet with null coordinates in Romanian',
    (tester) async {
      await tester.pumpWidget(
        _localizedApp(
          locale: const Locale('ro'),
          child: Builder(
            builder: (ctx) => TextButton(
              onPressed: () => showSosTriggerDialog(
                ctx,
                isRo: true,
                userLat: null,
                userLon: null,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(SosTriggerDialog), findsOneWidget);

      final call112Finder = find.byKey(const ValueKey('sos-call-112-btn'));
      expect(call112Finder, findsOneWidget);
      expect(
        tester.widget<ButtonStyleButton>(call112Finder).onPressed,
        isNotNull,
      );

      expect(find.text('Se caută locația…'), findsAtLeastNWidgets(1));

      final submitFinder = find.byKey(
        const ValueKey('sos-broadcast-submit-btn'),
      );
      expect(submitFinder, findsOneWidget);
      expect(
        tester.widget<ButtonStyleButton>(submitFinder).onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'SosTriggerDialog marks last-known fallback position as approximate and allows broadcast',
    (tester) async {
      await tester.pumpWidget(
        _localizedApp(
          locale: const Locale('en'),
          child: const SosTriggerDialog(
            isRo: false,
            userLat: 45.445833,
            userLon: 25.456389,
            isApproximateLocation: true,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('sos-approximate-location-note')),
        findsOneWidget,
      );
      expect(find.text('Last known location (approximate)'), findsOneWidget);
      expect(
        tester
            .widget<ButtonStyleButton>(
              find.byKey(const ValueKey('sos-broadcast-submit-btn')),
            )
            .onPressed,
        isNotNull,
      );
    },
  );

  testWidgets(
    'SosTriggerDialog enables broadcast when live GPS fix arrives while open',
    (tester) async {
      final livePos = ValueNotifier<LocationMarkerPosition?>(null);
      addTearDown(livePos.dispose);

      await tester.pumpWidget(
        _localizedApp(
          locale: const Locale('en'),
          child: SosTriggerDialog(
            isRo: false,
            userLat: null,
            userLon: null,
            livePositionListenable: livePos,
          ),
        ),
      );
      await tester.pumpAndSettle();

      final submitFinder = find.byKey(
        const ValueKey('sos-broadcast-submit-btn'),
      );
      expect(
        tester.widget<ButtonStyleButton>(submitFinder).onPressed,
        isNotNull,
      );
      expect(find.text('Finding your location…'), findsOneWidget);

      livePos.value = const LocationMarkerPosition(
        latitude: 45.445833,
        longitude: 25.456389,
        accuracy: 8.0,
      );
      await tester.pumpAndSettle();

      expect(
        tester.widget<ButtonStyleButton>(submitFinder).onPressed,
        isNotNull,
      );
      expect(find.text('Finding your location…'), findsNothing);
      expect(
        find.byKey(const ValueKey('rescue-copy-coords-btn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('sos-more-formats-btn')),
        findsOneWidget,
      );
    },
  );
}
