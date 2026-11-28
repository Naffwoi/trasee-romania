import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/rescue_coordinates_and_signal_card.dart';
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/i18n/app_localizations.dart';

void main() {
  testWidgets(
    'RescueCoordinatesAndSignalCard renders offline WGS84, DMS, UTM 35T, Plus Code and SMS 113',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: RescueCoordinatesAndSignalCard(
              lat: 45.445833,
              lon: 25.456389,
              elevationM: 2505,
              accuracyM: 6,
              reasonRo: 'Accidentare',
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sos-more-formats-btn')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('sos-more-formats-btn')));
      await tester.pumpAndSettle();

      expect(find.textContaining('35T 379287 E 5033638 N'), findsOneWidget);
      expect(find.textContaining('8GQ7CFW4+8HJ'), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-sms-coords-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('sos-sms-113-btn')), findsOneWidget);
    },
  );

  group('SosTriggerDialog 112-first (P14)', () {
    const urlLauncherChannel = MethodChannel(
      'plugins.flutter.io/url_launcher',
    );
    late List<String> launchedUrls;

    setUp(() {
      launchedUrls = <String>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlLauncherChannel, (call) async {
            if (call.method == 'launch' || call.method == 'launchUrl') {
              final args = call.arguments;
              if (args is Map && args['url'] is String) {
                launchedUrls.add(args['url'] as String);
              }
              return true;
            }
            if (call.method == 'canLaunch') {
              return true;
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(urlLauncherChannel, null);
    });

    Widget localizedApp({required Widget child}) => MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      home: Scaffold(body: child),
    );

    testWidgets(
      'tapping Sună 112 with location dials 112 once AND pops SosTriggerSubmission',
      (tester) async {
        SosTriggerSubmission? result;
        await tester.pumpWidget(
          localizedApp(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  result = await showSosTriggerDialog(
                    ctx,
                    isRo: true,
                    isOnline: true,
                    initialName: 'Ion',
                    userLat: 45.445833,
                    userLon: 25.456389,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        final call112Finder = find.byKey(const ValueKey('sos-call-112-btn'));
        expect(call112Finder, findsOneWidget);
        expect(
          find.descendant(
            of: call112Finder,
            matching: find.text('Sună 112'),
          ),
          findsOneWidget,
        );
        expect(find.text('Ai nevoie de ajutor?'), findsOneWidget);
        expect(
          find.textContaining('112 funcționează și prin rețeaua altui operator.'),
          findsOneWidget,
        );
        expect(tester.getSize(call112Finder).height, greaterThanOrEqualTo(56));

        await tester.ensureVisible(call112Finder);
        await tester.tap(call112Finder);
        await tester.pumpAndSettle();

        expect(launchedUrls, <String>['tel:112']);
        expect(result, isNotNull);
        expect(result!.requesterName, 'Ion');
        expect(find.byType(SosTriggerDialog), findsNothing);
      },
    );

    testWidgets(
      'tapping Sună 112 without location dials 112 once, keeps sheet open, returns no submission',
      (tester) async {
        var resolved = false;
        SosTriggerSubmission? result;
        await tester.pumpWidget(
          localizedApp(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  result = await showSosTriggerDialog(
                    ctx,
                    isRo: true,
                    isOnline: true,
                    userLat: null,
                    userLon: null,
                  );
                  resolved = true;
                },
                child: const Text('open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('sos-call-112-btn')));
        await tester.pumpAndSettle();

        expect(launchedUrls, <String>['tel:112']);
        expect(resolved, isFalse);
        expect(result, isNull);
        expect(find.byType(SosTriggerDialog), findsOneWidget);
      },
    );

    testWidgets(
      'tapping alert-only button pops SosTriggerSubmission and never dials',
      (tester) async {
        SosTriggerSubmission? result;
        await tester.pumpWidget(
          localizedApp(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  result = await showSosTriggerDialog(
                    ctx,
                    isRo: true,
                    isOnline: true,
                    initialName: 'Maria',
                    userLat: 45.445833,
                    userLon: 25.456389,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        final submitFinder = find.byKey(
          const ValueKey('sos-broadcast-submit-btn'),
        );
        expect(
          find.descendant(
            of: submitFinder,
            matching: find.text('Anunță pe cei din apropiere'),
          ),
          findsOneWidget,
        );

        await tester.ensureVisible(submitFinder);
        await tester.tap(submitFinder);
        await tester.pumpAndSettle();

        expect(launchedUrls, isEmpty);
        expect(result, isNotNull);
        expect(result!.requesterName, 'Maria');
        expect(find.byType(SosTriggerDialog), findsNothing);
      },
    );
  });
}
