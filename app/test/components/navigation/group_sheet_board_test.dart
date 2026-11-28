import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  Widget wrapSheet(
    LiveGroupSheet sheet, {
    Locale locale = const Locale('ro'),
  }) {
    return MaterialApp(
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      home: Scaffold(
        body: SingleChildScrollView(child: sheet),
      ),
    );
  }

  group('LiveGroupSheet Grup board (DD-3.13)', () {
    testWidgets(
      'no group: shows Creează grup in dark card, no auto-create, no TabBar, plan link at bottom',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);
        var createCalls = 0;

        await tester.pumpWidget(
          wrapSheet(
            LiveGroupSheet(
              sessionListenable: sessionNotifier,
              initialDisplayName: 'Grigore',
              onCreateGroup: (_) async {
                createCalls++;
                return null;
              },
              onJoinGroup: (_, _) async => null,
              onLeaveGroup: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(createCalls, 0);
        expect(sessionNotifier.value, isNull);
        expect(find.byKey(const ValueKey('group-tab-live')), findsNothing);
        expect(find.byKey(const ValueKey('group-tab-plan')), findsNothing);

        expect(find.text('Creează grup'), findsOneWidget);
        expect(find.text('Ai primit un cod?'), findsOneWidget);
        expect(
          find.text(
            'Funcționează și fără semnal, prin Bluetooth, cât timp sunteți la câteva sute de metri unii de alții.',
          ),
          findsOneWidget,
        );
        expect(find.byKey(const ValueKey('group-plan-link')), findsOneWidget);
        expect(find.text('Programează o tură'), findsOneWidget);
        expect(find.byKey(const ValueKey('group-leave-btn')), findsNothing);
      },
    );

    testWidgets(
      'active group: shows formatted 4+4 code, share payload, QR toggle, colored member notes, and leave link',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm-self',
            members: [
              GroupMemberModel(
                memberId: 'm-self',
                displayName: 'Grigore',
                colorHex: '#1F5A4E',
                lat: 45.40,
                lon: 25.46,
                alongTrackM: 2000,
                isSelf: true,
              ),
              GroupMemberModel(
                memberId: 'm-near',
                displayName: 'Maria Ionescu',
                colorHex: '#15803D',
                lat: 45.4001,
                lon: 25.46,
                alongTrackM: 2020,
              ),
              GroupMemberModel(
                memberId: 'm-ahead',
                displayName: 'Vlad Pop',
                colorHex: '#0369A1',
                lat: 45.404,
                lon: 25.46,
                alongTrackM: 2450,
              ),
              GroupMemberModel(
                memberId: 'm-behind',
                displayName: 'Elena Rus',
                colorHex: '#A63A14',
                lat: 45.39,
                lon: 25.46,
                alongTrackM: 800,
              ),
              GroupMemberModel(
                memberId: 'm-off',
                displayName: 'Dan Barbu',
                colorHex: '#7C3AED',
                lat: 45.402,
                lon: 25.47,
                alongTrackM: 1950,
                offTrail: true,
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        String? sharedText;
        var leftCalled = false;

        await tester.pumpWidget(
          wrapSheet(
            LiveGroupSheet(
              sessionListenable: sessionNotifier,
              userAlongTrackM: 2000,
              onCreateGroup: (_) async => sessionNotifier.value,
              onJoinGroup: (_, _) async => sessionNotifier.value,
              onLeaveGroup: () async {
                leftCalled = true;
                sessionNotifier.value = null;
              },
              onShareText: (text) async => sharedText = text,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Codul grupului tău'), findsOneWidget);
        expect(find.text('K7P4 2X9M'), findsOneWidget);
        expect(find.text('Trimite codul'), findsOneWidget);

        // Share button uses localized group_code_share.
        await tester.tap(find.byKey(const ValueKey('group-share-code-btn')));
        await tester.pumpAndSettle();
        expect(sharedText, contains('K7P4 2X9M'));

        // QR is hidden by default and toggles on icon tap.
        expect(find.byKey(const ValueKey('group-qr-invite')), findsNothing);
        await tester.tap(find.byKey(const ValueKey('group-qr-toggle-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('group-qr-invite')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('group-qr-toggle-btn')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('group-qr-invite')), findsNothing);

        // Member section title and localized status notes.
        expect(find.text('În grup (5)'), findsOneWidget);
        expect(find.text('MI'), findsOneWidget);

        final withYouText = tester.widget<Text>(
          find.textContaining('cu tine · 20 m'),
        );
        expect(withYouText.style?.color, const Color(0xFF15803D));

        expect(find.textContaining('în față · 450 m'), findsOneWidget);

        final behindText = tester.widget<Text>(
          find.textContaining('rămas în urmă · 1,2 km'),
        );
        expect(behindText.style?.color, const Color(0xFFDC2626));

        final offTrailText = tester.widget<Text>(
          find.textContaining('a ieșit de pe traseu'),
        );
        expect(offTrailText.style?.color, const Color(0xFFDC2626));

        // Leave link works.
        await tester.ensureVisible(find.byKey(const ValueKey('group-leave-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('group-leave-btn')));
        await tester.pumpAndSettle();
        expect(leftCalled, isTrue);
      },
    );

    testWidgets(
      'join input accepts lowercase with spaces ("k7p4 2x9m") and normalizes to K7P42X9M',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);
        String? joinedCode;

        await tester.pumpWidget(
          wrapSheet(
            LiveGroupSheet(
              sessionListenable: sessionNotifier,
              initialDisplayName: 'Grigore',
              onCreateGroup: (_) async => null,
              onJoinGroup: (code, _) async {
                joinedCode = code;
                final session = GroupSessionModel(
                  code: code,
                  selfMemberId: 'm1',
                  members: const [],
                );
                sessionNotifier.value = session;
                return session;
              },
              onLeaveGroup: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(
          find.byKey(const ValueKey('group-code-input')),
          'k7p4 2x9m',
        );
        await tester.tap(find.byKey(const ValueKey('group-join-btn')));
        await tester.pumpAndSettle();

        expect(joinedCode, 'K7P42X9M');
        expect(find.text('K7P4 2X9M'), findsOneWidget);
      },
    );

    testWidgets(
      'Plan link opens localized plan sub-page and back returns to main view',
      (tester) async {
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);

        await tester.pumpWidget(
          wrapSheet(
            LiveGroupSheet(
              sessionListenable: sessionNotifier,
              initialTrailName: 'Masivul Piatra Mare',
              isRo: false,
              onCreateGroup: (_) async => null,
              onJoinGroup: (_, _) async => null,
              onLeaveGroup: () async {},
            ),
            locale: const Locale('en'),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Create group'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('group-plan-link')));
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('group-plan-share-btn')), findsOneWidget);
        expect(find.text('Send invite'), findsOneWidget);
        expect(find.text('Masivul Piatra Mare'), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('group-plan-back-btn')));
        await tester.pumpAndSettle();

        expect(find.text('Create group'), findsOneWidget);
      },
    );

    testWidgets(
      'RD5-4 E5+E6: renders fresh eta_to_me with tabular digits, hides stale ETA, and shows honest 3-bullet live-share explainer',
      (tester) async {
        final now = DateTime.utc(2026, 11, 26, 12, 0, 0);
        final ro = lookupAppLocalizations(const Locale('ro'));
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm-self',
            watchActive: true,
            members: [
              GroupMemberModel(
                memberId: 'm-self',
                displayName: 'Grigore',
                colorHex: '#1F5A4E',
                lat: 45.41,
                lon: 25.46,
                ele: 1500,
                isSelf: true,
                updatedAt: now,
              ),
              GroupMemberModel(
                memberId: 'm-fresh',
                displayName: 'Ana',
                colorHex: '#15803D',
                lat: 45.40,
                lon: 25.46,
                ele: 1200,
                updatedAt: now.subtract(const Duration(seconds: 45)),
              ),
              GroupMemberModel(
                memberId: 'm-stale',
                displayName: 'Radu',
                colorHex: '#0369A1',
                lat: 45.40,
                lon: 25.46,
                ele: 1200,
                updatedAt: now.subtract(const Duration(minutes: 4)),
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        await tester.pumpWidget(
          wrapSheet(
            LiveGroupSheet(
              sessionListenable: sessionNotifier,
              clock: () => now,
              onCreateGroup: (_) async => null,
              onJoinGroup: (_, _) async => null,
              onLeaveGroup: () async {},
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Fresh peer: ~1.11 km + 300 m climb -> 45 min.
        final etaFinder = find.byKey(const ValueKey('group-member-eta-m-fresh'));
        expect(etaFinder, findsOneWidget);
        final etaText = tester.widget<Text>(etaFinder);
        expect(etaText.data, ro.group_member_eta_to_me(45));
        expect(
          etaText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Stale peer (> 2 min) and self have no ETA label.
        expect(find.byKey(const ValueKey('group-member-eta-m-stale')), findsNothing);
        expect(find.byKey(const ValueKey('group-member-eta-m-self')), findsNothing);

        // Honest 3-bullet live-location explainer card with zero battery/signal claims.
        expect(
          find.byKey(const ValueKey('group-live-share-explainer')),
          findsOneWidget,
        );
        expect(find.text(ro.group_live_share_title), findsOneWidget);
        expect(find.text(ro.group_live_share_item_where), findsOneWidget);
        expect(find.text(ro.group_live_share_item_eta), findsOneWidget);
        expect(find.text(ro.group_live_share_item_stop), findsOneWidget);

        // Every IconButton has a non-empty tooltip.
        for (final element in find.byType(IconButton).evaluate()) {
          final button = element.widget as IconButton;
          expect(button.tooltip, isNotNull);
          expect(button.tooltip, isNotEmpty);
        }
      },
    );

    testWidgets(
      'RD5-4: zero RenderFlex overflow at 320x568@1.3x, 375x667, and 430x932',
      (tester) async {
        final now = DateTime.utc(2026, 11, 26, 12, 0, 0);
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm-self',
            watchActive: true,
            members: [
              GroupMemberModel(
                memberId: 'm-self',
                displayName: 'Grigore',
                colorHex: '#1F5A4E',
                lat: 45.41,
                lon: 25.46,
                isSelf: true,
                updatedAt: now,
              ),
              GroupMemberModel(
                memberId: 'm-fresh',
                displayName: 'Ana Maria Popescu',
                colorHex: '#15803D',
                lat: 45.40,
                lon: 25.46,
                viaBluetooth: true,
                updatedAt: now.subtract(const Duration(seconds: 30)),
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        final sizes = <({Size size, double scale, ThemeData theme})>[
          (size: const Size(320, 568), scale: 1.3, theme: AppTheme.lightTheme),
          (size: const Size(375, 667), scale: 1.0, theme: AppTheme.darkTheme),
          (size: const Size(430, 932), scale: 1.0, theme: AppTheme.sunTheme),
        ];

        for (final entry in sizes) {
          tester.view.physicalSize = entry.size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final errors = <FlutterErrorDetails>[];
          final prevOnError = FlutterError.onError;
          FlutterError.onError = errors.add;
          addTearDown(() => FlutterError.onError = prevOnError);

          await tester.pumpWidget(
            MaterialApp(
              theme: entry.theme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              builder: (context, inner) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(entry.scale),
                ),
                child: inner!,
              ),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: LiveGroupSheet(
                    sessionListenable: sessionNotifier,
                    clock: () => now,
                    onCreateGroup: (_) async => null,
                    onJoinGroup: (_, _) async => null,
                    onLeaveGroup: () async {},
                    onFocusMember: (_) {},
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          FlutterError.onError = prevOnError;
          expect(
            errors,
            isEmpty,
            reason: 'Overflow at ${entry.size} @ ${entry.scale}x',
          );
        }
      },
    );
  });
}
