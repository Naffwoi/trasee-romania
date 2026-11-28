import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/live/report_category_icon.dart';
import 'package:hiiko/components/map/selected_trail_map_card.dart';
import 'package:hiiko/components/map/selected_trail_report_markers.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

TrailSearchResult _sampleTrail() => const TrailSearchResult(
  id: 'trail-alerts-1',
  author: 'actor-1',
  authorName: 'Mihai',
  authorAvatar: '',
  name: 'Bușteni – Cabana Omu',
  description: 'Traseu montan',
  location: 'Bucegi',
  distance: 11200,
  elevationGain: 1450,
  elevationLoss: 1450,
  duration: 18000,
  difficulty: 2,
  completed: false,
  date: 0,
  created: 0,
  public: true,
  thumbnail: '',
  likeCount: 0,
  gpx: '',
  geo: GeoLocation(lat: 45.41, lng: 25.54),
  trainAccessible: true,
  railStationName: 'Bușteni',
  railStationDistanceM: 900,
  railStationLat: 45.4119,
  railStationLon: 25.5378,
  ratingAvg: 4.7,
);

Widget _cardHarness({
  required TrailSearchResult trail,
  required TrailLiveSummary summary,
  required DateTime now,
  Locale locale = const Locale('ro'),
  ThemeData? theme,
  double textScale = 1.0,
  int trailCount = 1,
}) {
  final liveKey = TrailLiveKey(trail.id, lat: trail.geo.lat, lon: trail.geo.lng);
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_StubAuth.new),
      onlineStatusProvider.overrideWith(_StubOnline.new),
      unitProvider.overrideWithValue('metric'),
      localeProvider.overrideWithValue(locale),
      trailLiveClockProvider.overrideWithValue(() => now),
      trailLiveSummaryProvider(liveKey).overrideWith((_) async => summary),
    ],
    child: MaterialApp(
      theme: theme ?? AppTheme.lightTheme,
      locale: locale,
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        return MediaQuery(
          data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: SelectedTrailMapCard(
              trail: trail,
              onOpenDetail: () {},
              onDismiss: () {},
              trailIndex: 0,
              trailCount: trailCount,
              onSelectTrailIndex: trailCount > 1 ? (_) {} : null,
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final now = DateTime.utc(2026, 11, 26, 12, 0);

  group('RD11-5 SelectedTrailMapCard alerts badge', () {
    testWidgets(
      'shows danger alerts chip alongside ActiveHikersBadge when visible temporary reports > 0',
      (tester) async {
        final trail = _sampleTrail();
        final summary = TrailLiveSummary(
          trailId: trail.id,
          activeHikers30m: 5,
          reports: [
            TrailReportModel(
              id: 'r1',
              category: TrailReportCategory.bear,
              kind: 'hazard',
              isPermanent: false,
              lat: 45.412,
              lon: 25.541,
              expiresAt: now.add(const Duration(hours: 2)),
            ),
            TrailReportModel(
              id: 'r2',
              category: TrailReportCategory.iceMud,
              kind: 'hazard',
              isPermanent: false,
              lat: 45.415,
              lon: 25.545,
              expiresAt: now.add(const Duration(hours: 12)),
            ),
            // Permanent spring must not increment temporary alert badge count.
            const TrailReportModel(
              id: 'r3',
              category: TrailReportCategory.spring,
              kind: 'landmark_permanent',
              isPermanent: true,
              lat: 45.416,
              lon: 25.546,
            ),
            // Expired temporary alert must not increment count.
            TrailReportModel(
              id: 'r4',
              category: TrailReportCategory.snow,
              kind: 'hazard',
              isPermanent: false,
              lat: 45.417,
              lon: 25.547,
              expiresAt: now.subtract(const Duration(minutes: 10)),
            ),
          ],
        );

        await tester.pumpWidget(
          _cardHarness(trail: trail, summary: summary, now: now),
        );
        await tester.pumpAndSettle();

        expect(find.byType(ActiveHikersBadge), findsOneWidget);
        final badgeFinder = find.byKey(
          const ValueKey('selected-trail-alerts-badge'),
        );
        expect(badgeFinder, findsOneWidget);
        expect(find.text('2 alerte'), findsOneWidget);

        final container = tester.widget<Container>(badgeFinder);
        final decoration = container.decoration as BoxDecoration;
        expect(decoration.color, HiikoTokens.dangerBg);
        final text = tester.widget<Text>(find.text('2 alerte'));
        expect(text.style?.color, HiikoTokens.dangerText);
      },
    );

    testWidgets(
      'hides alerts badge cleanly when there are no visible temporary reports',
      (tester) async {
        final trail = _sampleTrail();
        final summary = TrailLiveSummary(
          trailId: trail.id,
          activeHikers30m: 3,
          reports: [
            const TrailReportModel(
              id: 'r-perm',
              category: TrailReportCategory.shelter,
              kind: 'landmark_permanent',
              isPermanent: true,
              lat: 45.416,
              lon: 25.546,
            ),
            TrailReportModel(
              id: 'r-exp',
              category: TrailReportCategory.bear,
              kind: 'hazard',
              isPermanent: false,
              lat: 45.417,
              lon: 25.547,
              expiresAt: now.subtract(const Duration(hours: 1)),
            ),
          ],
        );

        await tester.pumpWidget(
          _cardHarness(trail: trail, summary: summary, now: now),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('selected-trail-alerts-badge')),
          findsNothing,
        );
      },
    );

    testWidgets(
      'zero RenderFlex overflow at 320x568 textScale 1.3 with alerts badge, active hikers, train chip and pager',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final trail = _sampleTrail();
        final summary = TrailLiveSummary(
          trailId: trail.id,
          activeHikers30m: 14,
          reports: [
            TrailReportModel(
              id: 'r1',
              category: TrailReportCategory.bear,
              kind: 'hazard',
              isPermanent: false,
              lat: 45.412,
              lon: 25.541,
              expiresAt: now.add(const Duration(hours: 2)),
            ),
          ],
        );

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          await tester.pumpWidget(
            _cardHarness(
              trail: trail,
              summary: summary,
              now: now,
              theme: theme,
              textScale: 1.3,
              trailCount: 3,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('selected-trail-alerts-badge')),
            findsOneWidget,
          );
        }
      },
    );
  });

  group('RD11-5 selectedTrailReportMarkers', () {
    testWidgets(
      'builds markers for visible reports with ReportCategoryIcon, non-SOS-red border, and >=38 / 48 tap box',
      (tester) async {
        TrailReportModel? tapped;
        final reports = [
          TrailReportModel(
            id: 'rep-bear',
            category: TrailReportCategory.bear,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.412,
            lon: 25.541,
            expiresAt: now.add(const Duration(hours: 2)),
          ),
          const TrailReportModel(
            id: 'rep-spring',
            category: TrailReportCategory.spring,
            kind: 'landmark_permanent',
            isPermanent: true,
            lat: 45.418,
            lon: 25.548,
          ),
          TrailReportModel(
            id: 'rep-expired',
            category: TrailReportCategory.iceMud,
            kind: 'hazard',
            isPermanent: false,
            lat: 45.420,
            lon: 25.550,
            expiresAt: now.subtract(const Duration(minutes: 1)),
          ),
          const TrailReportModel(
            id: 'rep-zero',
            category: TrailReportCategory.viewpoint,
            kind: 'landmark_permanent',
            isPermanent: true,
            lat: 0.0,
            lon: 0.0,
          ),
        ];

        final nonClickable = selectedTrailReportMarkers(reports, now: now);
        expect(nonClickable, hasLength(2));
        for (final marker in nonClickable) {
          expect(marker.size.width, greaterThanOrEqualTo(38));
          expect(marker.size.height, greaterThanOrEqualTo(38));
        }

        final clickable = selectedTrailReportMarkers(
          reports,
          now: now,
          onReportTap: (r) => tapped = r,
        );
        expect(clickable, hasLength(2));
        for (final marker in clickable) {
          expect(marker.size.width, greaterThanOrEqualTo(48));
          expect(marker.size.height, greaterThanOrEqualTo(48));
        }

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Row(
                children: [
                  for (final m in clickable)
                    SizedBox(
                      width: m.size.width,
                      height: m.size.height,
                      child: m.child,
                    ),
                ],
              ),
            ),
          ),
        );

        expect(find.byType(ReportCategoryIcon), findsNWidgets(2));
        expect(find.text('🐻'), findsNothing);
        expect(find.text('💧'), findsNothing);

        final bearKey = const ValueKey('selected-trail-report-marker-rep-bear');
        expect(find.byKey(bearKey), findsOneWidget);
        await tester.tap(find.byKey(bearKey));
        await tester.pump();
        expect(tapped?.id, 'rep-bear');
      },
    );
  });
}
