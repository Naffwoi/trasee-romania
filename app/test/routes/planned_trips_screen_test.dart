import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/routes/planned_trips_screen.dart';
import 'package:hiiko/services/planned_trips_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

typedef _AdapterHandler =
    Future<ResponseBody> Function(RequestOptions options);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.handler);

  _AdapterHandler handler;
  final List<RequestOptions> requests = [];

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

ResponseBody _jsonBody(Object data, {int status = 200}) {
  return ResponseBody.fromString(
    jsonEncode(data),
    status,
    headers: <String, List<String>>{
      Headers.contentTypeHeader: <String>[Headers.jsonContentType],
    },
  );
}

DioException _offlineError(RequestOptions options) {
  return DioException(
    requestOptions: options,
    type: DioExceptionType.connectionError,
    error: const SocketException('Network unreachable'),
  );
}

Map<String, dynamic> _tripJson({
  required String id,
  required String title,
  required DateTime startDate,
  required DateTime endDate,
  String inviteCode = 'ABCD2345',
  String? liveGroupCode,
  String sportMode = 'hiking',
  String notes = '',
  String? massifId,
  bool isOwner = true,
  int companionsCount = 2,
}) {
  return <String, dynamic>{
    'id': id,
    'title': title,
    'massifId': ?massifId,
    'startDate': startDate.toUtc().toIso8601String(),
    'endDate': endDate.toUtc().toIso8601String(),
    'inviteCode': inviteCode,
    'liveGroupCode': ?liveGroupCode,
    'sportMode': sportMode,
    'notes': notes,
    'isOwner': isOwner,
    'companionsCount': companionsCount,
    'members': const <Object?>[],
  };
}

Widget _wrapScreen({
  required Dio dio,
  required Directory cacheDir,
  Locale locale = const Locale('en'),
  double textScale = 1.0,
  Future<void> Function(String text, {String? subject})? onShareInvite,
  DateTime Function()? nowProvider,
}) {
  return ProviderScope(
    overrides: [
      apiProvider.overrideWithValue(dio),
      plannedTripsDirectoryProvider.overrideWithValue(() async => cacheDir),
      plannedTripsDeviceTokenProvider.overrideWithValue(
        () async => 't' * 64,
      ),
    ],
    child: MaterialApp(
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: locale,
      theme: ThemeData.light(useMaterial3: true).copyWith(
        extensions: const [OutdoorTokens.light()],
      ),
      builder: (context, child) {
        final data = MediaQuery.of(context);
        return MediaQuery(
          data: data.copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        );
      },
      home: PlannedTripsScreen(
        onShareInvite: onShareInvite,
        nowProvider: nowProvider,
      ),
    ),
  );
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 50));
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (DateTime.now().isBefore(deadline)) {
    final hasSpinner = tester.any(find.byType(CircularProgressIndicator));
    if (!hasSpinner) break;
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 15)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
  await tester.pumpAndSettle();
}

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('planned_trips_ui_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('empty state shows plannedTripEmptyState and create button', (
    tester,
  ) async {
    final adapter = _FakeAdapter(
      (_) async => _jsonBody(<String, Object?>{'trips': <Object?>[]}),
    );
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
      ..httpClientAdapter = adapter;

    await tester.pumpWidget(_wrapScreen(dio: dio, cacheDir: tempDir));
    await _settle(tester);

    expect(
      find.text(
        'No planned trips yet. Invite friends to an upcoming mountain day.',
      ),
      findsOneWidget,
    );
    expect(find.text('Create trip'), findsOneWidget);
  });

  testWidgets(
    'offline fallback renders cached trips from planned_trips_cache.json',
    (tester) async {
      final cacheFile = File(
        p.join(tempDir.path, PlannedTripsRepository.cacheFileName),
      );
      cacheFile.writeAsStringSync(
        jsonEncode(<String, dynamic>{
          'version': 1,
          'updatedAt': '2026-11-26T08:00:00Z',
          'trips': [
            _tripJson(
              id: 'cached-1',
              title: 'Piatra Craiului Offline',
              startDate: DateTime.utc(2026, 12, 12, 8, 0),
              endDate: DateTime.utc(2026, 12, 12, 17, 0),
              inviteCode: 'OFFL2345',
              sportMode: 'skiTouring',
              companionsCount: 3,
            ),
          ],
        }),
      );

      final adapter = _FakeAdapter((options) async => throw _offlineError(options));
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _wrapScreen(
          dio: dio,
          cacheDir: tempDir,
          nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
        ),
      );
      await _settle(tester);

      expect(find.text('Piatra Craiului Offline'), findsOneWidget);
      expect(find.text('Ski touring'), findsOneWidget);
      expect(find.text('3 companions'), findsOneWidget);
    },
  );

  testWidgets(
    'splits trips into Upcoming and Past sections deterministically',
    (tester) async {
      final now = DateTime.utc(2026, 11, 26, 12, 0);
      final adapter = _FakeAdapter((_) async {
        return _jsonBody(<String, Object?>{
          'trips': [
            _tripJson(
              id: 'past-1',
              title: 'Past Bucegi Hike',
              startDate: DateTime.utc(2026, 11, 10, 8, 0),
              endDate: DateTime.utc(2026, 11, 10, 17, 0),
              inviteCode: 'PAST2345',
            ),
            _tripJson(
              id: 'upcoming-1',
              title: 'Upcoming Fagaras Traverse',
              startDate: DateTime.utc(2026, 12, 5, 8, 0),
              endDate: DateTime.utc(2026, 12, 6, 17, 0),
              inviteCode: 'UPCM2345',
            ),
          ],
        });
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _wrapScreen(dio: dio, cacheDir: tempDir, nowProvider: () => now),
      );
      await _settle(tester);

      final upcomingHeader = find.text('Upcoming');
      final pastHeader = find.text('Past trips');
      final upcomingCard = find.text('Upcoming Fagaras Traverse');
      final pastCard = find.text('Past Bucegi Hike');

      expect(upcomingHeader, findsOneWidget);
      expect(pastHeader, findsOneWidget);
      expect(upcomingCard, findsOneWidget);
      expect(pastCard, findsOneWidget);

      expect(
        tester.getTopLeft(upcomingHeader).dy,
        lessThan(tester.getTopLeft(upcomingCard).dy),
      );
      expect(
        tester.getTopLeft(upcomingCard).dy,
        lessThan(tester.getTopLeft(pastHeader).dy),
      );
      expect(
        tester.getTopLeft(pastHeader).dy,
        lessThan(tester.getTopLeft(pastCard).dy),
      );
    },
  );

  testWidgets(
    'create trip flow opens sheet, submits trip, and displays new trip card',
    (tester) async {
      final serverTrips = <Map<String, dynamic>>[];
      final adapter = _FakeAdapter((options) async {
        if (options.method == 'GET' && options.path.endsWith('/trips')) {
          return _jsonBody(<String, Object?>{'trips': serverTrips});
        }
        if (options.method == 'POST' && options.path.endsWith('/trips')) {
          final body = Map<String, dynamic>.from(options.data as Map);
          final created = _tripJson(
            id: 'trip-created-1',
            title: body['title'] as String,
            massifId: body['massifId'] as String?,
            startDate: DateTime.parse(body['startDate'] as String),
            endDate: DateTime.parse(body['endDate'] as String),
            inviteCode: 'NEWW2345',
            sportMode: body['sportMode'] as String? ?? 'hiking',
            notes: body['notes'] as String? ?? '',
            isOwner: true,
            companionsCount: 1,
          );
          serverTrips.add(created);
          return _jsonBody(created);
        }
        throw StateError('Unexpected ${options.method} ${options.path}');
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _wrapScreen(
          dio: dio,
          cacheDir: tempDir,
          nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Create trip'));
      await _settle(tester);

      await tester.enterText(
        find.byKey(const ValueKey('create-trip-title-input')),
        'Postavaru Dawn',
      );
      await tester.tap(
        find.byKey(const ValueKey('create-trip-sport-skiTouring')),
      );
      await tester.enterText(
        find.byKey(const ValueKey('create-trip-notes-input')),
        'Bring headlamps',
      );
      await _settle(tester);

      await tester.ensureVisible(find.text('Save'));
      await tester.tap(find.text('Save'));
      await _settle(tester);

      expect(find.text('Postavaru Dawn'), findsOneWidget);
      expect(find.text('Ski touring'), findsOneWidget);
      expect(find.text('1 companions'), findsOneWidget);

      final postReq = adapter.requests.firstWhere((r) => r.method == 'POST');
      final sent = Map<String, dynamic>.from(postReq.data as Map);
      expect(sent['title'], 'Postavaru Dawn');
      expect(sent['sportMode'], 'skiTouring');
      expect(sent['notes'], 'Bring headlamps');
    },
  );

  testWidgets('share invite dispatches invite code and trip title', (
    tester,
  ) async {
    String? sharedText;
    String? sharedSubject;

    final adapter = _FakeAdapter((_) async {
      return _jsonBody(<String, Object?>{
        'trips': [
          _tripJson(
            id: 'trip-share-1',
            title: 'Ceahlau Loop',
            startDate: DateTime.utc(2026, 12, 8, 8, 0),
            endDate: DateTime.utc(2026, 12, 8, 17, 0),
            inviteCode: 'CEAH7890',
          ),
        ],
      });
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
      ..httpClientAdapter = adapter;

    await tester.pumpWidget(
      _wrapScreen(
        dio: dio,
        cacheDir: tempDir,
        nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
        onShareInvite: (text, {subject}) async {
          sharedText = text;
          sharedSubject = subject;
        },
      ),
    );
    await _settle(tester);

    await tester.tap(find.text('Share invite'));
    await _settle(tester);

    expect(sharedText, isNotNull);
    expect(sharedText, contains('CEAH7890'));
    expect(sharedText, contains('Ceahlau Loop'));
    expect(sharedSubject, 'Ceahlau Loop');
  });

  testWidgets(
    'activate live group 1-tap calls activateGroup and shows toast + badge',
    (tester) async {
      var tripMap = _tripJson(
        id: 'trip-live-1',
        title: 'Retezat Ridge',
        startDate: DateTime.utc(2026, 12, 10, 8, 0),
        endDate: DateTime.utc(2026, 12, 10, 17, 0),
        inviteCode: 'RETE2345',
      );
      final adapter = _FakeAdapter((options) async {
        if (options.method == 'GET' && options.path.endsWith('/trips')) {
          return _jsonBody(<String, Object?>{
            'trips': [tripMap],
          });
        }
        if (options.method == 'POST' &&
            options.path.endsWith('/trips/trip-live-1/activate-group')) {
          tripMap = Map<String, dynamic>.from(tripMap)
            ..['liveGroupCode'] = 'LIVE4567';
          return _jsonBody(<String, Object?>{
            'liveGroupCode': 'LIVE4567',
            'trip': tripMap,
          });
        }
        throw StateError('Unexpected ${options.method} ${options.path}');
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        _wrapScreen(
          dio: dio,
          cacheDir: tempDir,
          nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
        ),
      );
      await _settle(tester);

      await tester.tap(find.text('Start live group'));
      await _settle(tester);

      expect(find.text('Live group active (LIVE4567)'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('planned-trip-live-badge-trip-live-1')),
        findsOneWidget,
      );
      expect(find.textContaining('LIVE4567'), findsWidgets);
    },
  );

  testWidgets('owner delete is guarded by confirmation dialog', (tester) async {
    var deleted = false;
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET' && options.path.endsWith('/trips')) {
        return _jsonBody(<String, Object?>{
          'trips': deleted
              ? const <Object?>[]
              : [
                  _tripJson(
                    id: 'trip-del-1',
                    title: 'Owned Trip',
                    startDate: DateTime.utc(2026, 12, 15, 8, 0),
                    endDate: DateTime.utc(2026, 12, 15, 17, 0),
                    isOwner: true,
                  ),
                  _tripJson(
                    id: 'trip-guest-1',
                    title: 'Joined Trip',
                    startDate: DateTime.utc(2026, 12, 16, 8, 0),
                    endDate: DateTime.utc(2026, 12, 16, 17, 0),
                    isOwner: false,
                  ),
                ],
        });
      }
      if (options.method == 'DELETE' &&
          options.path.endsWith('/trips/trip-del-1')) {
        deleted = true;
        return _jsonBody(<String, Object?>{'ok': true});
      }
      throw StateError('Unexpected ${options.method} ${options.path}');
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
      ..httpClientAdapter = adapter;

    await tester.pumpWidget(
      _wrapScreen(
        dio: dio,
        cacheDir: tempDir,
        nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
      ),
    );
    await _settle(tester);

    expect(
      find.byKey(const ValueKey('planned-trip-delete-trip-del-1')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('planned-trip-delete-trip-guest-1')),
      findsNothing,
    );

    await tester.tap(
      find.byKey(const ValueKey('planned-trip-delete-trip-del-1')),
    );
    await _settle(tester);

    // Cancel first -> trip stays
    await tester.tap(find.text('Cancel'));
    await _settle(tester);
    expect(find.text('Owned Trip'), findsOneWidget);
    expect(deleted, isFalse);

    // Confirm delete -> trip removed
    await tester.tap(
      find.byKey(const ValueKey('planned-trip-delete-trip-del-1')),
    );
    await _settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await _settle(tester);

    expect(deleted, isTrue);
    expect(find.text('Owned Trip'), findsNothing);
    expect(find.text('Joined Trip'), findsOneWidget);
  });

  testWidgets('quick join-by-code joins trip cleanly from header action', (
    tester,
  ) async {
    var joined = false;
    final adapter = _FakeAdapter((options) async {
      if (options.method == 'GET') {
        return _jsonBody(<String, Object?>{'trips': const <Object?>[]});
      }
      if (options.method == 'POST' && options.path.endsWith('/join')) {
        joined = true;
        return _jsonBody(
          _tripJson(
            id: 'trip-joined-9',
            title: 'Apuseni Weekend',
            startDate: DateTime.utc(2026, 12, 18, 8, 0),
            endDate: DateTime.utc(2026, 12, 19, 17, 0),
            inviteCode: 'K7P42X9M',
            isOwner: false,
            companionsCount: 4,
          ),
        );
      }
      throw StateError('Unexpected ${options.method} ${options.path}');
    });
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
      ..httpClientAdapter = adapter;

    await tester.pumpWidget(
      _wrapScreen(
        dio: dio,
        cacheDir: tempDir,
        nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
      ),
    );
    await _settle(tester);

    await tester.tap(find.byKey(const ValueKey('planned-trips-join-action')));
    await _settle(tester);

    await tester.enterText(
      find.byKey(const ValueKey('join-trip-code-input')),
      'k7p4 2x9m',
    );
    await tester.tap(find.byKey(const ValueKey('join-trip-submit-button')));
    await _settle(tester);

    expect(joined, isTrue);
    expect(find.text('Apuseni Weekend'), findsOneWidget);
    expect(find.text('4 companions'), findsOneWidget);
  });

  for (final locale in const [Locale('en'), Locale('ro')]) {
    testWidgets(
      'zero RenderFlex overflow at 320px width and textScale 1.3 in ${locale.languageCode}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        final adapter = _FakeAdapter((_) async {
          return _jsonBody(<String, Object?>{
            'trips': [
              _tripJson(
                id: 'narrow-up',
                title:
                    'Creasta Pietrei Craiului - Traversare Completa Nord-Sud',
                massifId: 'piatra-craiului',
                startDate: DateTime.utc(2026, 12, 5, 7, 0),
                endDate: DateTime.utc(2026, 12, 6, 18, 0),
                inviteCode: 'NARR2345',
                liveGroupCode: 'LIVE9876',
                sportMode: 'skiTouring',
                notes: 'Coltari, piolet si frontala obligatoriu pentru creasta',
                isOwner: true,
                companionsCount: 5,
              ),
              _tripJson(
                id: 'narrow-past',
                title: 'Tura de toamna in Masivul Ciucas',
                startDate: DateTime.utc(2026, 10, 12, 8, 0),
                endDate: DateTime.utc(2026, 10, 12, 17, 0),
                inviteCode: 'PAST9999',
                sportMode: 'snowshoe',
                isOwner: false,
                companionsCount: 2,
              ),
            ],
          });
        });
        final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'))
          ..httpClientAdapter = adapter;

        await tester.pumpWidget(
          _wrapScreen(
            dio: dio,
            cacheDir: tempDir,
            locale: locale,
            textScale: 1.3,
            nowProvider: () => DateTime.utc(2026, 11, 26, 12, 0),
          ),
        );
        await _settle(tester);
        expect(tester.takeException(), isNull);

        // Open create trip sheet at 320px + 1.3x scale and ensure zero overflow.
        final l10n = AppLocalizations.of(
          tester.element(find.byType(PlannedTripsScreen)),
        )!;
        await tester.tap(find.text(l10n.plannedTripCreateButton));
        await _settle(tester);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
