import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_sticky_cta_bar.dart';
import 'package:hiiko/components/trail/page/trail_today_strip.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/theme/theme.dart';

Widget _wrapWithApp(Widget child, {ThemeData? theme}) {
  return MaterialApp(
    theme: theme ?? AppTheme.lightTheme,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: const Locale('ro'),
    home: Scaffold(body: child),
  );
}

Comment _comment({
  required String id,
  required DateTime created,
  required List<String> conditions,
}) {
  return Comment(
    id: id,
    text: 'Raport potecă',
    author: 'actor-$id',
    trail: 'trail-1',
    created: created,
    updated: created,
    conditions: conditions,
  );
}

void main() {
  group('TrailStickyCtaBar', () {
    testWidgets('availableOffline=false & !isDownloading shows download action and fires callback', (tester) async {
      var downloadTaps = 0;
      var startTaps = 0;

      await tester.pumpWidget(
        _wrapWithApp(
          Align(
            alignment: Alignment.bottomCenter,
            child: TrailStickyCtaBar(
              availableOffline: false,
              isDownloading: false,
              onDownloadOffline: () => downloadTaps++,
              onStartNavigation: () => startTaps++,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final downloadBtn = find.byKey(const ValueKey('trail-sticky-download-btn'));
      final startBtn = find.byKey(const ValueKey('trail-sticky-start-btn'));

      expect(downloadBtn, findsOneWidget);
      expect(startBtn, findsOneWidget);
      expect(find.text('Descarcă offline'), findsOneWidget);
      expect(find.text('Pornește navigarea'), findsOneWidget);
      expect(find.byIcon(Icons.download_outlined), findsOneWidget);

      expect(tester.getSize(downloadBtn).height, greaterThanOrEqualTo(48));
      expect(tester.getSize(startBtn).height, greaterThanOrEqualTo(52));

      await tester.tap(downloadBtn);
      await tester.pump();
      expect(downloadTaps, 1);

      await tester.tap(startBtn);
      await tester.pump();
      expect(startTaps, 1);
    });

    testWidgets('isDownloading=true shows progress indicator and disables download button against double-tap', (tester) async {
      var downloadTaps = 0;

      await tester.pumpWidget(
        _wrapWithApp(
          Align(
            alignment: Alignment.bottomCenter,
            child: TrailStickyCtaBar(
              availableOffline: false,
              isDownloading: true,
              downloadProgress: 0.45,
              onDownloadOffline: () => downloadTaps++,
              onStartNavigation: () {},
            ),
          ),
        ),
      );
      await tester.pump();

      final downloadBtn = find.byKey(const ValueKey('trail-sticky-download-btn'));
      expect(downloadBtn, findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      await tester.tap(downloadBtn);
      await tester.pump();
      expect(downloadTaps, 0);
    });

    testWidgets('availableOffline=true shows green Icons.offline_pin with OutdoorTokens.statusSafe', (tester) async {
      var downloadTaps = 0;
      final lightTheme = AppTheme.lightTheme;
      final expectedSafe = lightTheme.extension<OutdoorTokens>()!.statusSafe;

      await tester.pumpWidget(
        _wrapWithApp(
          theme: lightTheme,
          Align(
            alignment: Alignment.bottomCenter,
            child: TrailStickyCtaBar(
              availableOffline: true,
              isDownloading: false,
              onDownloadOffline: () => downloadTaps++,
              onStartNavigation: () {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final offlineIconFinder = find.byIcon(Icons.offline_pin);
      expect(offlineIconFinder, findsOneWidget);
      final iconWidget = tester.widget<Icon>(offlineIconFinder);
      expect(iconWidget.color, expectedSafe);
      expect(find.text('Salvat offline'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('trail-sticky-download-btn')));
      await tester.pump();
      expect(downloadTaps, 0);
    });
  });

  group('TrailTodayStrip', () {
    testWidgets('aggregates top 3 conditions from <= 14 days sorted by frequency + recency with OutdoorTokens colors', (tester) async {
      final now = DateTime.utc(2026, 11, 24, 12, 0);
      var tappedReviews = 0;

      final comments = <Comment>[
        // 2 days ago: gheata + noroi
        _comment(
          id: '1',
          created: now.subtract(const Duration(days: 2)),
          conditions: const ['gheata', 'noroi'],
        ),
        // 5 days ago: gheata + izvorul_curge
        _comment(
          id: '2',
          created: now.subtract(const Duration(days: 5)),
          conditions: const ['gheata', 'izvorul_curge'],
        ),
        // 6 days ago: noroi + zapada
        _comment(
          id: '3',
          created: now.subtract(const Duration(days: 6)),
          conditions: const ['noroi', 'zapada'],
        ),
        // 10 days ago: izvorul_curge (makes izvorul_curge count=2, latest=5d; gheata count=2, latest=2d; noroi count=2, latest=2d; zapada count=1)
        _comment(
          id: '4',
          created: now.subtract(const Duration(days: 10)),
          conditions: const ['izvorul_curge'],
        ),
        // 20 days ago (outside 14-day window -> must be ignored even if frequent!)
        _comment(
          id: '5',
          created: now.subtract(const Duration(days: 20)),
          conditions: const ['copac_cazut', 'copac_cazut', 'zapada'],
        ),
      ];

      await tester.pumpWidget(
        _wrapWithApp(
          TrailTodayStrip(
            comments: comments,
            clock: () => now,
            onTapReviews: () => tappedReviews++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Astăzi pe traseu'), findsOneWidget);
      // Top 3: gheata (2), noroi (2), izvorul_curge (2). zapada (1) and stale copac_cazut excluded.
      expect(find.textContaining('Gheață'), findsOneWidget);
      expect(find.textContaining('Noroi'), findsOneWidget);
      expect(find.textContaining('Izvorul curge'), findsOneWidget);
      expect(find.textContaining('Zăpadă'), findsNothing);
      expect(find.textContaining('Copac căzut'), findsNothing);

      // Relative age of latest report (2 days ago in 'ro') + report count (4 recent reports)
      expect(find.textContaining('acum 2 zile'), findsOneWidget);
      expect(find.textContaining('4'), findsWidgets);

      final seeReviewsFinder = find.byKey(const ValueKey('trail-today-see-reviews'));
      expect(seeReviewsFinder, findsOneWidget);
      await tester.tap(seeReviewsFinder);
      await tester.pump();
      expect(tappedReviews, 1);
    });

    testWidgets('shows calm trailTodayNoReports copy when no reports exist in last 14 days', (tester) async {
      final now = DateTime.utc(2026, 11, 24, 12, 0);
      final staleOnly = <Comment>[
        _comment(
          id: 'old-1',
          created: now.subtract(const Duration(days: 18)),
          conditions: const ['noroi'],
        ),
      ];

      await tester.pumpWidget(
        _wrapWithApp(
          TrailTodayStrip(
            comments: staleOnly,
            clock: () => now,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Astăzi pe traseu'), findsOneWidget);
      expect(
        find.text('Nicio raportare recentă. Fii primul care anunță starea potecii.'),
        findsOneWidget,
      );
    });
  });
}
