import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_exit_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';

Widget _host(void Function(BuildContext) onPressed) => MaterialApp(
  localizationsDelegates: AppLocalizations.localizationsDelegates,
  supportedLocales: AppLocalizations.supportedLocales,
  locale: const Locale('ro'),
  home: Builder(
    builder: (ctx) => TextButton(
      onPressed: () => onPressed(ctx),
      child: const Text('open'),
    ),
  ),
);

void main() {
  testWidgets('with a track: primary Da am terminat, Continue and guarded discard', (
    tester,
  ) async {
    NavExitChoice? choice;
    await tester.pumpWidget(
      _host((ctx) async {
        choice = await showNavExitSheet(
          ctx,
          canSave: true,
          trailName: 'Bușteni – Vârful Omu',
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Ai terminat tura?'), findsOneWidget);
    expect(find.text('Bușteni – Vârful Omu'), findsOneWidget);
    final saveBtn = find.byKey(const ValueKey('nav-exit-save'));
    expect(
      find.descendant(of: saveBtn, matching: find.text('Da, am terminat')),
      findsOneWidget,
    );
    expect(find.text('Ieși din navigare'), findsNothing);
    await tester.tap(saveBtn);
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.saveTrack);
  });

  testWidgets('0 m / under-100m track NEVER discards silently: requires explicit confirm', (
    tester,
  ) async {
    NavExitChoice? choice;
    await tester.pumpWidget(
      _host((ctx) async {
        choice = await showNavExitSheet(ctx, canSave: false, summary: '');
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Ai terminat tura?'), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-exit-save')), findsNothing);
    expect(find.text('Ieși din navigare'), findsNothing);
    expect(find.text('Renunț la tură'), findsOneWidget);
    expect(find.text('Continuă'), findsOneWidget);

    // First tap on Renunț la tură enters confirm step instead of exiting silently.
    await tester.tap(find.byKey(const ValueKey('nav-exit-discard')));
    await tester.pumpAndSettle();
    expect(choice, isNull);
    expect(find.text('Renunți la tură?'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('nav-exit-discard-confirm')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('nav-exit-discard-cancel')),
      findsOneWidget,
    );

    // Back returns to initial exit confirmation without discarding.
    await tester.tap(find.byKey(const ValueKey('nav-exit-discard-cancel')));
    await tester.pumpAndSettle();
    expect(choice, isNull);
    expect(find.text('Ai terminat tura?'), findsOneWidget);

    // Explicit second tap on Da, renunț confirms discard.
    await tester.tap(find.byKey(const ValueKey('nav-exit-discard')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-exit-discard-confirm')));
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.exit);
  });

  testWidgets('continue returns cont', (tester) async {
    NavExitChoice? choice;
    await tester.pumpWidget(
      _host((ctx) async {
        choice = await showNavExitSheet(ctx, canSave: true, summary: '');
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-exit-continue')));
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.cont);
  });

  testWidgets('with stats != null: shows formatted 3 stat tiles in mint card', (
    tester,
  ) async {
    NavExitChoice? choice;
    await tester.pumpWidget(
      _host((ctx) async {
        choice = await showNavExitSheet(
          ctx,
          canSave: true,
          summary: 'legacy summary',
          stats: const NavExitStats(
            distanceM: 8400,
            duration: Duration(hours: 2, minutes: 15),
            elevationGainM: 520,
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('Ai terminat tura?'), findsOneWidget);
    expect(find.text('distanță'), findsOneWidget);
    expect(find.text('timp'), findsOneWidget);
    expect(find.text('urcare'), findsOneWidget);
    expect(find.text('8,4 km'), findsOneWidget);
    expect(find.text('2 h 15'), findsOneWidget);
    expect(find.text('↑ 520 m'), findsOneWidget);
    expect(find.text('legacy summary'), findsNothing);

    expect(find.byKey(const ValueKey('nav-exit-save')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-exit-discard')), findsOneWidget);
    expect(find.byKey(const ValueKey('nav-exit-continue')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('nav-exit-save')));
    await tester.pumpAndSettle();
    expect(choice, NavExitChoice.saveTrack);
  });

  testWidgets(
    'optional activityLabel renders pill and fits 320x568@1.3x with >=48dp buttons',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      var activityTapped = 0;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(1.3),
          ),
          child: _host((ctx) async {
            await showNavExitSheet(
              ctx,
              canSave: true,
              activityLabel: 'Drumeție',
              onActivityTap: () => activityTapped++,
              stats: const NavExitStats(
                distanceM: 5400,
                duration: Duration(hours: 1, minutes: 32),
                elevationGainM: 380,
              ),
            );
          }),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('nav-exit-activity-pill')),
        findsOneWidget,
      );
      expect(find.text('Drumeție'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('nav-exit-activity-pill')));
      expect(activityTapped, 1);
      expect(
        tester.getSize(find.byKey(const ValueKey('nav-exit-save'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('nav-exit-discard'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('nav-exit-continue'))).height,
        greaterThanOrEqualTo(48),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('sub-minute exit duration uses 0:SS format without leading zero', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host((ctx) async {
        await showNavExitSheet(
          ctx,
          canSave: false,
          stats: const NavExitStats(
            distanceM: 42,
            duration: Duration(seconds: 12),
            elevationGainM: 0,
          ),
        );
      }),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.textContaining('0:12'), findsOneWidget);
    expect(find.textContaining('00:12'), findsNothing);
  });
}
