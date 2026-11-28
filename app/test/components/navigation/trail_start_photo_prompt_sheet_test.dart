import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:image/image.dart' as img;
import 'package:hiiko/components/navigation/trail_start_photo_prompt_sheet.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/i18n/app_localizations_en.dart';
import 'package:hiiko/i18n/app_localizations_ro.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/services/outbox/live_outbox.dart';
import 'package:hiiko/services/outbox/live_outbox_store.dart';
import 'package:hiiko/services/trail_start_photo_service.dart';
import 'package:hiiko/theme/theme.dart';

Uint8List _sampleJpeg({int r = 31, int g = 90, int b = 78}) {
  final image = img.Image(width: 16, height: 12);
  img.fill(image, color: img.ColorRgb8(r, g, b));
  return img.encodeJpg(image, quality: 80);
}

class _FakeAuth extends Auth {
  _FakeAuth(this._user);
  final UserEntity? _user;

  @override
  FutureOr<UserEntity?> build() => _user;
}

class _FakeOnlineStatus extends OnlineStatus {
  _FakeOnlineStatus(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);
  final Future<ResponseBody> Function(RequestOptions options) handler;
  final List<RequestOptions> requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    if (requestStream != null) {
      await requestStream.drain<void>();
    }
    requests.add(options);
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

UserEntity _fakeUser() => UserEntity(
  id: 'user12345678901',
  collectionId: '_pb_users_auth_',
  collectionName: 'users',
  actorId: 'actor1234567890',
  username: 'drumeata',
  preferredUsername: 'drumeata',
  email: 'hiker@hiiko.ro',
  iri: 'https://hiiko.ro/u/drumeata',
  serverUrl: 'https://hiiko.ro',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Position _fixAt(double lat, double lon) => Position(
  latitude: lat,
  longitude: lon,
  timestamp: DateTime.utc(2026, 11, 26, 10, 0),
  accuracy: 5,
  altitude: 1200,
  altitudeAccuracy: 5,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
);

Widget _wrapApp({
  required Widget child,
  Locale locale = const Locale('ro'),
  ThemeData? theme,
  double textScale = 1.0,
}) {
  return MaterialApp(
    theme: theme ?? AppTheme.lightTheme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    locale: locale,
    builder: (context, inner) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
        child: inner!,
      );
    },
    home: Scaffold(body: child),
  );
}

class _RecordingLiveOutbox extends LiveOutboxNotifier {
  final List<(String trailId, Uint8List bytes)> queuedStartPhotos = [];

  @override
  LiveOutboxState build() => const LiveOutboxState(loaded: true);

  @override
  Future<LiveOutboxItem> enqueueStartPhoto({
    required String trailId,
    required Uint8List sanitizedBytes,
  }) async {
    queuedStartPhotos.add((trailId, sanitizedBytes));
    final now = DateTime.utc(2026, 11, 26, 10, 0);
    final item = LiveOutboxItem(
      id: 'queued-${queuedStartPhotos.length}',
      kind: LiveOutboxKind.startPhoto,
      payload: <String, dynamic>{'trail_id': trailId},
      createdAt: now,
      nextAttemptAt: now,
    );
    state = state.copyWith(items: [...state.items, item]);
    return item;
  }
}

void main() {
  final ro = AppLocalizationsRo();
  final en = AppLocalizationsEn();

  group('TrailStartPhotoPromptSheet', () {
    testWidgets(
      'renders Romanian M5 copy, EXIF note, >=48x48 tap targets, and close tooltip',
      (tester) async {
        await tester.pumpWidget(
          _wrapApp(
            locale: const Locale('ro'),
            child: const TrailStartPhotoPromptSheet(),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text(ro.start_photo_prompt_title), findsOneWidget);
        expect(find.text(ro.start_photo_prompt_body), findsOneWidget);
        expect(find.text(ro.start_photo_exif_note), findsOneWidget);
        expect(find.text(ro.start_photo_prompt_take), findsOneWidget);
        expect(find.text(ro.start_photo_prompt_skip), findsOneWidget);

        final closeBtn = find.byTooltip(ro.close);
        expect(closeBtn, findsOneWidget);
        expect(tester.getRect(closeBtn).width, greaterThanOrEqualTo(48));
        expect(tester.getRect(closeBtn).height, greaterThanOrEqualTo(48));

        final takeRect = tester.getRect(
          find.byKey(const ValueKey('start-photo-take-btn')),
        );
        expect(takeRect.height, greaterThanOrEqualTo(48));

        final skipRect = tester.getRect(
          find.byKey(const ValueKey('start-photo-skip-btn')),
        );
        expect(skipRect.height, greaterThanOrEqualTo(48));
      },
    );

    testWidgets('renders English copy when locale is en', (tester) async {
      await tester.pumpWidget(
        _wrapApp(
          locale: const Locale('en'),
          child: const TrailStartPhotoPromptSheet(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text(en.start_photo_prompt_title), findsOneWidget);
      expect(find.text(en.start_photo_prompt_take), findsOneWidget);
      expect(find.text(en.start_photo_prompt_skip), findsOneWidget);
    });

    testWidgets(
      'skip ("Nu acum") pops immediately with skipped outcome and invokes onSkip',
      (tester) async {
        TrailStartPhotoPromptOutcome? outcome;
        var skippedCalled = false;

        await tester.pumpWidget(
          _wrapApp(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  outcome = await showTrailStartPhotoPromptSheet(
                    ctx,
                    onSkip: () async => skippedCalled = true,
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('start-photo-skip-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(TrailStartPhotoPromptSheet), findsNothing);
        expect(skippedCalled, isTrue);
        expect(outcome?.action, TrailStartPhotoPromptAction.skipped);
        expect(outcome?.photoBytes, isNull);
      },
    );

    testWidgets(
      'capture -> preview -> retake -> submit pops immediately (non-blocking) and shows feedback snackbar',
      (tester) async {
        final photo1 = _sampleJpeg(r: 31, g: 90, b: 78);
        final photo2 = _sampleJpeg(r: 74, g: 145, b: 131);
        var captureCount = 0;
        final submitCompleter = Completer<StartPhotoSubmitResult>();
        Uint8List? submittedBytes;
        TrailStartPhotoPromptOutcome? outcome;

        await tester.pumpWidget(
          _wrapApp(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  outcome = await showTrailStartPhotoPromptSheet(
                    ctx,
                    capturePhoto: () async {
                      captureCount++;
                      return captureCount == 1 ? photo1 : photo2;
                    },
                    onSubmit: (bytes) {
                      submittedBytes = bytes;
                      return submitCompleter.future;
                    },
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();

        // Capture first photo -> transitions to preview with Refă & Trimite și pornește.
        await tester.tap(find.byKey(const ValueKey('start-photo-take-btn')));
        await tester.pumpAndSettle();

        expect(captureCount, 1);
        expect(find.byKey(const ValueKey('start-photo-preview')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('start-photo-retake-btn')),
          findsOneWidget,
        );
        expect(
          find.byKey(const ValueKey('start-photo-send-btn')),
          findsOneWidget,
        );
        expect(find.text(ro.start_photo_prompt_retake), findsOneWidget);
        expect(find.text(ro.start_photo_prompt_send_start), findsOneWidget);

        // Retake invokes capture again.
        await tester.tap(find.byKey(const ValueKey('start-photo-retake-btn')));
        await tester.pumpAndSettle();
        expect(captureCount, 2);

        // Submit pops immediately BEFORE submitCompleter completes (non-blocking!).
        await tester.tap(find.byKey(const ValueKey('start-photo-send-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(TrailStartPhotoPromptSheet), findsNothing);
        expect(outcome?.action, TrailStartPhotoPromptAction.submitted);
        expect(outcome?.photoBytes, photo2);
        expect(submittedBytes, photo2);

        // Complete upload -> feedback snackbar appears.
        submitCompleter.complete(StartPhotoSubmitResult.uploaded);
        await tester.pumpAndSettle();
        expect(find.text(ro.start_photo_uploaded_thanks), findsOneWidget);
      },
    );

    testWidgets(
      'shows offline queued feedback snackbar when submit returns queuedOffline',
      (tester) async {
        final photo = _sampleJpeg();
        await tester.pumpWidget(
          _wrapApp(
            child: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => showTrailStartPhotoPromptSheet(
                  ctx,
                  capturePhoto: () async => photo,
                  onSubmit: (_) async => StartPhotoSubmitResult.queuedOffline,
                ),
                child: const Text('open'),
              ),
            ),
          ),
        );

        await tester.tap(find.text('open'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('start-photo-take-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('start-photo-send-btn')));
        await tester.pumpAndSettle();

        expect(find.text(ro.start_photo_queued_offline), findsOneWidget);
      },
    );

    testWidgets(
      'zero RenderFlex overflow at 320x568 @ 1.3x in initial and preview states (light & dark)',
      (tester) async {
        final photo = _sampleJpeg();
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        for (final theme in [AppTheme.lightTheme, AppTheme.darkTheme]) {
          await tester.pumpWidget(
            _wrapApp(
              theme: theme,
              textScale: 1.3,
              child: TrailStartPhotoPromptSheet(
                key: ValueKey(theme.brightness),
                capturePhoto: () async => photo,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final takeBtn = find.byKey(const ValueKey('start-photo-take-btn'));
          await tester.ensureVisible(takeBtn);
          await tester.pumpAndSettle();
          await tester.tap(takeBtn);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            find.byKey(const ValueKey('start-photo-send-btn')),
            findsOneWidget,
          );
          expect(
            find.byKey(const ValueKey('start-photo-retake-btn')),
            findsOneWidget,
          );
        }
      },
    );
  });

  group('maybePromptForTrailStartPhoto integration', () {
    testWidgets(
      'skipping records asked-before so a second navigation attempt never prompts twice',
      (tester) async {
        final askedStore = TrailStartPhotoAskedStore.inMemory();
        final outbox = _RecordingLiveOutbox();
        final adapter = _FakeAdapter((options) async {
          return ResponseBody.fromString(
            '{"needs_photo":true,"photos":[]}',
            200,
            headers: {
              Headers.contentTypeHeader: ['application/json'],
            },
          );
        });
        final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = adapter;
        final trail = Trail.mock().copyWith(
          id: 'trail-skip-once',
          lat: 45.4000,
          lon: 25.4000,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(() => _FakeAuth(_fakeUser())),
              onlineStatusProvider.overrideWith(() => _FakeOnlineStatus(true)),
              apiProvider.overrideWithValue(dio),
              trailStartPhotoAskedStoreProvider.overrideWithValue(askedStore),
              liveOutboxProvider.overrideWith(() => outbox),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Consumer(
                builder: (ctx, ref, _) => Scaffold(
                  body: TextButton(
                    onPressed: () => maybePromptForTrailStartPhoto(
                      context: ctx,
                      ref: ref,
                      trail: trail,
                      seedFix: _fixAt(45.4001, 25.4000),
                    ),
                    child: const Text('trigger'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // First launch: sheet opens.
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();
        expect(find.byType(TrailStartPhotoPromptSheet), findsOneWidget);

        // Tap "Nu acum" -> pops and persists asked-before.
        await tester.tap(find.byKey(const ValueKey('start-photo-skip-btn')));
        await tester.pumpAndSettle();
        expect(find.byType(TrailStartPhotoPromptSheet), findsNothing);
        expect(await askedStore.hasBeenAsked('trail-skip-once'), isTrue);

        // Second launch for same trail: sheet does NOT open again.
        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();
        expect(find.byType(TrailStartPhotoPromptSheet), findsNothing);
        expect(adapter.requests, hasLength(1));
      },
    );

    testWidgets(
      'submitting queues offline when offline, records asked-before, and emits queued toast',
      (tester) async {
        final askedStore = TrailStartPhotoAskedStore.inMemory();
        final outbox = _RecordingLiveOutbox();
        final dio = Dio(BaseOptions(baseUrl: 'https://test.ro/api/v1'))
          ..httpClientAdapter = _FakeAdapter((_) async {
            throw StateError('No network expected while offline');
          });
        final trail = Trail.mock().copyWith(
          id: 'trail-offline-q',
          lat: 45.4000,
          lon: 25.4000,
        );
        final photo = _sampleJpeg();
        late ProviderContainer container;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(() => _FakeAuth(_fakeUser())),
              onlineStatusProvider.overrideWith(() => _FakeOnlineStatus(false)),
              apiProvider.overrideWithValue(dio),
              trailStartPhotoAskedStoreProvider.overrideWithValue(askedStore),
              liveOutboxProvider.overrideWith(() => outbox),
              trailStartPhotoStripperProvider.overrideWithValue(
                (bytes) async => bytes,
              ),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Consumer(
                builder: (ctx, ref, _) {
                  container = ProviderScope.containerOf(ctx);
                  return Scaffold(
                    body: TextButton(
                      onPressed: () => maybePromptForTrailStartPhoto(
                        context: ctx,
                        ref: ref,
                        trail: trail,
                        seedFix: _fixAt(45.4000, 25.4000),
                        capturePhoto: () async => photo,
                      ),
                      child: const Text('trigger'),
                    ),
                  );
                },
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('trigger'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('start-photo-take-btn')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('start-photo-send-btn')));
        await tester.pumpAndSettle();

        expect(find.byType(TrailStartPhotoPromptSheet), findsNothing);
        expect(await askedStore.hasBeenAsked('trail-offline-q'), isTrue);

        expect(outbox.queuedStartPhotos, hasLength(1));
        expect(outbox.queuedStartPhotos.single.$1, 'trail-offline-q');
        expect(outbox.queuedStartPhotos.single.$2, photo);

        final toasts = container.read(toastProvider);
        expect(
          toasts.map((t) => t.text),
          contains(ro.start_photo_queued_offline),
        );
      },
    );
  });
}
