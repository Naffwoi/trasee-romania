import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/navigation/nav_live_climb_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/waypoint.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/navigation/climb_segment_detector.dart';
import 'package:hiiko/util/navigation/eta_calculator.dart' show NavTrackPoint;

List<NavTrackPoint> _buildSegmentedProfile(
  List<({double distanceM, double ele})> keyframes, {
  double stepM = 50.0,
}) {
  assert(keyframes.length >= 2);
  final points = <NavTrackPoint>[];
  for (var seg = 0; seg < keyframes.length - 1; seg++) {
    final a = keyframes[seg];
    final b = keyframes[seg + 1];
    final span = b.distanceM - a.distanceM;
    final steps = (span / stepM).ceil().clamp(1, 10000);
    final gradePct = span > 0 ? ((b.ele - a.ele) / span) * 100.0 : 0.0;
    final startIdx = seg == 0 ? 0 : 1;
    for (var i = startIdx; i <= steps; i++) {
      final t = i / steps;
      final d = a.distanceM + span * t;
      final ele = a.ele + (b.ele - a.ele) * t;
      points.add(
        NavTrackPoint(
          lat: 45.4 + d / 111320.0,
          lon: 25.5,
          ele: ele,
          distanceM: d,
          gradePct: i == 0 ? 0.0 : gradePct,
        ),
      );
    }
  }
  return points;
}

Waypoint _makeWaypoint({
  required String id,
  required String name,
  required double distanceFromStart,
  FaIconData icon = FontAwesomeIcons.droplet,
}) {
  final now = DateTime.utc(2026, 11, 24);
  return Waypoint(
    id: id,
    name: name,
    lat: 45.4,
    lon: 25.5,
    distanceFromStart: distanceFromStart,
    icon: icon,
    created: now,
    updated: now,
  );
}

Widget _wrapApp(
  Widget child, {
  Locale locale = const Locale('ro'),
  OutdoorTokens tokens = const OutdoorTokens.light(),
  Brightness brightness = Brightness.light,
}) {
  return MaterialApp(
    locale: locale,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    theme: ThemeData(
      brightness: brightness,
      extensions: <ThemeExtension<dynamic>>[tokens],
    ),
    home: Scaffold(body: SingleChildScrollView(child: child)),
  );
}

void main() {
  group('ClimbSegmentDetector.detect', () {
    test('returns empty list for empty or single-point input', () {
      expect(ClimbSegmentDetector.detect(const []), isEmpty);
      expect(
        ClimbSegmentDetector.detect(const [
          NavTrackPoint(
            lat: 45.4,
            lon: 25.5,
            ele: 500,
            distanceM: 0,
            gradePct: 0,
          ),
        ]),
        isEmpty,
      );
    });

    test(
      'ignores 250m +35m bump and merges 1800m +210m climb split by 90m flat terrace into one hard climb',
      () {
        // Bump: 200m..450m (250m, +35m) -> ignored (<400m & <80m)
        // Main climb: 1000m..1855m (+105m), 1855m..1945m (90m flat), 1945m..2800m (+105m)
        // Total main climb: length = 1800m, gain = 210m, avgGrade ≈ 11.67%, score ≈ 71.7k -> hard.
        final points = _buildSegmentedProfile(const [
          (distanceM: 0, ele: 500),
          (distanceM: 200, ele: 500),
          (distanceM: 450, ele: 535),
          (distanceM: 600, ele: 535),
          (distanceM: 1000, ele: 535),
          (distanceM: 1855, ele: 640),
          (distanceM: 1945, ele: 640),
          (distanceM: 2800, ele: 745),
          (distanceM: 3200, ele: 745),
        ]);

        final climbs = ClimbSegmentDetector.detect(points);

        expect(climbs, hasLength(1));
        final climb = climbs.single;
        expect(climb.index, 1);
        expect(climb.isDescent, isFalse);
        expect(climb.startDistanceM, closeTo(1000.0, 1.0));
        expect(climb.endDistanceM, closeTo(2800.0, 1.0));
        expect(climb.lengthM, closeTo(1800.0, 1.0));
        expect(climb.elevationGainM, closeTo(210.0, 0.5));
        expect(climb.avgGradePct, closeTo(11.67, 0.2));
        expect(climb.maxGradePct, greaterThanOrEqualTo(climb.avgGradePct));
        expect(climb.score, inInclusiveRange(65000.0, 78000.0));
        expect(climb.grade, ClimbDifficultyGrade.hard);
      },
    );

    test(
      'merges short dip (<20m descent AND <150m gap) but splits deeper (>=20m) or wider (>=150m) gaps',
      () {
        // Climb A: 0..600 (+60m), tiny dip 600..700 (-10m, 100m gap), 700..1300 (+70m) -> merged!
        // Wide plateau: 1300..1500 (200m flat >= 150m) -> splits!
        // Climb B: 1500..2100 (+85m)
        // Deep drop: 2100..2200 (-25m >= 20m, 100m gap) -> splits!
        // Climb C: 2200..2900 (+90m)
        final points = _buildSegmentedProfile(const [
          (distanceM: 0, ele: 500),
          (distanceM: 600, ele: 560),
          (distanceM: 700, ele: 550),
          (distanceM: 1300, ele: 620),
          (distanceM: 1500, ele: 620),
          (distanceM: 2100, ele: 705),
          (distanceM: 2200, ele: 680),
          (distanceM: 2900, ele: 770),
        ]);

        final climbs = ClimbSegmentDetector.detect(points);

        expect(climbs, hasLength(3));
        expect(climbs[0].index, 1);
        expect(climbs[0].startDistanceM, closeTo(0.0, 1.0));
        expect(climbs[0].endDistanceM, closeTo(1300.0, 1.0));
        expect(climbs[1].index, 2);
        expect(climbs[1].startDistanceM, closeTo(1500.0, 1.0));
        expect(climbs[1].endDistanceM, closeTo(2100.0, 1.0));
        expect(climbs[2].index, 3);
        expect(climbs[2].startDistanceM, closeTo(2200.0, 1.0));
        expect(climbs[2].endDistanceM, closeTo(2900.0, 1.0));
      },
    );

    test(
      'filters out long shallow slopes (<5% avgGradePct) and classifies all 4 difficulty grades',
      () {
        final points = _buildSegmentedProfile(const [
          // Shallow false-flat: 2500m with +90m (3.6% >= 3% seq, but < 5% avg) -> ignored
          (distanceM: 0, ele: 500),
          (distanceM: 2500, ele: 590),
          (distanceM: 2700, ele: 590),
          // Easy: 800m, +80m (10% -> 800 * 10^1.5 ≈ 25.3k? Wait: 800m, +48m < 80m;
          // Use 1500m, +80m -> avg 5.33%, score = 1500 * 5.33^1.5 ≈ 18.4k -> moderate.
          // To get easy (<15000): 900m, +80m -> avg 8.89%, 900 * 8.89^1.5 ≈ 23.8k.
          // Wait: 800m, +80m -> 25.3k; 400m, +80m -> 400 * 20^1.5 = 35.7k.
          // Actually min gain is 80m & min grade 5%: minimum possible score at 80m gain & 1600m is 1600*5^1.5 = 17,888?
          // Wait: for lengthM = 1000, gain = 80 -> grade = 8%, score = 1000 * 8^1.5 = 22,627.
          // For easy (<15000): e.g. 500m, +80m -> grade=16%, 500*64=32k.
          // Let's check: length * (gain/length*100)^1.5 = gain^1.5 * 1000 / length^0.5!
          // So at gain=80, score = 715541 / sqrt(length). For <15000, length > 2275, then avgGrade < 3.5%!
          // Wait: check classifyScore directly as well!
          (distanceM: 4200, ele: 670), // 1500m, +80m -> moderate
          (distanceM: 4500, ele: 670),
          (distanceM: 6300, ele: 880), // 1800m, +210m -> hard
          (distanceM: 6600, ele: 880),
          (distanceM: 11600, ele: 1380), // 5000m, +500m (10%) -> score 158k -> alpine
        ]);

        final climbs = ClimbSegmentDetector.detect(points);
        expect(climbs, hasLength(3));
        expect(climbs[0].grade, ClimbDifficultyGrade.moderate);
        expect(climbs[1].grade, ClimbDifficultyGrade.hard);
        expect(climbs[2].grade, ClimbDifficultyGrade.alpine);

        expect(
          ClimbSegmentDetector.classifyScore(14999.9),
          ClimbDifficultyGrade.easy,
        );
        expect(
          ClimbSegmentDetector.classifyScore(15000.0),
          ClimbDifficultyGrade.moderate,
        );
        expect(
          ClimbSegmentDetector.classifyScore(44999.9),
          ClimbDifficultyGrade.moderate,
        );
        expect(
          ClimbSegmentDetector.classifyScore(45000.0),
          ClimbDifficultyGrade.hard,
        );
        expect(
          ClimbSegmentDetector.classifyScore(109999.9),
          ClimbDifficultyGrade.hard,
        );
        expect(
          ClimbSegmentDetector.classifyScore(110000.0),
          ClimbDifficultyGrade.alpine,
        );
      },
    );

    test('detects descents when includeDescents is true', () {
      final points = _buildSegmentedProfile(const [
        (distanceM: 0, ele: 500),
        (distanceM: 1200, ele: 650), // Climb 1: 1200m, +150m
        (distanceM: 1500, ele: 650), // Flat
        (distanceM: 2700, ele: 470), // Descent 1: 1200m, -180m
      ]);

      final climbsOnly = ClimbSegmentDetector.detect(points);
      expect(climbsOnly, hasLength(1));
      expect(climbsOnly.single.isDescent, isFalse);

      final withDescents = ClimbSegmentDetector.detect(
        points,
        includeDescents: true,
      );
      expect(withDescents, hasLength(2));
      expect(withDescents[0].index, 1);
      expect(withDescents[0].isDescent, isFalse);
      expect(withDescents[1].index, 2);
      expect(withDescents[1].isDescent, isTrue);
      expect(withDescents[1].elevationGainM, closeTo(180.0, 0.5));
      expect(withDescents[1].avgGradePct, closeTo(15.0, 0.2));
    });
  });

  group('ClimbSegmentDetector.activeClimbAt', () {
    test(
      'returns null outside climbs and accurate progress, remainingAscentM, remainingDistanceM on climb 2 of 3',
      () {
        final points = _buildSegmentedProfile(const [
          (distanceM: 0, ele: 500),
          (distanceM: 1000, ele: 600), // Climb 1: 0..1000 (+100)
          (distanceM: 1400, ele: 600),
          (distanceM: 2400, ele: 720), // Climb 2: 1400..2400 (+120)
          (distanceM: 2800, ele: 720),
          (distanceM: 3800, ele: 840), // Climb 3: 2800..3800 (+120)
        ]);
        final climbs = ClimbSegmentDetector.detect(points);
        expect(climbs, hasLength(3));

        expect(ClimbSegmentDetector.activeClimbAt(climbs, 1200.0), isNull);

        final active = ClimbSegmentDetector.activeClimbAt(climbs, 1900.0);
        expect(active, isNotNull);
        expect(active!.climbIndex, 2);
        expect(active.totalClimbs, 3);
        expect(active.progress, closeTo(0.5, 0.01));
        expect(active.remainingDistanceM, closeTo(500.0, 0.5));
        expect(active.remainingAscentM, closeTo(60.0, 1.0));
      },
    );
  });

  group('ClimbSegmentDetector.evaluateAutoSwitch', () {
    final points = _buildSegmentedProfile(const [
      (distanceM: 0, ele: 500),
      (distanceM: 1000, ele: 620), // index 1: climb
      (distanceM: 1300, ele: 620),
      (distanceM: 2300, ele: 500), // index 2: descent
      (distanceM: 2600, ele: 500),
      (distanceM: 3600, ele: 620), // index 3: climb
    ]);
    final segments = ClimbSegmentDetector.detect(points, includeDescents: true);

    test('off mode never triggers auto-open', () {
      final triggered = <int>{};
      final res = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.off,
        segments,
        400.0,
        triggered,
      );
      expect(res.shouldOpenClimbView, isFalse);
      expect(res.triggeredSegment, isNull);
    });

    test('climbsOnly triggers once per climb and ignores descents', () {
      final triggered = <int>{};

      // Entering climb #1 -> triggers
      final r1 = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.climbsOnly,
        segments,
        200.0,
        triggered,
      );
      expect(r1.shouldOpenClimbView, isTrue);
      expect(r1.triggeredSegment?.index, 1);
      triggered.add(r1.triggeredSegment!.index);

      // Staying inside climb #1 -> does not re-trigger
      final r1Repeat = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.climbsOnly,
        segments,
        650.0,
        triggered,
      );
      expect(r1Repeat.shouldOpenClimbView, isFalse);

      // Entering descent #2 -> ignored on climbsOnly
      final r2 = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.climbsOnly,
        segments,
        1600.0,
        triggered,
      );
      expect(r2.shouldOpenClimbView, isFalse);
      expect(r2.triggeredSegment, isNull);

      // Entering climb #3 -> triggers once
      final r3 = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.climbsOnly,
        segments,
        2900.0,
        triggered,
      );
      expect(r3.shouldOpenClimbView, isTrue);
      expect(r3.triggeredSegment?.index, 3);
    });

    test('both mode triggers once for climbs AND once for descents', () {
      final triggered = <int>{};

      final rDescent = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.both,
        segments,
        1600.0,
        triggered,
      );
      expect(rDescent.shouldOpenClimbView, isTrue);
      expect(rDescent.triggeredSegment?.index, 2);
      expect(rDescent.triggeredSegment?.isDescent, isTrue);
      triggered.add(rDescent.triggeredSegment!.index);

      final rDescentRepeat = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.both,
        segments,
        2000.0,
        triggered,
      );
      expect(rDescentRepeat.shouldOpenClimbView, isFalse);
    });
  });

  group('ClimbSegmentDetector.upcomingWaypointsAhead', () {
    test('returns up to 3 sorted upcoming waypoints ahead of alongTrackM', () {
      final waypoints = [
        _makeWaypoint(id: 'w0', name: 'Passed', distanceFromStart: 400.0),
        _makeWaypoint(id: 'w3', name: 'Peak', distanceFromStart: 2500.0),
        _makeWaypoint(id: 'w1', name: 'Spring', distanceFromStart: 1100.0),
        _makeWaypoint(id: 'w4', name: 'Refuge', distanceFromStart: 3200.0),
        _makeWaypoint(id: 'w2', name: 'Pass', distanceFromStart: 1850.0),
        Waypoint(
          id: 'w_null',
          name: 'Unknown',
          lat: 45.4,
          lon: 25.5,
          distanceFromStart: null,
          created: DateTime.utc(2026, 11, 24),
          updated: DateTime.utc(2026, 11, 24),
        ),
      ];

      final upcoming = ClimbSegmentDetector.upcomingWaypointsAhead(
        waypoints,
        900.0,
      );

      expect(upcoming, hasLength(3));
      expect(upcoming[0].waypoint.name, 'Spring');
      expect(upcoming[0].distanceAheadM, closeTo(200.0, 0.1));
      expect(upcoming[1].waypoint.name, 'Pass');
      expect(upcoming[1].distanceAheadM, closeTo(950.0, 0.1));
      expect(upcoming[2].waypoint.name, 'Peak');
      expect(upcoming[2].distanceAheadM, closeTo(1600.0, 0.1));
    });
  });

  group('NavLiveClimbCard & NavUpcomingWaypointsRow', () {
    testWidgets(
      'renders climb label, remaining ascent, sparkline, difficulty color, and <=3 upcoming waypoints',
      (tester) async {
        final points = _buildSegmentedProfile(const [
          (distanceM: 0, ele: 500),
          (distanceM: 1000, ele: 600),
          (distanceM: 1400, ele: 600),
          (distanceM: 3200, ele: 810), // Climb 2 of 3
          (distanceM: 3500, ele: 810),
          (distanceM: 4300, ele: 910),
        ]);
        final climbs = ClimbSegmentDetector.detect(points);
        final progress = ClimbSegmentDetector.activeClimbAt(climbs, 2300.0)!;
        final waypoints = [
          UpcomingWaypoint(
            waypoint: _makeWaypoint(
              id: '1',
              name: 'Izvorul Rece',
              distanceFromStart: 2550,
              icon: FontAwesomeIcons.droplet,
            ),
            distanceFromStartM: 2550,
            distanceAheadM: 250,
          ),
          UpcomingWaypoint(
            waypoint: _makeWaypoint(
              id: '2',
              name: 'Șaua Caprei',
              distanceFromStart: 3200,
              icon: FontAwesomeIcons.mountain,
            ),
            distanceFromStartM: 3200,
            distanceAheadM: 900,
          ),
          UpcomingWaypoint(
            waypoint: _makeWaypoint(
              id: '3',
              name: 'Cabana Bâlea',
              distanceFromStart: 4400,
              icon: FontAwesomeIcons.house,
            ),
            distanceFromStartM: 4400,
            distanceAheadM: 2100,
          ),
          UpcomingWaypoint(
            waypoint: _makeWaypoint(
              id: '4',
              name: 'Extra hidden',
              distanceFromStart: 5000,
              icon: FontAwesomeIcons.flag,
            ),
            distanceFromStartM: 5000,
            distanceAheadM: 2700,
          ),
        ];

        await tester.pumpWidget(
          _wrapApp(
            NavLiveClimbCard(
              progress: progress,
              upcomingWaypoints: waypoints,
            ),
            locale: const Locale('ro'),
          ),
        );

        expect(find.byKey(const ValueKey('nav-live-climb-card')), findsOneWidget);
        expect(find.byKey(const ValueKey('nav-live-climb-sparkline')), findsOneWidget);
        expect(find.byKey(const ValueKey('nav-upcoming-waypoints-row')), findsOneWidget);
        expect(find.text('Urcarea 2 din 3'), findsOneWidget);
        expect(find.text('Rămas de urcat: +105 m'), findsOneWidget);
        expect(find.text('Puncte următoare'), findsOneWidget);
        expect(find.textContaining('Izvorul Rece'), findsOneWidget);
        expect(find.textContaining('Șaua Caprei'), findsOneWidget);
        expect(find.textContaining('Cabana Bâlea'), findsOneWidget);
        expect(find.textContaining('Extra hidden'), findsNothing);
      },
    );

    testWidgets('uses OutdoorTokens difficulty colors and fits 320px at 1.3x text scale', (tester) async {
      const sunTokens = OutdoorTokens.sun();
      expect(
        climbDifficultyColor(ClimbDifficultyGrade.easy, sunTokens),
        sunTokens.statusSafe,
      );
      expect(
        climbDifficultyColor(ClimbDifficultyGrade.moderate, sunTokens),
        sunTokens.statusInfo,
      );
      expect(
        climbDifficultyColor(ClimbDifficultyGrade.hard, sunTokens),
        sunTokens.statusWarning,
      );
      expect(
        climbDifficultyColor(ClimbDifficultyGrade.alpine, sunTokens),
        sunTokens.statusDanger,
      );

      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      const segment = DetectedClimbSegment(
        index: 1,
        startDistanceM: 0,
        endDistanceM: 4200,
        lengthM: 4200,
        elevationGainM: 520,
        avgGradePct: 12.4,
        maxGradePct: 22.0,
        score: 183000,
        grade: ClimbDifficultyGrade.alpine,
        isDescent: false,
      );
      const progress = ActiveClimbProgress(
        segment: segment,
        climbIndex: 1,
        totalClimbs: 2,
        progress: 0.4,
        remainingDistanceM: 2520,
        remainingAscentM: 312,
        coveredDistanceM: 1680,
      );

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(1.3),
          ),
          child: _wrapApp(
            NavLiveClimbCard(
              progress: progress,
              upcomingWaypoints: [
                UpcomingWaypoint(
                  waypoint: _makeWaypoint(
                    id: '1',
                    name: 'Cabana cu nume foarte lung pe creastă',
                    distanceFromStart: 2500,
                  ),
                  distanceFromStartM: 2500,
                  distanceAheadM: 820,
                ),
              ],
            ),
            locale: const Locale('en'),
            tokens: sunTokens,
          ),
        ),
      );

      expect(find.text('Climb 1 of 2'), findsOneWidget);
      expect(find.text('Ascent left: +312 m'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'hides NavUpcomingWaypointsRow when empty and renders descent + dark tokens cleanly',
      (tester) async {
        const darkTokens = OutdoorTokens.dark();
        const segment = DetectedClimbSegment(
          index: 1,
          startDistanceM: 0,
          endDistanceM: 1200,
          lengthM: 1200,
          elevationGainM: 180,
          avgGradePct: 15.0,
          maxGradePct: 20.0,
          score: 69713,
          grade: ClimbDifficultyGrade.hard,
          isDescent: true,
        );
        const progress = ActiveClimbProgress(
          segment: segment,
          climbIndex: 1,
          totalClimbs: 1,
          progress: 0.25,
          remainingDistanceM: 900,
          remainingAscentM: 135,
          coveredDistanceM: 300,
        );
        var tapped = 0;

        await tester.pumpWidget(
          _wrapApp(
            NavLiveClimbCard(
              progress: progress,
              onTap: () => tapped++,
            ),
            locale: const Locale('en'),
            tokens: darkTokens,
            brightness: Brightness.dark,
          ),
        );

        expect(find.byKey(const ValueKey('nav-upcoming-waypoints-row')), findsNothing);
        expect(find.textContaining('-15.0%'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('nav-live-climb-card')));
        expect(tapped, 1);
      },
    );
  });

  group('ClimbSegmentDetector.detectFromGpx', () {
    test('extracts smoothed track points from GPX and detects climb', () {
      // Build a 1.6 km climb (+180m) along latitude with 50m point spacing.
      final trkpts = <Wpt>[];
      for (var i = 0; i <= 32; i++) {
        final distM = i * 50.0;
        trkpts.add(
          Wpt(
            lat: 45.4 + distM / 111320.0,
            lon: 25.5,
            ele: 600.0 + i * (180.0 / 32.0),
          ),
        );
      }
      final gpx = Gpx()
        ..trks = [
          Trk(trksegs: [Trkseg(trkpts: trkpts)]),
        ];

      final climbs = ClimbSegmentDetector.detectFromGpx(gpx);
      expect(climbs, hasLength(1));
      expect(climbs.single.elevationGainM, greaterThan(165.0));
      expect(climbs.single.lengthM, greaterThan(1400.0));
    });

    test('evaluateAutoSwitch works cleanly with unmodifiable triggered set', () {
      final points = _buildSegmentedProfile(const [
        (distanceM: 0, ele: 500),
        (distanceM: 1000, ele: 620),
      ]);
      final climbs = ClimbSegmentDetector.detect(points);
      final res = ClimbSegmentDetector.evaluateAutoSwitch(
        ClimbsAutoSwitchMode.climbsOnly,
        climbs,
        300.0,
        const <int>{},
      );
      expect(res.shouldOpenClimbView, isTrue);
      expect(res.triggeredSegment?.index, 1);
    });
  });
}
