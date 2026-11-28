import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/nav_live_overlays.dart';
import 'package:hiiko/components/navigation/waze_nearby_prompt.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';

void main() {
  testWidgets(
    'WazeNearbyPrompt renders localized hazard card without emojis, dispatches votes, and auto-closes after 20s',
    (tester) async {
      final now = DateTime.now().toUtc();
      final bear = TrailReportModel(
        id: 'rep_bear_1',
        category: TrailReportCategory.bear,
        kind: 'hazard',
        isPermanent: false,
        note: 'Urs văzut lângă izvor',
        lat: 45.5,
        lon: 25.5,
        confirmCount: 3,
        lastConfirmedAt: now.subtract(const Duration(minutes: 12)),
        expiresAt: now.add(const Duration(hours: 2)),
      );

      TrailReportVoteType? voted;
      var closed = false;

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: WazeNearbyPrompt(
              report: bear,
              distanceMeters: 120,
              onVote: (v) => voted = v,
              onClose: () => closed = true,
            ),
          ),
        ),
      );

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(l10n.report_ahead_title(l10n.report_kind_bear)), findsOneWidget);
      expect(find.textContaining('la 120 m'), findsOneWidget);
      expect(find.textContaining('confirmat de 3 drumeți'), findsOneWidget);
      expect(find.textContaining('Urs văzut lângă izvor'), findsOneWidget);
      expect(find.text(l10n.report_still_there), findsOneWidget);
      expect(find.text(l10n.report_gone), findsOneWidget);

      // No emojis rendered in Text widgets.
      for (final textWidget in tester.widgetList<Text>(find.byType(Text))) {
        final data = textWidget.data ?? '';
        expect(data, isNot(contains('🐻')));
        expect(data, isNot(contains('👍')));
        expect(data, isNot(contains('👎')));
        expect(data, isNot(contains('⚠️')));
        expect(data, isNot(contains('💧')));
      }

      await tester.tap(find.byKey(const ValueKey('waze-vote-confirm')));
      expect(voted, TrailReportVoteType.confirm);
      await tester.tap(find.byKey(const ValueKey('waze-vote-dismiss')));
      expect(voted, TrailReportVoteType.dismiss);

      expect(closed, isFalse);
      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(closed, isTrue);
    },
  );

  testWidgets('WazeNearbyPrompt uses spring flowing/dry labels for spring reports', (
    tester,
  ) async {
    final now = DateTime.now().toUtc();
    final spring = TrailReportModel(
      id: 'rep_spring_1',
      category: TrailReportCategory.spring,
      kind: 'landmark_permanent',
      isPermanent: true,
      lat: 45.5,
      lon: 25.5,
      confirmCount: 1,
      lastConfirmedAt: now.subtract(const Duration(minutes: 5)),
    );

    TrailReportVoteType? voted;

    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: Scaffold(
          body: WazeNearbyPrompt(
            report: spring,
            distanceMeters: 40,
            onVote: (v) => voted = v,
            onClose: () {},
          ),
        ),
      ),
    );

    final l10n = lookupAppLocalizations(const Locale('ro'));
    expect(find.text(l10n.report_spring_flowing), findsOneWidget);
    expect(find.text(l10n.report_spring_dry), findsOneWidget);

    await tester.tap(find.text(l10n.report_spring_flowing));
    expect(voted, TrailReportVoteType.seasonalOk);
    await tester.tap(find.text(l10n.report_spring_dry));
    expect(voted, TrailReportVoteType.seasonalDry);
  });

  testWidgets('NavNearbyWazePromptOverlay leaves clearance for right controls column', (
    tester,
  ) async {
    final now = DateTime.now().toUtc();
    final notifier = ValueNotifier<({TrailReportModel report, double? distanceM})?>((
      report: TrailReportModel(
        id: 'rep_snow_1',
        category: TrailReportCategory.snow,
        kind: 'hazard',
        isPermanent: false,
        lat: 45.5,
        lon: 25.5,
        lastConfirmedAt: now,
        expiresAt: now.add(const Duration(hours: 72)),
      ),
      distanceM: 80,
    ));
    final busy = ValueNotifier<bool>(false);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: SizedBox(
              width: 375,
              child: NavNearbyWazePromptOverlay(
                nearbyPromptReportListenable: notifier,
                liveActionBusyListenable: busy,
                isRo: true,
                onVote: (_, _) {},
                onClose: (_) {},
              ),
            ),
          ),
        ),
      ),
    );

    final rect = tester.getRect(find.byKey(const ValueKey('waze-nearby-prompt')));
    expect(375 - rect.right, greaterThanOrEqualTo(56));

    notifier.dispose();
    busy.dispose();
  });

  testWidgets(
    'WazeNearbyPrompt shows per-category advice, opens bear safety guide sheet without banned advice, and shows vote thanks',
    (tester) async {
      final now = DateTime.now().toUtc();
      final l10n = lookupAppLocalizations(const Locale('ro'));

      final adviceByCategory = <TrailReportCategory, String>{
        TrailReportCategory.bear: l10n.report_advice_bear,
        TrailReportCategory.shepherdDogs: l10n.report_advice_dogs,
        TrailReportCategory.iceMud: l10n.report_advice_ice_mud,
        TrailReportCategory.fallenTreeTerrain: l10n.report_advice_fallen_tree,
        TrailReportCategory.snow: l10n.report_advice_snow,
      };

      for (final entry in adviceByCategory.entries) {
        final report = TrailReportModel(
          id: 'rep-${entry.key.apiValue}',
          category: entry.key,
          kind: 'hazard',
          isPermanent: false,
          lat: 45.5,
          lon: 25.5,
          lastConfirmedAt: now,
          expiresAt: now.add(const Duration(hours: 3)),
        );
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: WazeNearbyPrompt(
                report: report,
                distanceMeters: 250,
                onVote: (_) {},
                onClose: () {},
              ),
            ),
          ),
        );
        expect(find.text(entry.value), findsOneWidget);
        if (entry.key == TrailReportCategory.bear) {
          expect(find.text(l10n.report_bear_guide_link), findsOneWidget);
        } else {
          expect(find.text(l10n.report_bear_guide_link), findsNothing);
        }
      }

      // Mount bear report to test bear safety guide sheet, tooltips, and vote thanks.
      final bear = TrailReportModel(
        id: 'rep-bear-guide',
        category: TrailReportCategory.bear,
        kind: 'hazard',
        isPermanent: false,
        lat: 45.5,
        lon: 25.5,
        lastConfirmedAt: now,
        expiresAt: now.add(const Duration(hours: 3)),
      );
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: WazeNearbyPrompt(
              report: bear,
              distanceMeters: 310,
              onVote: (_) {},
              onClose: () {},
            ),
          ),
        ),
      );

      // Every IconButton has a tooltip (close button uses l10n.close).
      for (final btn in tester.widgetList<IconButton>(find.byType(IconButton))) {
        expect(btn.tooltip, isNotNull);
        expect(btn.tooltip, isNotEmpty);
      }

      // Tap bear safety guide link -> opens sheet with title, source, 5 bullets, no banned phrase.
      await tester.tap(find.text(l10n.report_bear_guide_link));
      await tester.pumpAndSettle();

      expect(find.text(l10n.report_bear_guide_title), findsOneWidget);
      expect(find.text(l10n.report_bear_guide_source), findsOneWidget);
      expect(find.text(l10n.report_bear_guide_b1), findsOneWidget);
      expect(find.text(l10n.report_bear_guide_b2), findsOneWidget);
      expect(find.text(l10n.report_bear_guide_b3), findsOneWidget);
      expect(find.text(l10n.report_bear_guide_b4), findsOneWidget);
      expect(find.text(l10n.report_bear_guide_b5), findsOneWidget);
      for (final t in tester.widgetList<Text>(find.byType(Text))) {
        final lower = (t.data ?? '').toLowerCase();
        expect(lower, isNot(contains('lie face down')));
        expect(lower, isNot(contains('culcă-te cu fața')));
      }

      // Close sheet via Navigator pop / close button.
      await tester.tap(find.byTooltip(l10n.close).last);
      await tester.pumpAndSettle();

      // Local vote displays honest thanks copy (never "Ai ajutat N drumeți").
      await tester.tap(find.byKey(const ValueKey('waze-vote-confirm')));
      await tester.pump();
      expect(find.text(l10n.report_vote_thanks), findsOneWidget);
      expect(find.textContaining('Ai ajutat'), findsNothing);
    },
  );

  testWidgets(
    'WazeNearbyPrompt respects disableAnimations, re-exports non-SOS palette, and has zero overflow at 320x568 @ 1.3x',
    (tester) async {
      // Re-exported helpers use hiiko non-SOS palette.
      const forbiddenSosReds = <int>{0xFFB62F24, 0xFFC8261B, 0xFFDC2626};
      for (final cat in TrailReportCategory.values) {
        expect(categoryIcon(cat), isNotNull);
        expect(
          forbiddenSosReds,
          isNot(contains(categoryAccentColor(cat).toARGB32())),
        );
      }

      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final now = DateTime.now().toUtc();
      final bear = TrailReportModel(
        id: 'rep-bear-320',
        category: TrailReportCategory.bear,
        kind: 'hazard',
        isPermanent: false,
        note: 'Urs mare cu doi pui lângă poteca marcată',
        lat: 45.5,
        lon: 25.5,
        confirmCount: 4,
        lastConfirmedAt: now.subtract(const Duration(minutes: 6)),
        expiresAt: now.add(const Duration(hours: 2)),
      );
      var closed = false;

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 568),
            textScaler: TextScaler.linear(1.3),
            disableAnimations: true,
          ),
          child: MaterialApp(
            theme: ThemeData.dark(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.only(left: 16, right: 64),
                child: WazeNearbyPrompt(
                  report: bear,
                  distanceMeters: 420,
                  onVote: (_) {},
                  onClose: () => closed = true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      final bar = tester.widget<LinearProgressIndicator>(
        find.byKey(const ValueKey('waze-nearby-countdown')),
      );
      expect(bar.value, 1.0);

      await tester.pump(const Duration(seconds: 20));
      await tester.pump();
      expect(closed, isTrue);
    },
  );
}
