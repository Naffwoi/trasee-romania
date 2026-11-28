import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:image_picker/image_picker.dart';
import 'package:hiiko/components/trail/page/review_fields.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/route/trail_auto_matcher.dart';
import 'package:hiiko/util/route/trail_completion_verifier.dart';

class _RecordingTourPublish extends TourPublish {
  _RecordingTourPublish({this.outcome = PublishOutcome.sent});

  final PublishOutcome outcome;
  final List<TourPublishRequest> requests = [];

  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  @override
  Future<PublishOutcome> publishTour(TourPublishRequest r) async {
    requests.add(r);
    return outcome;
  }
}

const String _omuGpx = '''<?xml version="1.0" encoding="UTF-8"?>
<gpx version="1.1" creator="test">
  <trk><trkseg>
    <trkpt lat="45.4100" lon="25.4500"><ele>1800</ele></trkpt>
    <trkpt lat="45.44582" lon="25.45632"><ele>2503</ele></trkpt>
  </trkseg></trk>
</gpx>''';

final OfflinePeakFinder _testPeakFinder = OfflinePeakFinder.fromPeaks(const [
  PeakEntryModel(
    id: 1,
    name: 'Vârful Omu',
    lat: 45.4458,
    lon: 25.4563,
    ele: 2505,
    prominenceM: 500,
    kind: 'peak',
  ),
]);

TourDoneArgs _makeArgs({String? originalTrailId = 'trail1234567890', String? gpxData = _omuGpx}) {
  return TourDoneArgs(
    localId: 'local-500-0',
    originalTrailId: originalTrailId,
    trailName: 'Bușteni – Vârful Omu',
    stats: const NavigationStats(
      distanceMeters: 12400,
      elapsed: Duration(hours: 4, minutes: 30),
      elevationGainMeters: 1420,
      elevationLossMeters: 300,
    ),
    startedAt: DateTime.utc(2026, 8, 15, 7, 0),
    endedAt: DateTime.utc(2026, 8, 15, 11, 30),
    gpxData: gpxData,
  );
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('tour_done_screen_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  File writeTinyJpeg(String name) {
    final image = img.Image(width: 64, height: 64);
    img.fill(image, color: img.ColorRgb8(60, 120, 90));
    final file = File('${tempDir.path}/$name')
      ..writeAsBytesSync(img.encodeJpg(image, quality: 80));
    return file;
  }

  Widget wrapScreen({
    required TourDoneArgs args,
    required _RecordingTourPublish fakePublish,
    AccountGateFn? accountGate,
    Future<List<XFile>> Function()? pickMultiPhotos,
  }) {
    return ProviderScope(
      overrides: [
        tourPublishProvider.overrideWith(() => fakePublish),
        tourPeakFinderProvider.overrideWithValue(_testPeakFinder),
        tourPhotoReadBytesProvider.overrideWithValue(
          (file) async => File(file.path).readAsBytesSync(),
        ),
        if (accountGate != null)
          accountGateProvider.overrideWithValue(accountGate),
        if (pickMultiPhotos != null)
          tourPhotoPickerProvider.overrideWithValue(pickMultiPhotos),
      ],
      child: MaterialApp(
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        locale: const Locale('ro'),
        home: TourDoneScreen(args: args),
      ),
    );
  }

  testWidgets(
    'navigated trail renders header, peak chip, stats, toggleable photo grid, ReviewFields, and publishes',
    (tester) async {
      final f1 = writeTinyJpeg('p1.jpg');
      final f2 = writeTinyJpeg('p2.jpg');
      final fakePublish = _RecordingTourPublish();

      await tester.pumpWidget(
        wrapScreen(
          args: _makeArgs(),
          fakePublish: fakePublish,
          accountGate: (_, _, _) async => true,
          pickMultiPhotos: () async => [XFile(f1.path), XFile(f2.path)],
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Felicitări!'), findsOneWidget);
      expect(find.text('Ai terminat tura'), findsOneWidget);
      expect(find.text('Bușteni – Vârful Omu'), findsOneWidget);
      expect(find.text('Ai urcat pe Vârful Omu · 2505 m'), findsOneWidget);

      expect(find.text('distanță'), findsOneWidget);
      expect(find.text('timp'), findsOneWidget);
      expect(find.text('metri urcați'), findsOneWidget);
      expect(find.text('12,4 km'), findsOneWidget);
      expect(find.text('4:30:00'), findsOneWidget);
      expect(find.text('1420'), findsOneWidget);

      expect(find.text('Pozele tale de pe traseu'), findsOneWidget);
      expect(find.text('Adaugă poze'), findsOneWidget);
      expect(
        find.text(
          'Le alegem după ora și locul turei. Locația exactă din poze nu se publică.',
        ),
        findsOneWidget,
      );
      expect(find.byType(ReviewFields), findsOneWidget);

      // Add photos and toggle second photo off.
      await tester.ensureVisible(find.text('Adaugă poze'));
      await tester.tap(find.text('Adaugă poze'));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('tour-photo-tile-0')), findsOneWidget);
      expect(find.byKey(const ValueKey('tour-photo-tile-1')), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('tour-photo-tile-1')));
      await tester.tap(find.byKey(const ValueKey('tour-photo-tile-1')));
      await tester.pumpAndSettle();

      // Rate 5 stars & enter tip.
      await tester.ensureVisible(find.byKey(const ValueKey('review-star-5')));
      await tester.tap(find.byKey(const ValueKey('review-star-5')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Marcaj bun'));
      await tester.tap(find.text('Marcaj bun'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Potecă uscată!');
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Publică în comunitate'));
      await tester.tap(find.text('Publică în comunitate'));
      await tester.pumpAndSettle();

      expect(fakePublish.requests, hasLength(1));
      final req = fakePublish.requests.single;
      expect(req.isPublic, isTrue);
      expect(req.localId, 'local-500-0');
      expect(req.originalTrailId, 'trail1234567890');
      expect(req.rating, 5);
      expect(req.conditions, {TrailCondition.markingGood});
      expect(req.tip, 'Potecă uscată!');
      expect(req.photos, [f1.path]);
    },
  );

  testWidgets('free recording hides ReviewFields', (tester) async {
    final fakePublish = _RecordingTourPublish();

    await tester.pumpWidget(
      wrapScreen(
        args: _makeArgs(originalTrailId: null, gpxData: null),
        fakePublish: fakePublish,
        accountGate: (_, _, _) async => true,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(ReviewFields), findsNothing);
    expect(find.textContaining('Ai urcat pe'), findsNothing);
  });

  testWidgets('guest tapping publish triggers requireAccount(AccountReason.publish)', (
    tester,
  ) async {
    final fakePublish = _RecordingTourPublish();
    AccountReason? capturedReason;

    await tester.pumpWidget(
      wrapScreen(
        args: _makeArgs(),
        fakePublish: fakePublish,
        accountGate: (_, _, reason) async {
          capturedReason = reason;
          return false;
        },
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Publică în comunitate'));
    await tester.tap(find.text('Publică în comunitate'));
    await tester.pumpAndSettle();

    expect(capturedReason, AccountReason.publish);
    expect(fakePublish.requests, isEmpty);
  });

  testWidgets('system back / PopScope triggers keep-private save so tour is never lost', (
    tester,
  ) async {
    final fakePublish = _RecordingTourPublish();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          tourPublishProvider.overrideWith(() => fakePublish),
          tourPeakFinderProvider.overrideWithValue(_testPeakFinder),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: TextButton(
                onPressed: () {
                  Navigator.of(ctx).push(
                    MaterialPageRoute<void>(
                      builder: (_) => TourDoneScreen(args: _makeArgs()),
                    ),
                  );
                },
                child: const Text('open-done'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('open-done'));
    await tester.pumpAndSettle();
    expect(find.text('Felicitări!'), findsOneWidget);

    // System back button triggers PopScope -> keep-private save and pops!
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(fakePublish.requests, hasLength(1));
    expect(fakePublish.requests.single.isPublic, isFalse);
    expect(find.text('open-done'), findsOneWidget);
  });

  testWidgets('EXIF photo window pre-selects only matching tour photos and shows count', (
    tester,
  ) async {
    File writeExifJpeg(String name, {required String dt, required double lat, required double lon}) {
      final image = img.Image(width: 64, height: 64);
      img.fill(image, color: img.ColorRgb8(80, 100, 140));
      image.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(dt);
      image.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii('+00:00');
      image.exif.gpsIfd[0x0001] = img.IfdValueAscii('N');
      final latDeg = lat.floor();
      final latMin = ((lat - latDeg) * 60).floor();
      final latSec = ((((lat - latDeg) * 60) - latMin) * 60 * 100).round();
      image.exif.gpsIfd[0x0002] = img.IfdValueRational(latDeg, 1)
        ..value.add(img.IfdValueRational(latMin, 1).value.first)
        ..value.add(img.IfdValueRational(latSec, 100).value.first);
      image.exif.gpsIfd[0x0003] = img.IfdValueAscii('E');
      final lonDeg = lon.floor();
      final lonMin = ((lon - lonDeg) * 60).floor();
      final lonSec = ((((lon - lonDeg) * 60) - lonMin) * 60 * 100).round();
      image.exif.gpsIfd[0x0004] = img.IfdValueRational(lonDeg, 1)
        ..value.add(img.IfdValueRational(lonMin, 1).value.first)
        ..value.add(img.IfdValueRational(lonSec, 100).value.first);
      return File('${tempDir.path}/$name')
        ..writeAsBytesSync(img.encodeJpg(image, quality: 85));
    }

    final inWindow = writeExifJpeg(
      'in_window.jpg',
      dt: '2026:08:15 09:00:00',
      lat: 45.4458,
      lon: 25.4563,
    );
    final outOfWindow = writeExifJpeg(
      'out_window.jpg',
      dt: '2026:08:14 09:00:00',
      lat: 45.4458,
      lon: 25.4563,
    );
    final fakePublish = _RecordingTourPublish(outcome: PublishOutcome.queued);

    await tester.pumpWidget(
      wrapScreen(
        args: _makeArgs(),
        fakePublish: fakePublish,
        accountGate: (_, _, _) async => true,
        pickMultiPhotos: () async => [
          XFile(inWindow.path),
          XFile(outOfWindow.path),
        ],
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Adaugă poze'));
    await tester.tap(find.text('Adaugă poze'));
    await tester.pumpAndSettle();

    expect(find.text('am găsit 1'), findsOneWidget);

    await tester.ensureVisible(find.text('Doar salvează pentru mine'));
    await tester.tap(find.text('Doar salvează pentru mine'));
    await tester.pumpAndSettle();

    expect(fakePublish.requests, hasLength(1));
    expect(fakePublish.requests.single.isPublic, isFalse);
    expect(fakePublish.requests.single.photos, [inWindow.path]);
  });

  testWidgets(
    'free hike shows matchedTrailBanner and 1-tap associate reveals verified review CTA',
    (tester) async {
      final fakePublish = _RecordingTourPublish();
      final matchedTrail = Trail(
        id: 'matched_trail_1',
        name: 'Jepii Mici',
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
      );
      final matchResult = TrailAutoMatchResult(
        trail: matchedTrail,
        verification: const TrailCompletionVerification(
          verified: true,
          coverageRatio: 0.89,
          corridorMeters: 35.0,
          coveredMeters: 3560.0,
          totalTrailMeters: 4000.0,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourPublishProvider.overrideWith(() => fakePublish),
            tourPeakFinderProvider.overrideWithValue(_testPeakFinder),
            tourPhotoReadBytesProvider.overrideWithValue(
              (file) async => File(file.path).readAsBytesSync(),
            ),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
            tourAutoMatchProvider.overrideWithValue(
              (pts, localId) async => matchResult,
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: TourDoneScreen(
              args: _makeArgs(originalTrailId: null, gpxData: _omuGpx),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(
        find.byKey(const ValueKey('tour-done-auto-match-banner')),
        findsOneWidget,
      );
      expect(
        find.text(l10n.matchedTrailBanner('Jepii Mici', 89)),
        findsOneWidget,
      );
      expect(find.byType(ReviewFields), findsNothing);

      // 1-tap associate reveals ReviewFields + verifiedCompletionBadge.
      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-associate-match')),
      );
      await tester.tap(find.byKey(const ValueKey('tour-done-associate-match')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('tour-done-auto-match-banner')),
        findsNothing,
      );
      expect(
        find.byKey(const ValueKey('tour-done-verified-badge')),
        findsOneWidget,
      );
      expect(find.byType(ReviewFields), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('review-star-5')));
      await tester.tap(find.byKey(const ValueKey('review-star-5')));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('tour-done-publish')));
      await tester.tap(find.byKey(const ValueKey('tour-done-publish')));
      await tester.pumpAndSettle();

      expect(fakePublish.requests, hasLength(1));
      expect(fakePublish.requests.single.originalTrailId, 'matched_trail_1');
      expect(fakePublish.requests.single.rating, 5);
    },
  );

  testWidgets(
    'free hike without server trail ID hides post-tour highlight wizard entry point even when GPS photos match track (TRAIL-06)',
    (tester) async {
      File writeExifJpeg(
        String name, {
        required String dt,
        required double lat,
        required double lon,
      }) {
        final image = img.Image(width: 64, height: 64);
        img.fill(image, color: img.ColorRgb8(80, 100, 140));
        image.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(dt);
        image.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii('+00:00');
        image.exif.gpsIfd[0x0001] = img.IfdValueAscii('N');
        final latDeg = lat.floor();
        final latMin = ((lat - latDeg) * 60).floor();
        final latSec = ((((lat - latDeg) * 60) - latMin) * 60 * 100).round();
        image.exif.gpsIfd[0x0002] = img.IfdValueRational(latDeg, 1)
          ..value.add(img.IfdValueRational(latMin, 1).value.first)
          ..value.add(img.IfdValueRational(latSec, 100).value.first);
        image.exif.gpsIfd[0x0003] = img.IfdValueAscii('E');
        final lonDeg = lon.floor();
        final lonMin = ((lon - lonDeg) * 60).floor();
        final lonSec = ((((lon - lonDeg) * 60) - lonMin) * 60 * 100).round();
        image.exif.gpsIfd[0x0004] = img.IfdValueRational(lonDeg, 1)
          ..value.add(img.IfdValueRational(lonMin, 1).value.first)
          ..value.add(img.IfdValueRational(lonSec, 100).value.first);
        return File('${tempDir.path}/$name')
          ..writeAsBytesSync(img.encodeJpg(image, quality: 85));
      }

      final onTrackPhoto = writeExifJpeg(
        'free_hike_photo.jpg',
        dt: '2026:08:15 09:00:00',
        lat: 45.44582,
        lon: 25.45632,
      );
      final fakePublish = _RecordingTourPublish();

      await tester.pumpWidget(
        wrapScreen(
          args: _makeArgs(originalTrailId: null, gpxData: _omuGpx),
          fakePublish: fakePublish,
          accountGate: (_, _, _) async => true,
          pickMultiPhotos: () async => [XFile(onTrackPhoto.path)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-add-photos')),
      );
      await tester.tap(find.byKey(const ValueKey('tour-done-add-photos')));
      await tester.pumpAndSettle();

      // Photo is matched to the recorded track, but there is no server trail ID,
      // so the highlight wizard card must NOT be offered.
      expect(find.text('am găsit 1'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('tour-done-highlights-card')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'local-only originalTrailId hides highlight wizard card (TRAIL-06)',
    (tester) async {
      File writeExifJpeg(
        String name, {
        required String dt,
        required double lat,
        required double lon,
      }) {
        final image = img.Image(width: 64, height: 64);
        img.fill(image, color: img.ColorRgb8(80, 100, 140));
        image.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(dt);
        image.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii('+00:00');
        image.exif.gpsIfd[0x0001] = img.IfdValueAscii('N');
        final latDeg = lat.floor();
        final latMin = ((lat - latDeg) * 60).floor();
        final latSec = ((((lat - latDeg) * 60) - latMin) * 60 * 100).round();
        image.exif.gpsIfd[0x0002] = img.IfdValueRational(latDeg, 1)
          ..value.add(img.IfdValueRational(latMin, 1).value.first)
          ..value.add(img.IfdValueRational(latSec, 100).value.first);
        image.exif.gpsIfd[0x0003] = img.IfdValueAscii('E');
        final lonDeg = lon.floor();
        final lonMin = ((lon - lonDeg) * 60).floor();
        final lonSec = ((((lon - lonDeg) * 60) - lonMin) * 60 * 100).round();
        image.exif.gpsIfd[0x0004] = img.IfdValueRational(lonDeg, 1)
          ..value.add(img.IfdValueRational(lonMin, 1).value.first)
          ..value.add(img.IfdValueRational(lonSec, 100).value.first);
        return File('${tempDir.path}/$name')
          ..writeAsBytesSync(img.encodeJpg(image, quality: 85));
      }

      final onTrackPhoto = writeExifJpeg(
        'local_only_photo.jpg',
        dt: '2026:08:15 09:00:00',
        lat: 45.44582,
        lon: 25.45632,
      );
      final fakePublish = _RecordingTourPublish();

      // Case 1: local-* originalTrailId must still hide the highlight wizard card.
      await tester.pumpWidget(
        wrapScreen(
          args: _makeArgs(originalTrailId: 'local-draft-99', gpxData: _omuGpx),
          fakePublish: fakePublish,
          accountGate: (_, _, _) async => true,
          pickMultiPhotos: () async => [XFile(onTrackPhoto.path)],
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-add-photos')),
      );
      await tester.tap(find.byKey(const ValueKey('tour-done-add-photos')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('tour-done-highlights-card')),
        findsNothing,
      );
    },
  );

  testWidgets(
    'associating a free hike with a matched server trail reveals the highlight wizard card (TRAIL-06)',
    (tester) async {
      File writeExifJpeg(
        String name, {
        required String dt,
        required double lat,
        required double lon,
      }) {
        final image = img.Image(width: 64, height: 64);
        img.fill(image, color: img.ColorRgb8(80, 100, 140));
        image.exif.exifIfd['DateTimeOriginal'] = img.IfdValueAscii(dt);
        image.exif.exifIfd['OffsetTimeOriginal'] = img.IfdValueAscii('+00:00');
        image.exif.gpsIfd[0x0001] = img.IfdValueAscii('N');
        final latDeg = lat.floor();
        final latMin = ((lat - latDeg) * 60).floor();
        final latSec = ((((lat - latDeg) * 60) - latMin) * 60 * 100).round();
        image.exif.gpsIfd[0x0002] = img.IfdValueRational(latDeg, 1)
          ..value.add(img.IfdValueRational(latMin, 1).value.first)
          ..value.add(img.IfdValueRational(latSec, 100).value.first);
        image.exif.gpsIfd[0x0003] = img.IfdValueAscii('E');
        final lonDeg = lon.floor();
        final lonMin = ((lon - lonDeg) * 60).floor();
        final lonSec = ((((lon - lonDeg) * 60) - lonMin) * 60 * 100).round();
        image.exif.gpsIfd[0x0004] = img.IfdValueRational(lonDeg, 1)
          ..value.add(img.IfdValueRational(lonMin, 1).value.first)
          ..value.add(img.IfdValueRational(lonSec, 100).value.first);
        return File('${tempDir.path}/$name')
          ..writeAsBytesSync(img.encodeJpg(image, quality: 85));
      }

      final onTrackPhoto = writeExifJpeg(
        'matched_free_hike_photo.jpg',
        dt: '2026:08:15 09:00:00',
        lat: 45.44582,
        lon: 25.45632,
      );
      final fakePublish = _RecordingTourPublish();

      // Free hike with auto-match starts hidden, then reveals card after
      // associating the matched server trail.
      final matchedTrail = Trail(
        id: 'server_matched_77',
        name: 'Jepii Mici',
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
      );
      final matchResult = TrailAutoMatchResult(
        trail: matchedTrail,
        verification: const TrailCompletionVerification(
          verified: true,
          coverageRatio: 0.92,
          corridorMeters: 35.0,
          coveredMeters: 3680.0,
          totalTrailMeters: 4000.0,
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            tourPublishProvider.overrideWith(() => fakePublish),
            tourPeakFinderProvider.overrideWithValue(_testPeakFinder),
            tourPhotoReadBytesProvider.overrideWithValue(
              (file) async => File(file.path).readAsBytesSync(),
            ),
            accountGateProvider.overrideWithValue((_, _, _) async => true),
            tourPhotoPickerProvider.overrideWithValue(
              () async => [XFile(onTrackPhoto.path)],
            ),
            tourAutoMatchProvider.overrideWithValue(
              (pts, localId) async => matchResult,
            ),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: TourDoneScreen(
              args: _makeArgs(originalTrailId: null, gpxData: _omuGpx),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-add-photos')),
      );
      await tester.tap(find.byKey(const ValueKey('tour-done-add-photos')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('tour-done-highlights-card')),
        findsNothing,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('tour-done-associate-match')),
      );
      await tester.tap(find.byKey(const ValueKey('tour-done-associate-match')));
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('tour-done-highlights-card')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'shows 6-stat grid with max altitude when GPX has elevation, sticky bottom bar clearance, tooltip, and fits 320x568@1.3x',
    (tester) async {
      final fakePublish = _RecordingTourPublish();

      for (final (size, scale) in const [
        (Size(320, 568), 1.3),
        (Size(375, 667), 1.0),
        (Size(430, 932), 1.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(
              size: size,
              textScaler: TextScaler.linear(scale),
            ),
            child: wrapScreen(
              args: _makeArgs(),
              fakePublish: fakePublish,
              accountGate: (_, _, _) async => true,
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('tour-done-hero-header')), findsOneWidget);
        expect(find.byKey(const ValueKey('tour-done-stats-grid')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('tour-done-max-altitude-tile')),
          findsOneWidget,
        );
        expect(find.text('Altitudine max.'), findsOneWidget);
        expect(find.text('2 503 m'), findsOneWidget);
        expect(find.textContaining('nu unde stai tu'), findsNothing);

        final closeBtn = find.byKey(const ValueKey('tour-done-close'));
        expect(
          tester.widget<IconButton>(
            find.descendant(of: closeBtn, matching: find.byType(IconButton)),
          ).tooltip,
          isNotEmpty,
        );

        // Sticky bottom publish bar sits strictly below the scrollable body so
        // zero content is obscured under the bar (D09 caveat).
        final scrollRect = tester.getRect(
          find.byKey(const ValueKey('tour-done-scroll-view')),
        );
        final barRect = tester.getRect(
          find.byKey(const ValueKey('tour-done-sticky-bar')),
        );
        expect(scrollRect.bottom, lessThanOrEqualTo(barRect.top + 0.5));
        expect(tester.takeException(), isNull);
      }

      // Without GPX or peak, max-altitude tile is hidden rather than showing fake 0 m.
      tester.view.physicalSize = const Size(375, 667);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        wrapScreen(
          args: _makeArgs(originalTrailId: null, gpxData: null),
          fakePublish: fakePublish,
          accountGate: (_, _, _) async => true,
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('tour-done-max-altitude-tile')),
        findsNothing,
      );
    },
  );
}
