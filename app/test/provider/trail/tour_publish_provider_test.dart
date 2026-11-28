import 'dart:ffi' show DynamicLibrary;
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/entities/trail_entity.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/entities/waypoint_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/objectbox.g.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/navigation_stats_provider.dart';
import 'package:hiiko/provider/objectbox_store_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/smart_outdoor_prefs_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/tour_done_screen.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/geo/geo_math.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/peak_finder_engine.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

class _FakeAuth extends Auth {
  _FakeAuth(this._user);
  final UserEntity? _user;

  @override
  Future<UserEntity?> build() async => _user;
}

class _FakeOnlineStatus extends OnlineStatus {
  @override
  bool build() => false;
}

class _FakeTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};

  @override
  Future<bool> uploadDraft(String localId) async => true;
}

void _preloadMacOsObjectBoxFrameworkIfPresent() {
  if (!Platform.isMacOS) return;
  final frameworkBinary = File(
    p.join(
      Directory.current.path,
      'build',
      'ios',
      'SourcePackages',
      'artifacts',
      'objectbox-swift-spm',
      'ObjectBox-Sync.xcframework',
      'macos-arm64_x86_64',
      'ObjectBox.framework',
      'Versions',
      'A',
      'ObjectBox',
    ),
  );
  if (!frameworkBinary.existsSync()) return;
  try {
    DynamicLibrary.open(frameworkBinary.path);
  } catch (_) {}
}

String? _probeObjectBoxSkipReason() {
  _preloadMacOsObjectBoxFrameworkIfPresent();
  final dir = Directory.systemTemp.createTempSync('obx_tour_publish_probe_');
  try {
    final store = Store(getObjectBoxModel(), directory: dir.path);
    store.close();
    return null;
  } on Object catch (e) {
    return 'Native libobjectbox is not installed on this host: $e';
  } finally {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }
}

void main() {
  final skipReason = _probeObjectBoxSkipReason();

  group('tourLocalTrailSaverProvider / TourPublish', skip: skipReason, () {
    late Directory tempDir;
    late Store store;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('obx_tour_publish_test_');
      store = Store(getObjectBoxModel(), directory: tempDir.path);
    });

    tearDown(() {
      store.close();
      if (tempDir.existsSync()) {
        tempDir.deleteSync(recursive: true);
      }
    });

    test(
      'publishing an unsynced draft with photoPaths: const [] preserves all trail and waypoint localPhotos',
      () async {
        const localId = 'local-9000-1';
        const trailPhoto1 = '/docs/unsynced/_guest/$localId/p1.jpg';
        const trailPhoto2 = '/docs/unsynced/_guest/$localId/p2.jpg';
        const wpKey = 'local-9000-1-wp';
        const wpPhoto1 = '/docs/unsynced/_guest/$localId/waypoints/$wpKey/w1.jpg';

        final draft = TrailEntity(
          id: localId,
          name: 'Draft Hike',
          created: DateTime.utc(2026, 3, 1),
          updated: DateTime.utc(2026, 3, 1),
          owner: null,
          localId: localId,
          syncState: TrailSyncState.draft,
        )..localPhotos = [trailPhoto1, trailPhoto2];

        final wp = WaypointEntity(
          id: wpKey,
          localKey: wpKey,
          name: 'Spring',
          lat: 45.5,
          lon: 25.5,
          author: '',
          localPhotos: [wpPhoto1],
          created: DateTime.utc(2026, 3, 1),
          updated: DateTime.utc(2026, 3, 1),
        );
        draft.waypoints.add(wp);
        store.box<TrailEntity>().put(draft);

        final container = ProviderContainer(
          overrides: [
            objectBoxProvider.overrideWithValue(store),
            authProvider.overrideWith(() => _FakeAuth(null)),
            onlineStatusProvider.overrideWith(_FakeOnlineStatus.new),
            trailSyncProvider.overrideWith(_FakeTrailSync.new),
          ],
        );
        addTearDown(container.dispose);

        final outcome = await container
            .read(tourPublishProvider.notifier)
            .publishTour(
              TourPublishRequest(
                localId: localId,
                trailName: 'Finished Hike',
                date: DateTime.utc(2026, 3, 1),
                distanceM: 5200,
                elevationGainM: 320,
                durationS: 3600,
                photos: const [],
                isPublic: false,
              ),
            );

        expect(outcome, PublishOutcome.sent);

        final q = store
            .box<TrailEntity>()
            .query(TrailEntity_.localId.equals(localId))
            .build();
        final reloaded = q.findFirst()!;
        q.close();

        expect(reloaded.name, 'Finished Hike');
        expect(reloaded.completed, isTrue);
        expect(reloaded.localPhotos, [trailPhoto1, trailPhoto2]);
        expect(reloaded.waypoints.single.localPhotos, [wpPhoto1]);
      },
    );

    test(
      'tourLocalTrailSaverProvider preserves existing localPhotos when photo sanitization fails',
      () async {
        const localId = 'local-9000-2';
        const trailPhoto1 = '/docs/unsynced/_guest/$localId/p1.jpg';
        const wpKey = 'local-9000-2-wp';
        const wpPhoto1 = '/docs/unsynced/_guest/$localId/waypoints/$wpKey/w1.jpg';

        final draft = TrailEntity(
          id: localId,
          name: 'Draft Hike 2',
          created: DateTime.utc(2026, 3, 2),
          updated: DateTime.utc(2026, 3, 2),
          owner: null,
          localId: localId,
          syncState: TrailSyncState.draft,
        )..localPhotos = [trailPhoto1];

        final wp = WaypointEntity(
          id: wpKey,
          localKey: wpKey,
          name: 'Ridge',
          lat: 45.6,
          lon: 25.6,
          author: '',
          localPhotos: [wpPhoto1],
          created: DateTime.utc(2026, 3, 2),
          updated: DateTime.utc(2026, 3, 2),
        );
        draft.waypoints.add(wp);
        store.box<TrailEntity>().put(draft);

        final container = ProviderContainer(
          overrides: [
            objectBoxProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        // Passing a non-empty photoPaths triggers getApplicationDocumentsDirectory(),
        // which throws without platform bindings in headless tests and hits the catch fallback.
        await container.read(tourLocalTrailSaverProvider)(
          localId: localId,
          completed: true,
          isPublic: false,
          trailName: 'Draft Hike 2',
          photoPaths: const ['/tmp/new_photo.jpg'],
        );

        final q = store
            .box<TrailEntity>()
            .query(TrailEntity_.localId.equals(localId))
            .build();
        final reloaded = q.findFirst()!;
        q.close();

        expect(reloaded.localPhotos, [trailPhoto1]);
        expect(reloaded.waypoints.single.localPhotos, [wpPhoto1]);
      },
    );
  });

  group('RD6-7: TourPublish 200m privacy trim & polyline forwarding', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tour_publish_rd67_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    String buildLinearGpx({required int count, required double stepMeters}) {
      const metersPerDegLat = kEarthRadiusM * math.pi / 180.0;
      final dLat = stepMeters / metersPerDegLat;
      final buf = StringBuffer(
        '<?xml version="1.0" encoding="UTF-8"?>\n'
        '<gpx version="1.1" creator="test"><trk><trkseg>\n',
      );
      for (var i = 0; i < count; i++) {
        final lat = (45.40 + i * dLat).toStringAsFixed(6);
        buf.writeln('  <trkpt lat="$lat" lon="25.450000"><ele>1500</ele></trkpt>');
      }
      buf.writeln('</trkseg></trk></gpx>');
      return buf.toString();
    }

    UserEntity makeUser() => UserEntity(
      id: 'usr123456789012',
      collectionId: 'users',
      collectionName: 'users',
      actorId: 'act123456789012',
      username: 'ana',
      preferredUsername: 'ana',
      email: 'ana@test.ro',
      iri: 'https://test.ro/users/ana',
      serverUrl: 'https://test.ro',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 1),
    );

    test(
      'showStart: true keeps full endpoints and sends show_start=true in summit_log form',
      () async {
        final gpx = buildLinearGpx(count: 21, stepMeters: 100.0); // 2000m
        final capturedFields = <Map<String, String>>[];
        final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = _CapturingAdapter((options) async {
            if (options.path == '/summit-log/form' && options.data is FormData) {
              capturedFields.add(
                Map<String, String>.fromEntries((options.data as FormData).fields),
              );
            }
            return ResponseBody.fromString(
              '{"id":"sum123456789012"}',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          });

        final user = makeUser();
        final store = LiveOutboxStore(
          customFile: File('${tempDir.path}/outbox_true.json'),
          customFilesDir: Directory('${tempDir.path}/files_true'),
        );
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(user)),
            onlineStatusProvider.overrideWith(() => _ConfigurableOnlineStatus(true)),
            apiProvider.overrideWithValue(dio),
            liveOutboxStoreProvider.overrideWithValue(store),
            liveOutboxCurrentUserIdProvider.overrideWithValue(() => user.id),
            trailSyncProvider.overrideWith(_FakeTrailSync.new),
            tourLocalTrailSaverProvider.overrideWithValue(
              ({
                required String localId,
                required bool completed,
                required bool isPublic,
                required String trailName,
                required List<String> photoPaths,
              }) async {},
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authProvider.future);

        final req = TourPublishRequest(
          localId: 'local-rd6-1',
          originalTrailId: 'trail1234567890',
          trailName: 'Bucegi',
          date: DateTime.utc(2026, 11, 26),
          distanceM: 2000,
          elevationGainM: 120,
          durationS: 1800,
          gpxData: gpx,
          isPublic: true,
        );
        expect(req.showStart, isTrue);

        final outcome = await container
            .read(tourPublishProvider.notifier)
            .publishTour(req);
        expect(outcome, PublishOutcome.sent);
        expect(capturedFields, hasLength(1));

        final fields = capturedFields.single;
        expect(fields['show_start'], 'true');
        expect(fields['polyline'], isNotNull);
        final decoded = PolylineUtil.decode(fields['polyline']!);
        expect(
          haversineMeters(45.40, 25.45, decoded.first.lat, decoded.first.lon),
          lessThan(2.0),
        );
      },
    );

    test(
      'showStart: false trims 200m from start/finish and sends show_start=false while keeping GPX untouched',
      () async {
        final gpx = buildLinearGpx(count: 21, stepMeters: 100.0); // 2000m
        final capturedFields = <Map<String, String>>[];
        var uploadedGpxCount = 0;
        final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = _CapturingAdapter((options) async {
            if (options.path == '/summit-log/form' && options.data is FormData) {
              final form = options.data as FormData;
              capturedFields.add(Map<String, String>.fromEntries(form.fields));
              uploadedGpxCount = form.files.where((f) => f.key == 'gpx').length;
            }
            return ResponseBody.fromString(
              '{"id":"sum123456789013"}',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          });

        final user = makeUser();
        final store = LiveOutboxStore(
          customFile: File('${tempDir.path}/outbox_false.json'),
          customFilesDir: Directory('${tempDir.path}/files_false'),
        );
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(user)),
            onlineStatusProvider.overrideWith(() => _ConfigurableOnlineStatus(true)),
            apiProvider.overrideWithValue(dio),
            liveOutboxStoreProvider.overrideWithValue(store),
            liveOutboxCurrentUserIdProvider.overrideWithValue(() => user.id),
            trailSyncProvider.overrideWith(_FakeTrailSync.new),
            tourLocalTrailSaverProvider.overrideWithValue(
              ({
                required String localId,
                required bool completed,
                required bool isPublic,
                required String trailName,
                required List<String> photoPaths,
              }) async {},
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authProvider.future);

        final outcome = await container
            .read(tourPublishProvider.notifier)
            .publishTour(
              TourPublishRequest(
                localId: 'local-rd6-2',
                originalTrailId: 'trail1234567890',
                trailName: 'Bucegi',
                date: DateTime.utc(2026, 11, 26),
                distanceM: 2000,
                elevationGainM: 120,
                durationS: 1800,
                gpxData: gpx,
                isPublic: true,
                showStart: false,
              ),
            );
        expect(outcome, PublishOutcome.sent);
        expect(capturedFields, hasLength(1));
        expect(uploadedGpxCount, 1);

        final fields = capturedFields.single;
        expect(fields['show_start'], 'false');
        expect(fields['polyline'], isNotNull);
        final decoded = PolylineUtil.decode(fields['polyline']!);
        expect(
          haversineMeters(45.40, 25.45, decoded.first.lat, decoded.first.lon),
          closeTo(200.0, 2.0),
        );
      },
    );

    test(
      'showStart: false reads gpxPath best-effort and omits polyline when track <= 400m',
      () async {
        final shortGpx = buildLinearGpx(count: 5, stepMeters: 80.0); // 320m
        final gpxFile = File('${tempDir.path}/short.gpx')
          ..writeAsStringSync(shortGpx);
        final capturedFields = <Map<String, String>>[];
        final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = _CapturingAdapter((options) async {
            if (options.path == '/summit-log/form' && options.data is FormData) {
              capturedFields.add(
                Map<String, String>.fromEntries((options.data as FormData).fields),
              );
            }
            return ResponseBody.fromString(
              '{"id":"sum123456789014"}',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          });

        final user = makeUser();
        final store = LiveOutboxStore(
          customFile: File('${tempDir.path}/outbox_short.json'),
          customFilesDir: Directory('${tempDir.path}/files_short'),
        );
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(user)),
            onlineStatusProvider.overrideWith(() => _ConfigurableOnlineStatus(true)),
            apiProvider.overrideWithValue(dio),
            liveOutboxStoreProvider.overrideWithValue(store),
            liveOutboxCurrentUserIdProvider.overrideWithValue(() => user.id),
            trailSyncProvider.overrideWith(_FakeTrailSync.new),
            tourLocalTrailSaverProvider.overrideWithValue(
              ({
                required String localId,
                required bool completed,
                required bool isPublic,
                required String trailName,
                required List<String> photoPaths,
              }) async {},
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authProvider.future);

        final outcome = await container
            .read(tourPublishProvider.notifier)
            .publishTour(
              TourPublishRequest(
                localId: 'local-rd6-3',
                originalTrailId: 'trail1234567890',
                trailName: 'Plimbare scurtă',
                date: DateTime.utc(2026, 11, 26),
                distanceM: 320,
                elevationGainM: 10,
                durationS: 300,
                gpxPath: gpxFile.path,
                isPublic: true,
                showStart: false,
              ),
            );
        expect(outcome, PublishOutcome.sent);
        expect(capturedFields.single['show_start'], 'false');
        expect(capturedFields.single.containsKey('polyline'), isFalse);
      },
    );

    testWidgets(
      'TourDoneScreen show-start toggle defaults ON, passes showStart: false when toggled off, and fits 320x568@1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final recorder = _RecordingPublishNotifier();
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              tourPublishProvider.overrideWith(() => recorder),
              tourPeakFinderProvider.overrideWithValue(
                OfflinePeakFinder.fromPeaks(const []),
              ),
              accountGateProvider.overrideWithValue((_, _, _) async => true),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: const TextScaler.linear(1.3),
                ),
                child: child!,
              ),
              home: TourDoneScreen(
                  args: TourDoneArgs(
                    localId: 'local-ui-1',
                    originalTrailId: 'trail1234567890',
                    trailName: 'Bușteni – Omu',
                    stats: const NavigationStats(
                      distanceMeters: 4200,
                      elapsed: Duration(hours: 1, minutes: 30),
                      elevationGainMeters: 450,
                      elevationLossMeters: 450,
                    ),
                    startedAt: DateTime.utc(2026, 11, 26, 8, 0),
                    endedAt: DateTime.utc(2026, 11, 26, 9, 30),
                  ),
                ),
              ),
            ),
          );
        await tester.pumpAndSettle();

        final toggleFinder = find.byKey(const Key('tour-done-show-start-toggle'));
        expect(toggleFinder, findsOneWidget);
        expect(tester.widget<SwitchListTile>(toggleFinder).value, isTrue);
        expect(find.text('Arată și startul'), findsOneWidget);

        await tester.ensureVisible(toggleFinder);
        await tester.tap(toggleFinder);
        await tester.pumpAndSettle();
        expect(tester.widget<SwitchListTile>(toggleFinder).value, isFalse);

        await tester.tap(find.byKey(const ValueKey('tour-done-publish')));
        await tester.pumpAndSettle();

        expect(recorder.requests, hasLength(1));
        expect(recorder.requests.single.isPublic, isTrue);
        expect(recorder.requests.single.showStart, isFalse);
        expect(tester.takeException(), isNull);
      },
    );
  });

  group('RD12-1: activity_type end-to-end (TourPublish -> LiveOutbox -> TourDoneScreen)', () {
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('tour_publish_rd12_');
    });

    tearDown(() async {
      if (await tempDir.exists()) {
        await tempDir.delete(recursive: true);
      }
    });

    UserEntity makeUser() => UserEntity(
      id: 'usr123456789012',
      collectionId: 'users',
      collectionName: 'users',
      actorId: 'act123456789012',
      username: 'ana',
      preferredUsername: 'ana',
      email: 'ana@test.ro',
      iri: 'https://test.ro/users/ana',
      serverUrl: 'https://test.ro',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 1),
    );

    test(
      'TourPublishRequest defaults activityType to hike and forwards explicit ski_touring into PUT /summit-log/form',
      () async {
        final capturedFields = <Map<String, String>>[];
        final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = _CapturingAdapter((options) async {
            if (options.path == '/summit-log/form' && options.data is FormData) {
              capturedFields.add(
                Map<String, String>.fromEntries((options.data as FormData).fields),
              );
            }
            return ResponseBody.fromString(
              '{"id":"sum123456789099"}',
              200,
              headers: {
                Headers.contentTypeHeader: ['application/json'],
              },
            );
          });

        final user = makeUser();
        final store = LiveOutboxStore(
          customFile: File('${tempDir.path}/outbox_act.json'),
          customFilesDir: Directory('${tempDir.path}/files_act'),
        );
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(() => _FakeAuth(user)),
            onlineStatusProvider.overrideWith(() => _ConfigurableOnlineStatus(true)),
            apiProvider.overrideWithValue(dio),
            liveOutboxStoreProvider.overrideWithValue(store),
            liveOutboxCurrentUserIdProvider.overrideWithValue(() => user.id),
            trailSyncProvider.overrideWith(_FakeTrailSync.new),
            tourLocalTrailSaverProvider.overrideWithValue(
              ({
                required String localId,
                required bool completed,
                required bool isPublic,
                required String trailName,
                required List<String> photoPaths,
              }) async {},
            ),
          ],
        );
        addTearDown(container.dispose);
        await container.read(authProvider.future);

        final defaultReq = TourPublishRequest(
          localId: 'local-rd12-default',
          originalTrailId: 'trail1234567890',
          trailName: 'Bucegi',
          date: DateTime.utc(2026, 11, 26),
          distanceM: 4000,
          elevationGainM: 350,
          durationS: 3600,
          isPublic: true,
        );
        expect(defaultReq.activityType, 'hike');

        final outcomeDefault = await container
            .read(tourPublishProvider.notifier)
            .publishTour(defaultReq);
        expect(outcomeDefault, PublishOutcome.sent);

        final skiReq = TourPublishRequest(
          localId: 'local-rd12-ski',
          originalTrailId: 'trail1234567890',
          trailName: 'Bâlea Lac',
          date: DateTime.utc(2026, 11, 26),
          distanceM: 8200,
          elevationGainM: 920,
          durationS: 10800,
          isPublic: true,
          activityType: 'ski_touring',
        );
        final outcomeSki = await container
            .read(tourPublishProvider.notifier)
            .publishTour(skiReq);
        expect(outcomeSki, PublishOutcome.sent);

        // Also test direct enqueueSummitLog with snowshoe.
        final outbox = container.read(liveOutboxProvider.notifier);
        final queued = await outbox.enqueueSummitLog(
          trailId: 'trail1234567890',
          authorId: user.actorId,
          date: DateTime.utc(2026, 11, 26),
          distanceM: 5000,
          activityType: 'snowshoe',
        );
        expect(queued.payload['activity_type'], 'snowshoe');
        await outbox.flush(ignoreBackoff: true);

        expect(capturedFields, hasLength(3));
        expect(capturedFields[0]['activity_type'], 'hike');
        expect(capturedFields[1]['activity_type'], 'ski_touring');
        expect(capturedFields[2]['activity_type'], 'snowshoe');
      },
    );

    testWidgets(
      'TourDoneScreen displays localized activity pill and passes preferredSportMode.apiActivityType into TourPublishRequest at 320x568@1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final (mode, expectedWire, expectedRoLabel) in const [
          (ActivitySportMode.skiTouring, 'ski_touring', 'Schi de tură'),
          (ActivitySportMode.snowboard, 'resort_ski', 'Pârtie'),
          (ActivitySportMode.snowshoe, 'snowshoe', 'Rachete de zăpadă'),
          (ActivitySportMode.hiking, 'hike', 'Drumeție'),
        ]) {
          final recorder = _RecordingPublishNotifier();
          await tester.pumpWidget(
            ProviderScope(
              key: ValueKey('tour-done-scope-$expectedWire'),
              overrides: [
                preferredSportModeProvider.overrideWithValue(mode),
                tourPublishProvider.overrideWith(() => recorder),
                tourPeakFinderProvider.overrideWithValue(
                  OfflinePeakFinder.fromPeaks(const []),
                ),
                accountGateProvider.overrideWithValue((_, _, _) async => true),
              ],
              child: MaterialApp(
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('ro'),
                builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: const TextScaler.linear(1.3),
                  ),
                  child: child!,
                ),
                home: TourDoneScreen(
                  key: ValueKey('tour-done-screen-$expectedWire'),
                  args: TourDoneArgs(
                    localId: 'local-rd12-$expectedWire',
                    originalTrailId: 'trail1234567890',
                    trailName: 'Bușteni – Omu',
                    stats: const NavigationStats(
                      distanceMeters: 4200,
                      elapsed: Duration(hours: 1, minutes: 30),
                      elevationGainMeters: 450,
                      elevationLossMeters: 450,
                    ),
                    startedAt: DateTime.utc(2026, 11, 26, 8, 0),
                    endedAt: DateTime.utc(2026, 11, 26, 9, 30),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final pillFinder = find.byKey(const Key('tour-done-activity-pill'));
          expect(pillFinder, findsOneWidget);
          expect(
            find.descendant(
              of: pillFinder,
              matching: find.text(expectedRoLabel),
            ),
            findsOneWidget,
          );

          await tester.tap(find.byKey(const ValueKey('tour-done-publish')));
          await tester.pumpAndSettle();

          expect(recorder.requests, hasLength(1));
          expect(recorder.requests.single.activityType, expectedWire);
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}

class _ConfigurableOnlineStatus extends OnlineStatus {
  _ConfigurableOnlineStatus(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _CapturingAdapter implements HttpClientAdapter {
  _CapturingAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingPublishNotifier extends TourPublish {
  final List<TourPublishRequest> requests = [];

  @override
  AsyncValue<void> build() => const AsyncData<void>(null);

  @override
  Future<PublishOutcome> publishTour(TourPublishRequest r) async {
    requests.add(r);
    return PublishOutcome.sent;
  }
}
