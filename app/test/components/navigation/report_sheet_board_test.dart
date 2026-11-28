import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/waze_report_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';

Widget _wrapHost({
  required ValueChanged<WazeReportSubmission?> onResult,
  Locale locale = const Locale('ro'),
}) {
  return MaterialApp(
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(
      body: Builder(
        builder: (ctx) => Center(
          child: ElevatedButton(
            key: const ValueKey('open-report-sheet'),
            onPressed: () async {
              final res = await showWazeReportSheet(
                ctx,
                isRo: locale.languageCode == 'ro',
              );
              onResult(res);
            },
            child: const Text('Open'),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'WazeReportSheet shows 3x3 grid with snow, nothing preselected, disabled send until tap',
    (tester) async {
      WazeReportSubmission? submission;
      await tester.pumpWidget(_wrapHost(onResult: (r) => submission = r));
      await tester.tap(find.byKey(const ValueKey('open-report-sheet')));
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(l10n.report_title), findsOneWidget);
      expect(find.text(l10n.report_subtitle), findsOneWidget);
      expect(find.text(l10n.report_hold_hint), findsOneWidget);
      expect(find.byKey(const ValueKey('waze-photo-camera-btn')), findsOneWidget);
      expect(find.byKey(const ValueKey('waze-photo-gallery-btn')), findsOneWidget);

      for (final cat in TrailReportCategory.values) {
        expect(find.byKey(ValueKey('waze-cat-${cat.apiValue}')), findsOneWidget);
      }
      expect(find.byKey(const ValueKey('waze-cat-snow')), findsOneWidget);

      // Nothing preselected: primary button shows pick-first label and is disabled.
      expect(find.text(l10n.report_pick_first), findsOneWidget);
      final submitFinder = find.byKey(const ValueKey('waze-report-submit-btn'));
      expect(submitFinder, findsOneWidget);
      expect(tester.widget<FilledButton>(submitFinder).onPressed, isNull);

      // Tapping a tile selects it without closing the sheet.
      await tester.tap(find.byKey(const ValueKey('waze-cat-bear')));
      await tester.pumpAndSettle();

      expect(submission, isNull);
      expect(find.text(l10n.report_send(l10n.report_kind_bear)), findsOneWidget);
      expect(tester.widget<FilledButton>(submitFinder).onPressed, isNotNull);

      // Semantics selected is set on the chosen tile.
      final bearSemantics = tester.getSemantics(
        find.byKey(const ValueKey('waze-cat-bear')),
      );
      expect(bearSemantics.flagsCollection.isSelected, Tristate.isTrue);

      // Enter optional note and submit via CTA.
      await tester.enterText(find.byType(TextField), 'Urme lângă râu');
      await tester.tap(submitFinder);
      await tester.pumpAndSettle();

      expect(submission, isNotNull);
      expect(submission!.category, TrailReportCategory.bear);
      expect(submission!.note, 'Urme lângă râu');
    },
  );

  testWidgets('WazeReportSheet long-press sends category immediately', (
    tester,
  ) async {
    WazeReportSubmission? submission;
    await tester.pumpWidget(
      _wrapHost(
        onResult: (r) => submission = r,
        locale: const Locale('en'),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('open-report-sheet')));
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.report_kind_snow), findsOneWidget);

    await tester.longPress(find.byKey(const ValueKey('waze-cat-snow')));
    await tester.pumpAndSettle();

    expect(submission, isNotNull);
    expect(submission!.category, TrailReportCategory.snow);
  });

  testWidgets(
    'WazeReportSheet displays TTL & permanent chips, offline queue hint, tooltips, non-SOS palette, and zero overflow at 320x568 @ 1.3x',
    (tester) async {
      const forbiddenSosReds = <int>{0xFFB62F24, 0xFFC8261B, 0xFFDC2626};
      for (final cat in TrailReportCategory.values) {
        expect(
          forbiddenSosReds,
          isNot(contains(categoryAccentColor(cat).toARGB32())),
        );
      }

      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(1.3),
          ),
          child: _wrapHost(onResult: (_) {}),
        ),
      );
      await tester.tap(find.byKey(const ValueKey('open-report-sheet')));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);

      final l10n = lookupAppLocalizations(const Locale('ro'));
      // Temporary lifetime chips.
      expect(find.text('3h'), findsNWidgets(2)); // bear + deer
      expect(find.text('24h'), findsOneWidget); // shepherdDogs
      expect(find.text('48h'), findsOneWidget); // iceMud
      expect(find.text('3 zile'), findsOneWidget); // snow
      expect(find.text('14 zile'), findsOneWidget); // fallenTreeTerrain
      // Permanent chips ("Rămâne").
      expect(find.text(l10n.report_ttl_permanent), findsNWidgets(3));
      // Offline queue hint in footer.
      expect(find.text(l10n.report_offline_queue_hint), findsOneWidget);

      // Every IconButton has a tooltip.
      for (final btn in tester.widgetList<IconButton>(find.byType(IconButton))) {
        expect(btn.tooltip, isNotNull);
        expect(btn.tooltip, isNotEmpty);
      }
    },
  );
}
