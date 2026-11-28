import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/map/trail_view_layer.dart';
import 'package:hiiko/components/trail/trail_highlights_section.dart';
import 'package:hiiko/components/trail/trail_view_viewer_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';

Widget _wrapWithApp(Widget child, {Locale locale = const Locale('ro')}) {
  return MaterialApp(
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  final samplePhotos = <TrailViewPhoto>[
    const TrailViewPhoto(
      id: 'ph-mar',
      trailId: 'trail-1',
      caption: 'Brândușe în martie',
      lat: 45.41,
      lon: 25.51,
      ele: 1200,
      alongTrackM: 1200,
      capturedMonth: 3,
      season: TrailSeasonFilter.spring,
      gpsVerified: true,
      upvotes: 4,
    ),
    const TrailViewPhoto(
      id: 'ph-jul',
      trailId: 'trail-1',
      caption: 'Creastă însorită în iulie',
      lat: 45.42,
      lon: 25.52,
      ele: 2150,
      alongTrackM: 4500,
      capturedMonth: 7,
      season: TrailSeasonFilter.summer,
      gpsVerified: false,
      upvotes: 2,
    ),
    const TrailViewPhoto(
      id: 'ph-oct',
      trailId: 'trail-1',
      caption: 'Pădure arămie în octombrie',
      lat: 45.43,
      lon: 25.53,
      ele: 1450,
      alongTrackM: 2800,
      capturedMonth: 10,
      season: TrailSeasonFilter.autumn,
      gpsVerified: true,
      upvotes: 6,
    ),
    const TrailViewPhoto(
      id: 'ph-jan',
      trailId: 'trail-1',
      caption: 'Corneșă de zăpadă în ianuarie',
      lat: 45.44,
      lon: 25.54,
      ele: 2350,
      alongTrackM: 5800,
      capturedMonth: 1,
      season: TrailSeasonFilter.winter,
      gpsVerified: true,
      upvotes: 9,
    ),
  ];

  group('TrailViewViewerSheet', () {
    testWidgets(
      'filters 4 seasonal photos (Mar/Jul/Oct/Jan) on winter chip and resets on All',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));

        await tester.pumpWidget(
          _wrapWithApp(
            SizedBox(
              height: 540,
              child: TrailViewViewerSheet(photos: samplePhotos),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('1 / 4'), findsOneWidget);
        expect(find.text('Brândușe în martie'), findsOneWidget);

        await tester.tap(find.text(l10n.trailViewFilterWinter));
        await tester.pumpAndSettle();

        expect(find.text('1 / 1'), findsOneWidget);
        expect(find.text('Corneșă de zăpadă în ianuarie'), findsOneWidget);
        expect(find.text('Brândușe în martie'), findsNothing);

        await tester.tap(find.text(l10n.trailViewFilterSeasonAll));
        await tester.pumpAndSettle();

        expect(find.text('1 / 4'), findsOneWidget);
      },
    );

    testWidgets(
      'shows gpsVerified badge, calls onUpvote, and opens 3-reason report dialog',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        TrailViewPhoto? upvotedPhoto;
        TrailViewPhoto? reportedPhoto;
        TrailViewReportReason? reportedReason;

        await tester.pumpWidget(
          _wrapWithApp(
            SizedBox(
              height: 540,
              child: TrailViewViewerSheet(
                photos: [samplePhotos[0], samplePhotos[1]],
                onUpvote: (p) => upvotedPhoto = p,
                onReport: (p, reason) {
                  reportedPhoto = p;
                  reportedReason = reason;
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First photo is gpsVerified == true
        expect(find.text(l10n.trailHighlightGpsVerifiedLabel), findsOneWidget);

        // Tap upvote
        await tester.tap(find.text(l10n.trailHighlightHelpfulCount(4)));
        await tester.pumpAndSettle();
        expect(upvotedPhoto?.id, 'ph-mar');

        // Tap report button and verify all 3 reasons appear
        await tester.tap(find.byKey(const ValueKey('trail-view-report-btn')));
        await tester.pumpAndSettle();

        expect(find.text(l10n.trailViewReportTitle), findsOneWidget);
        expect(find.text(l10n.trailViewReportOutdated), findsOneWidget);
        expect(find.text(l10n.trailViewReportWrongPosition), findsOneWidget);
        expect(find.text(l10n.trailViewReportAccessBlocked), findsOneWidget);

        await tester.tap(find.text(l10n.trailViewReportWrongPosition));
        await tester.pumpAndSettle();

        expect(reportedPhoto?.id, 'ph-mar');
        expect(reportedReason, TrailViewReportReason.wrongPosition);
      },
    );
  });

  group('TrailHighlightsSection', () {
    final highlights = <TrailHighlight>[
      const TrailHighlight(
        id: 'hl-1',
        trailId: 'trail-1',
        kind: TrailHighlightKind.point,
        category: HighlightCategory.spring,
        title: 'Izvorul Cerbului',
        lat: 45.41,
        lon: 25.51,
        ele: 1320,
        alongTrackStartM: 1500,
        alongTrackEndM: 1500,
        gpsVerified: true,
        upvotes: 12,
      ),
      const TrailHighlight(
        id: 'hl-2',
        trailId: 'trail-1',
        kind: TrailHighlightKind.segment,
        category: HighlightCategory.exposedRidge,
        title: 'Creasta cu lanțuri',
        lat: 45.42,
        lon: 25.52,
        ele: 2210,
        alongTrackStartM: 2100,
        alongTrackEndM: 3400,
        privateLandWarning: true,
        upvotes: 8,
      ),
      const TrailHighlight(
        id: 'hl-3',
        trailId: 'trail-1',
        kind: TrailHighlightKind.point,
        category: HighlightCategory.viewpoint,
        title: 'Belvedere Acele Morarului',
        lat: 45.43,
        lon: 25.53,
        ele: 2380,
        alongTrackStartM: 4800,
        alongTrackEndM: 4800,
        upvotes: 5,
      ),
      const TrailHighlight(
        id: 'hl-4',
        trailId: 'trail-1',
        kind: TrailHighlightKind.point,
        category: HighlightCategory.shelter,
        title: 'Refugiul Costila',
        lat: 45.44,
        lon: 25.54,
        ele: 2420,
        alongTrackStartM: 5600,
        alongTrackEndM: 5600,
        upvotes: 3,
      ),
    ];

    testWidgets(
      'displays at most 3 highlights initially with segment km range, privateLandWarning badge, and >=4 words tip validator',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        String? submittedTip;
        String? submittedHighlightId;

        await tester.pumpWidget(
          _wrapWithApp(
            TrailHighlightsSection(
              trailId: 'trail-1',
              highlights: highlights,
              onAddTip: (hl, tip, season) async {
                submittedHighlightId = hl.id;
                submittedTip = tip;
                return TrailHighlightTip(
                  id: 'tip-new',
                  highlightId: hl.id,
                  tip: tip,
                  seasonTag: season,
                );
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Only first 3 highlights shown initially
        expect(find.text('Izvorul Cerbului'), findsOneWidget);
        expect(find.text('Creasta cu lanțuri'), findsOneWidget);
        expect(find.text('Belvedere Acele Morarului'), findsOneWidget);
        expect(find.text('Refugiul Costila'), findsNothing);

        // Segment km range & private land warning badge (RO comma decimal)
        expect(find.textContaining('km 2,1–3,4'), findsOneWidget);
        expect(
          find.text(l10n.trailHighlightPrivateLandWarning),
          findsOneWidget,
        );

        // Open inline add-tip on first highlight
        await tester.tap(
          find.byKey(const ValueKey('trail-highlight-add-tip-btn-hl-1')),
        );
        await tester.pumpAndSettle();

        // Submit < 4 words -> shows trailHighlightTipTooShort
        await tester.enterText(
          find.byKey(const ValueKey('trail-highlight-tip-input-hl-1')),
          'Apă rece',
        );
        await tester.tap(
          find.byKey(const ValueKey('trail-highlight-tip-submit-hl-1')),
        );
        await tester.pumpAndSettle();

        expect(find.text(l10n.trailHighlightTipTooShort), findsOneWidget);
        expect(submittedTip, isNull);

        // Submit >= 4 words -> succeeds
        await tester.enterText(
          find.byKey(const ValueKey('trail-highlight-tip-input-hl-1')),
          'Izvor cu debit puternic vara',
        );
        await tester.tap(
          find.byKey(const ValueKey('trail-highlight-tip-submit-hl-1')),
        );
        await tester.pumpAndSettle();

        expect(submittedHighlightId, 'hl-1');
        expect(submittedTip, 'Izvor cu debit puternic vara');
      },
    );
  });

  group('TrailViewLayer GeoJSON builders', () {
    test('builds points and sliced segment GeoJSON features', () {
      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.400, lon: 25.500, ele: 1000),
                  Wpt(lat: 45.410, lon: 25.500, ele: 1200),
                  Wpt(lat: 45.420, lon: 25.500, ele: 1400),
                ],
              ),
            ],
          ),
        ];

      final pointsJson =
          jsonDecode(
                TrailViewLayer.buildPointsGeoJson(
                  photos: [samplePhotos.first],
                  highlights: const [
                    TrailHighlight(
                      id: 'hl-pt',
                      trailId: 'trail-1',
                      kind: TrailHighlightKind.point,
                      category: HighlightCategory.spring,
                      title: 'Izvor',
                      lat: 45.405,
                      lon: 25.500,
                    ),
                  ],
                ),
              )
              as Map<String, dynamic>;
      expect((pointsJson['features'] as List).length, 2);

      final segJson =
          jsonDecode(
                TrailViewLayer.buildSegmentsGeoJson(
                  highlights: const [
                    TrailHighlight(
                      id: 'hl-seg',
                      trailId: 'trail-1',
                      kind: TrailHighlightKind.segment,
                      category: HighlightCategory.exposedRidge,
                      title: 'Creasta',
                      lat: 45.405,
                      lon: 25.500,
                      alongTrackStartM: 300,
                      alongTrackEndM: 1800,
                    ),
                  ],
                  trackGpx: gpx,
                ),
              )
              as Map<String, dynamic>;
      final features = segJson['features'] as List;
      expect(features, hasLength(1));
      final coords =
          ((features.first as Map)['geometry'] as Map)['coordinates'] as List;
      expect(coords.length, greaterThanOrEqualTo(2));
    });
  });
}
