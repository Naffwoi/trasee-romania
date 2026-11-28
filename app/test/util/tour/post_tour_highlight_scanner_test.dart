import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:exif/exif.dart';
import 'package:fl_chart/fl_chart.dart' show FlSpot;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart' show Gpx, Trk, Trkseg, Wpt;
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:maplibre/maplibre.dart' show Geographic;
import 'package:hiiko/components/navigation/nav_elevation_panel.dart';
import 'package:hiiko/components/navigation/nav_menu_sheet.dart';
import 'package:hiiko/components/navigation/nav_stats_sheet.dart';
import 'package:hiiko/components/navigation/nav_status_strip.dart';
import 'package:hiiko/components/tour/post_tour_highlight_wizard_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/navigate_response.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/provider/local_settings_provider.dart'
    show expeditionBatteryModeProvider, unitProvider;
import 'package:hiiko/provider/navigation_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/services/power/mountain_power_engine.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/climb_segment_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart';
import 'package:hiiko/util/navigation/gps_pace_coaster.dart';
import 'package:hiiko/util/navigation/off_trail_router.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/ridge_sunset_calculator.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/tour/post_tour_highlight_scanner.dart';

Uint8List _buildExifJpeg({
  int width = 320,
  int height = 240,
  String? exifDateTime,
  String? exifOffset,
  double? lat,
  double? lon,
}) {
  final image = img.Image(width: width, height: height);
  img.fill(image, color: img.ColorRgb8(35, 95, 65));

  if (exifDateTime != null) {
    image.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(exifDateTime);
  }
  if (exifOffset != null) {
    image.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii(exifOffset);
  }
  if (lat != null && lon != null) {
    image.exif.gpsIfd[0x0001] = img.IfdValueAscii(lat >= 0 ? 'N' : 'S');
    final absLat = lat.abs();
    final latDeg = absLat.floor();
    final latMinFull = (absLat - latDeg) * 60.0;
    final latMin = latMinFull.floor();
    final latSecHundredths = ((latMinFull - latMin) * 60.0 * 100).round();
    image.exif.gpsIfd[0x0002] = img.IfdValueRational(latDeg, 1)
      ..value.add(img.IfdValueRational(latMin, 1).value.first)
      ..value.add(img.IfdValueRational(latSecHundredths, 100).value.first);

    image.exif.gpsIfd[0x0003] = img.IfdValueAscii(lon >= 0 ? 'E' : 'W');
    final absLon = lon.abs();
    final lonDeg = absLon.floor();
    final lonMinFull = (absLon - lonDeg) * 60.0;
    final lonMin = lonMinFull.floor();
    final lonSecHundredths = ((lonMinFull - lonMin) * 60.0 * 100).round();
    image.exif.gpsIfd[0x0004] = img.IfdValueRational(lonDeg, 1)
      ..value.add(img.IfdValueRational(lonMin, 1).value.first)
      ..value.add(img.IfdValueRational(lonSecHundredths, 100).value.first);
  }

  return img.encodeJpg(image, quality: 88);
}

class _FakeOfflineRepository extends TrailHighlightsRepository {
  _FakeOfflineRepository()
    : super(
        dio: Dio(),
        directoryProvider: () async => null,
        tokenLoader: () async => 'test-device-token',
      );

  final List<({
    String trailId,
    HighlightCategory category,
    String title,
    double lat,
    double lon,
    double ele,
    double? alongTrackStartM,
    String? tip,
    TrailSeasonFilter seasonTag,
  })> addedHighlights = [];

  final List<({
    String trailId,
    String? highlightId,
    Uint8List photoBytes,
    double lat,
    double lon,
    double ele,
    double? alongTrackM,
    int capturedMonth,
  })> uploadedPhotos = [];

  @override
  Future<TrailHighlight> addHighlight({
    required String trailId,
    TrailHighlightKind kind = TrailHighlightKind.point,
    required HighlightCategory category,
    required String title,
    String description = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    double? alongTrackStartM,
    double? alongTrackEndM,
    bool privateLandWarning = false,
    String? tip,
    TrailSeasonFilter seasonTag = TrailSeasonFilter.all,
  }) async {
    addedHighlights.add((
      trailId: trailId,
      category: category,
      title: title,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackStartM: alongTrackStartM,
      tip: tip,
      seasonTag: seasonTag,
    ));
    return TrailHighlight(
      id: 'pending-hl-${addedHighlights.length}',
      trailId: trailId,
      kind: kind,
      category: category,
      title: title,
      description: description,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackStartM: alongTrackStartM ?? 0.0,
      alongTrackEndM: alongTrackEndM ?? alongTrackStartM ?? 0.0,
      gpsVerified: true,
      isPendingSync: true,
    );
  }

  @override
  Future<TrailViewPhoto> uploadTrailViewPhoto({
    required String trailId,
    String? highlightId,
    required Uint8List photoBytes,
    String fileName = 'trailview.jpg',
    String caption = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    double? alongTrackM,
    required int capturedMonth,
  }) async {
    uploadedPhotos.add((
      trailId: trailId,
      highlightId: highlightId,
      photoBytes: photoBytes,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackM: alongTrackM,
      capturedMonth: capturedMonth,
    ));
    return TrailViewPhoto(
      id: 'pending-photo-${uploadedPhotos.length}',
      trailId: trailId,
      highlightId: highlightId,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackM: alongTrackM ?? 0.0,
      capturedMonth: capturedMonth,
      isPendingSync: true,
    );
  }
}

void main() {
  final startedAt = DateTime.utc(2026, 7, 20, 8, 0, 0);
  final endedAt = DateTime.utc(2026, 7, 20, 14, 0, 0);

  // Straight north 5 km track from 45.4000, 25.4500 (1000m) to ~45.444966, 25.4500 (1500m).
  const double startLat = 45.4000;
  const double startLon = 25.4500;
  final trackPoints = <Geographic>[
    const Geographic(lat: startLat, lon: startLon),
    const Geographic(lat: startLat + 5000.0 / 111320.0, lon: startLon),
  ];
  const trackElevations = <double?>[1000.0, 1500.0];

  group('PostTourHighlightScanner', () {
    test(
      'includes photo <= 50 m with alongTrackM and interpolated ele, excludes > 50 m and missing GPS',
      () async {
        // Photo A: 3400 m north (~km 3.4), ~18 m east -> included.
        final latKm34 = startLat + 3400.0 / 111320.0;
        final lon18mEast = startLon + 18.0 / (111320.0 * 0.70215);
        final photoA = _buildExifJpeg(
          exifDateTime: '2026:07:20 11:15:00',
          exifOffset: '+00:00',
          lat: latKm34,
          lon: lon18mEast,
        );

        // Photo B: 3400 m north, ~220 m east -> excluded (> 50 m).
        final lon220mEast = startLon + 220.0 / (111320.0 * 0.70215);
        final photoB = _buildExifJpeg(
          exifDateTime: '2026:07:20 11:30:00',
          exifOffset: '+00:00',
          lat: latKm34,
          lon: lon220mEast,
        );

        // Photo C: inside tour window, missing GPS EXIF -> excluded.
        final photoC = _buildExifJpeg(
          exifDateTime: '2026:07:20 12:00:00',
          exifOffset: '+00:00',
          lat: null,
          lon: null,
        );

        final items = <({String name, Uint8List bytes})>[
          (name: 'a.jpg', bytes: photoA),
          (name: 'b.jpg', bytes: photoB),
          (name: 'c.jpg', bytes: photoC),
        ];

        final proposals = await PostTourHighlightScanner.scan(
          candidates: items,
          readBytes: (i) async => i.bytes,
          fileNameOf: (i) => i.name,
          startedAt: startedAt,
          endedAt: endedAt,
          trackPoints: trackPoints,
          trackElevations: trackElevations,
        );

        expect(proposals, hasLength(1));
        final p = proposals.single;
        expect(p.photos, hasLength(1));
        expect(p.photos.single.fileName, 'a.jpg');
        expect(p.alongTrackM, closeTo(3400.0, 20.0));
        expect(p.ele, closeTo(1340.0, 10.0));
        expect(p.gpsVerified, isTrue);
        expect(p.capturedMonth, startedAt.month);
        expect(p.photos.single.distanceToTrackM, lessThanOrEqualTo(50.0));
      },
    );

    test(
      'clusters 3 nearby photos (<= 80 m apart) into one PostTourHighlightProposal and keeps distant spot separate',
      () async {
        final latBase = startLat + 1500.0 / 111320.0;
        final p1 = _buildExifJpeg(
          exifDateTime: '2026:07:20 09:30:00',
          exifOffset: '+00:00',
          lat: latBase,
          lon: startLon,
        );
        final p2 = _buildExifJpeg(
          exifDateTime: '2026:07:20 09:31:00',
          exifOffset: '+00:00',
          lat: latBase + 15.0 / 111320.0,
          lon: startLon,
        );
        final p3 = _buildExifJpeg(
          exifDateTime: '2026:07:20 09:32:00',
          exifOffset: '+00:00',
          lat: latBase + 30.0 / 111320.0,
          lon: startLon,
        );
        final pFar = _buildExifJpeg(
          exifDateTime: '2026:07:20 10:30:00',
          exifOffset: '+00:00',
          lat: startLat + 2500.0 / 111320.0,
          lon: startLon,
        );

        final items = <({String name, Uint8List bytes})>[
          (name: 'p1.jpg', bytes: p1),
          (name: 'p2.jpg', bytes: p2),
          (name: 'p3.jpg', bytes: p3),
          (name: 'far.jpg', bytes: pFar),
        ];

        final proposals = await PostTourHighlightScanner.scan(
          candidates: items,
          readBytes: (i) async => i.bytes,
          fileNameOf: (i) => i.name,
          startedAt: startedAt,
          endedAt: endedAt,
          trackPoints: trackPoints,
          trackElevations: trackElevations,
        );

        expect(proposals, hasLength(2));
        expect(proposals[0].photos.map((p) => p.fileName), [
          'p1.jpg',
          'p2.jpg',
          'p3.jpg',
        ]);
        expect(proposals[1].photos.map((p) => p.fileName), ['far.jpg']);
      },
    );

    test(
      'prepareStrippedBytes strips GPS and timestamp EXIF metadata via stripTourPhotoBytes',
      () async {
        final raw = _buildExifJpeg(
          width: 1600,
          height: 1200,
          exifDateTime: '2026:07:20 10:00:00',
          exifOffset: '+00:00',
          lat: startLat + 2000.0 / 111320.0,
          lon: startLon,
        );
        final proposals = await PostTourHighlightScanner.scan(
          candidates: [(name: 'pano.jpg', bytes: raw)],
          readBytes: (i) async => i.bytes,
          fileNameOf: (i) => i.name,
          startedAt: startedAt,
          endedAt: endedAt,
          trackPoints: trackPoints,
          trackElevations: trackElevations,
        );
        expect(proposals, hasLength(1));

        final stripped = await proposals.single.photos.single
            .prepareStrippedBytes();
        final tags = await readExifFromBytes(stripped);
        expect(
          tags.keys.where((k) => k.startsWith('GPS') || k.contains('DateTime')),
          isEmpty,
        );
        final decoded = img.decodeImage(stripped)!;
        expect(decoded.width, 1280);
        expect(decoded.height, 960);
      },
    );
  });

  group('PostTourHighlightWizardSheet', () {
    testWidgets(
      'validates min 4-word tip, allows category choice, and publishes with stripped EXIF bytes',
      (tester) async {
        final raw = _buildExifJpeg(
          exifDateTime: '2026:07:20 11:00:00',
          exifOffset: '+00:00',
          lat: startLat + 2000.0 / 111320.0,
          lon: startLon,
        );
        final proposals = await PostTourHighlightScanner.scan(
          candidates: [(name: 'spring.jpg', bytes: raw)],
          readBytes: (i) async => i.bytes,
          fileNameOf: (i) => i.name,
          startedAt: startedAt,
          endedAt: endedAt,
          trackPoints: trackPoints,
          trackElevations: trackElevations,
        );
        final fakeRepo = _FakeOfflineRepository();

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              expeditionBatteryModeProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              localizationsDelegates: const [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              theme: ThemeData(extensions: const [OutdoorTokens.light()]),
              home: Scaffold(
                body: PostTourHighlightWizardSheet(
                  trailId: 'trail-bucegi-1',
                  proposals: proposals,
                  repository: fakeRepo,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('ro'));

        // Too-short tip (< 4 words) shows validation error and does not publish.
        await tester.enterText(
          find.byKey(const ValueKey('post-tour-tip-input-0')),
          'Izvor rece',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('post-tour-publish-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('post-tour-publish-btn')));
        await tester.pumpAndSettle();

        expect(find.text(l10n.trailHighlightTipTooShort), findsOneWidget);
        expect(fakeRepo.addedHighlights, isEmpty);

        // Select Spring category and enter >= 4 words tip.
        await tester.ensureVisible(
          find.byKey(const ValueKey('post-tour-cat-0-spring')),
        );
        await tester.tap(find.byKey(const ValueKey('post-tour-cat-0-spring')));
        await tester.enterText(
          find.byKey(const ValueKey('post-tour-tip-input-0')),
          'Izvorul curge puternic chiar lângă potecă.',
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('post-tour-publish-btn')),
        );
        await tester.tap(find.byKey(const ValueKey('post-tour-publish-btn')));
        await tester.pump();
        await tester.runAsync(() async {
          for (var i = 0; i < 100 && fakeRepo.uploadedPhotos.isEmpty; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        });
        await tester.pumpAndSettle();

        expect(fakeRepo.addedHighlights, hasLength(1));
        expect(fakeRepo.addedHighlights.single.category, HighlightCategory.spring);
        expect(
          fakeRepo.addedHighlights.single.tip,
          'Izvorul curge puternic chiar lângă potecă.',
        );
        expect(fakeRepo.uploadedPhotos, hasLength(1));
        expect(fakeRepo.uploadedPhotos.single.capturedMonth, 7);
        final uploadedExif = await readExifFromBytes(
          fakeRepo.uploadedPhotos.single.photoBytes,
        );
        expect(
          uploadedExif.keys.where(
            (k) => k.startsWith('GPS') || k.contains('DateTime'),
          ),
          isEmpty,
        );
      },
    );

    testWidgets(
      'TourDoneScreen shows compact postTourHighlights card when <=50m EXIF candidates exist',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync('tour_done_hl_');
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });

        final nearBytes = _buildExifJpeg(
          exifDateTime: '2026:07:20 10:00:00',
          exifOffset: '+00:00',
          lat: startLat + 1000.0 / 111320.0,
          lon: startLon,
        );
        final farBytes = _buildExifJpeg(
          exifDateTime: '2026:07:20 11:00:00',
          exifOffset: '+00:00',
          lat: startLat + 1000.0 / 111320.0,
          lon: startLon + 300.0 / (111320.0 * 0.70215),
        );
        final nearFile = File('${tempDir.path}/near.jpg')
          ..writeAsBytesSync(nearBytes);
        final farFile = File('${tempDir.path}/far.jpg')
          ..writeAsBytesSync(farBytes);

        final endLat = startLat + 5000.0 / 111320.0;
        final gpxXml = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test">
  <trk><trkseg>
    <trkpt lat="$startLat" lon="$startLon"><ele>1000</ele></trkpt>
    <trkpt lat="$endLat" lon="$startLon"><ele>1500</ele></trkpt>
  </trkseg></trk>
</gpx>''';

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tourPeakFinderProvider.overrideWithValue(
                OfflinePeakFinder.fromPeaks(const []),
              ),
              tourPhotoPickerProvider.overrideWithValue(
                () async => [XFile(nearFile.path), XFile(farFile.path)],
              ),
              tourPhotoReadBytesProvider.overrideWithValue(
                (file) async => File(file.path).readAsBytesSync(),
              ),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: TourDoneScreen(
                args: TourDoneArgs(
                  localId: 'local-hl-1',
                  originalTrailId: 'trail-bucegi-1',
                  trailName: 'Bucegi Loop',
                  stats: const NavigationStats(
                    distanceMeters: 5000,
                    elapsed: Duration(hours: 2),
                    elevationGainMeters: 500,
                    elevationLossMeters: 0,
                  ),
                  startedAt: startedAt,
                  endedAt: endedAt,
                  gpxData: gpxXml,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('tour-done-highlights-card')),
          findsNothing,
        );

        await tester.ensureVisible(
          find.byKey(const ValueKey('tour-done-add-photos')),
        );
        await tester.tap(find.byKey(const ValueKey('tour-done-add-photos')));
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('ro'));
        expect(
          find.byKey(const ValueKey('tour-done-highlights-card')),
          findsOneWidget,
        );
        expect(find.text(l10n.postTourHighlightsTitle), findsOneWidget);
        expect(
          find.text(l10n.postTourHighlightsSubtitle(1)),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'NavElevationPage mounts NavLiveClimbCard and NavUpcomingWaypointsRow when active',
      (tester) async {
        final now = DateTime.utc(2026, 7, 20);
        const navResponse = NavigateResponse(maneuvers: [], shape: []);
        final navProv = navigationProvider(navResponse);
        final statsProv = navigationStatsProvider(navResponse);
        final gpx = Gpx()
          ..trks = [
            Trk(
              trksegs: [
                Trkseg(
                  trkpts: [
                    Wpt(lat: 45.4, lon: 25.4, ele: 1000),
                    Wpt(lat: 45.41, lon: 25.4, ele: 1350),
                  ],
                ),
              ],
            ),
          ];
        final trail = Trail(
          id: 'trail-climb-1',
          name: 'Bucegi Climb',
          created: now,
          updated: now,
          expand: TrailExpand(gpx: gpx),
        );
        const segment = DetectedClimbSegment(
          index: 1,
          isDescent: false,
          startDistanceM: 200,
          endDistanceM: 1400,
          lengthM: 1200,
          elevationGainM: 320,
          avgGradePct: 12.5,
          maxGradePct: 18.0,
          score: 280,
          grade: ClimbDifficultyGrade.hard,
          points: [
            NavTrackPoint(
              lat: 45.4,
              lon: 25.4,
              ele: 1000,
              distanceM: 200,
              gradePct: 12.5,
            ),
            NavTrackPoint(
              lat: 45.41,
              lon: 25.4,
              ele: 1320,
              distanceM: 1400,
              gradePct: 12.5,
            ),
          ],
        );
        final progressNotifier = ValueNotifier<ActiveClimbProgress?>(
          const ActiveClimbProgress(
            segment: segment,
            climbIndex: 1,
            totalClimbs: 2,
            progress: 0.33,
            coveredDistanceM: 400,
            remainingAscentM: 210,
            remainingDistanceM: 800,
          ),
        );
        final waypointsNotifier = ValueNotifier<List<UpcomingWaypoint>>([
          UpcomingWaypoint(
            waypoint: Waypoint(
              id: 'wp-1',
              name: 'Refugiul Șaua Strunga',
              lat: 45.41,
              lon: 25.4,
              created: now,
              updated: now,
            ),
            distanceFromStartM: 1400,
            distanceAheadM: 800,
          ),
        ]);
        final liveTrack = ValueNotifier<double?>(600);
        final offTrailSpots = ValueNotifier<List<FlSpot>?>(null);
        UpcomingWaypoint? tappedWaypoint;
        addTearDown(() {
          progressNotifier.dispose();
          waypointsNotifier.dispose();
          liveTrack.dispose();
          offTrailSpots.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              expeditionBatteryModeProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: NavElevationPage(
                    isRecording: false,
                    trailAsync: AsyncData(trail),
                    navProviderInstance: navProv,
                    statsProviderInstance: statsProv,
                    liveTrackMeters: liveTrack,
                    offTrailChartSpots: offTrailSpots,
                    activeClimbProgressListenable: progressNotifier,
                    upcomingWaypointsListenable: waypointsNotifier,
                    onWaypointTap: (wp) => tappedWaypoint = wp,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('nav-live-climb-card')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('nav-upcoming-waypoints-row')),
          findsOneWidget,
        );
        await tester.ensureVisible(
          find.byKey(const ValueKey('nav-upcoming-waypoint-0')),
        );
        await tester.tap(find.byKey(const ValueKey('nav-upcoming-waypoint-0')));
        await tester.pump();
        expect(tappedWaypoint?.waypoint.id, 'wp-1');

        // Clearing active climb leaves standalone NavUpcomingWaypointsRow.
        progressNotifier.value = null;
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('nav-live-climb-card')), findsNothing);
        expect(
          find.byKey(const ValueKey('nav-upcoming-waypoints-row')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'NavStatsSheet wires turn-wake chip and postTourPinHighlightButton',
      (tester) async {
        const navResponse = NavigateResponse(maneuvers: [], shape: []);
        final navProv = navigationProvider(navResponse);
        final statsProv = navigationStatsProvider(navResponse);
        final sheetController = DraggableScrollableController();
        final hikers = ValueNotifier<int?>(0);
        final power = ValueNotifier<MountainPowerState>(
          MountainPowerState.movingActive,
        );
        final farPreview = ValueNotifier<double?>(null);
        final offTrail = ValueNotifier<OffTrailRerouteResult?>(null);
        final gpsSignal = ValueNotifier<GpsSignalState>(GpsSignalState.good);
        final gpsAcc = ValueNotifier<double>(6.0);
        final accessLoading = ValueNotifier<bool>(false);
        final eta = ValueNotifier<EtaSnapshot?>(null);
        final solar = ValueNotifier<TrailSolarForecast?>(null);
        final liveTrack = ValueNotifier<double?>(null);
        final offSpots = ValueNotifier<List<FlSpot>?>(null);
        final timeoutMode = ValueNotifier<ScreenTimeoutMode>(
          ScreenTimeoutMode.wakeForTurns,
        );
        var wakeToggled = false;
        var pinTapped = false;
        addTearDown(() {
          sheetController.dispose();
          hikers.dispose();
          power.dispose();
          farPreview.dispose();
          offTrail.dispose();
          gpsSignal.dispose();
          gpsAcc.dispose();
          accessLoading.dispose();
          eta.dispose();
          solar.dispose();
          liveTrack.dispose();
          offSpots.dispose();
          timeoutMode.dispose();
        });

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              unitProvider.overrideWithValue('metric'),
              expeditionBatteryModeProvider.overrideWithValue(false),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Builder(
                builder: (sheetCtx) => Scaffold(
                  body: Stack(
                    children: [
                      NavStatsSheet(
                        sheetController: sheetController,
                        sheetMinSize: 0.25,
                        statsSnapSize: 0.45,
                        elevationSheetSize: 0.65,
                        sheetAtElevationSize: false,
                        showingElevation: false,
                        isRecording: false,
                        unit: 'metric',
                        isRo: true,
                        trailAsync: const AsyncLoading(),
                        navProviderInstance: navProv,
                        statsProviderInstance: statsProv,
                        activeHikersListenable: hikers,
                        powerStateListenable: power,
                        farPreviewDistanceListenable: farPreview,
                        offTrailListenable: offTrail,
                        gpsSignalStateListenable: gpsSignal,
                        effectiveGpsAccuracyListenable: gpsAcc,
                        accessRouteLoadingListenable: accessLoading,
                        etaListenable: eta,
                        solarForecastListenable: solar,
                        liveTrackMeters: liveTrack,
                        offTrailChartSpots: offSpots,
                        showingAccessRoute: false,
                        onToggleAccessRoute: () {},
                        onSnoozeOffTrail: () {},
                        screenTimeoutModeListenable: timeoutMode,
                        onToggleScreenTimeoutMode: () => wakeToggled = true,
                        onPinHighlight: () => pinTapped = true,
                        onOpenMenu: () {
                          showNavMenuSheet(
                            sheetCtx,
                            onAlerts: () => wakeToggled = true,
                            onAddWaypoint: () => pinTapped = true,
                          );
                        },
                      ),
                      Positioned(
                        top: 8,
                        left: 8,
                        child: NavStatusStrip(
                          powerStateListenable: power,
                          farPreviewDistanceListenable: farPreview,
                          offTrailListenable: offTrail,
                          gpsSignalStateListenable: gpsSignal,
                          effectiveGpsAccuracyListenable: gpsAcc,
                          accessRouteLoadingListenable: accessLoading,
                          showingAccessRoute: false,
                          unit: 'metric',
                          isRo: true,
                          onToggleAccessRoute: () {},
                          onSnoozeOffTrail: () {},
                          screenTimeoutModeListenable: timeoutMode,
                          onToggleScreenTimeoutMode: () => wakeToggled = true,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Turn-wake chip works via NavStatusStrip.
        expect(find.byKey(const ValueKey('nav-turn-wake-chip')), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('nav-turn-wake-chip')));
        await tester.pump();
        expect(wakeToggled, isTrue);

        // NavStatsSheet -> "…" opens D02 NavMenuSheet wiring Alerte & Adaugă un punct.
        wakeToggled = false;
        await tester.tap(find.byKey(const ValueKey('nav-menu-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('nav-menu-alerts')));
        await tester.pumpAndSettle();
        expect(wakeToggled, isTrue);

        await tester.tap(find.byKey(const ValueKey('nav-menu-btn')));
        await tester.pumpAndSettle();
        final pinBtn = find.byKey(const ValueKey('nav-menu-add-point'));
        expect(pinBtn, findsOneWidget);
        await tester.tap(pinBtn);
        await tester.pumpAndSettle();
        expect(pinTapped, isTrue);
      },
    );
  });
}
