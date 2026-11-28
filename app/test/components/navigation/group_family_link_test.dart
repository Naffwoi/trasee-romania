import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/navigation/group_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/account_gate.dart';

class _FakeWatchAdapter implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  Map<String, dynamic> postResponse = const {
    'token': 'tok-abc123',
    'url': 'https://trasee.skillfy.ro/unde/tok-abc123',
    'expiresAt': '2026-11-21T10:00:00Z',
  };

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (options.method == 'DELETE') {
      return ResponseBody.fromString('', 204);
    }
    return ResponseBody.fromString(
      jsonEncode(postResponse),
      201,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _FakeTrailLiveService extends TrailLiveService {
  _FakeTrailLiveService()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1')),
        tokenLoader: () async =>
            '0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef',
      );

  final List<String> createdForCodes = [];
  final List<String> revokedForCodes = [];
  String nextUrl = 'https://trasee.skillfy.ro/unde/tok-family-1';

  @override
  Future<({String token, String url, DateTime? expiresAt})> createWatchLink(
    String code,
  ) async {
    createdForCodes.add(code);
    return (
      token: 'tok-family-1',
      url: nextUrl,
      expiresAt: DateTime.utc(2026, 11, 21, 10, 0),
    );
  }

  @override
  Future<void> revokeWatchLink(String code) async {
    revokedForCodes.add(code);
  }
}

void main() {
  group('TrailLiveService family watch link HTTP client', () {
    test('createWatchLink POSTs /live/groups/{code}/watch and parses result', () async {
      final adapter = _FakeWatchAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async =>
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );

      final created = await service.createWatchLink('k7p4 2x9m');
      expect(created.token, 'tok-abc123');
      expect(created.url, 'https://trasee.skillfy.ro/unde/tok-abc123');
      expect(created.expiresAt, DateTime.utc(2026, 11, 21, 10, 0));
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'POST');
      expect(adapter.requests.first.path, '/live/groups/K7P42X9M/watch');
    });

    test('revokeWatchLink DELETEs /live/groups/{code}/watch', () async {
      final adapter = _FakeWatchAdapter();
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;
      final service = TrailLiveService(
        dio: dio,
        tokenLoader: () async =>
            'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
      );

      await service.revokeWatchLink('K7P42X9M');
      expect(adapter.requests, hasLength(1));
      expect(adapter.requests.first.method, 'DELETE');
      expect(adapter.requests.first.path, '/live/groups/K7P42X9M/watch');
    });
  });

  group('LiveGroupSheet family watch link UI (DD-3.12)', () {
    Widget buildHarness({
      required ValueNotifier<GroupSessionModel?> sessionNotifier,
      required _FakeTrailLiveService fakeService,
      bool isOnline = true,
      Future<GroupSessionModel?> Function(String name)? onCreateGroup,
      Future<void> Function(String text)? onShareText,
      Future<bool> Function(BuildContext, WidgetRef, AccountReason)? accountGate,
    }) {
      return ProviderScope(
        overrides: [
          trailLiveServiceProvider.overrideWithValue(fakeService),
          if (accountGate != null)
            accountGateProvider.overrideWithValue(accountGate),
        ],
        child: MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('ro'),
          home: Scaffold(
            body: SingleChildScrollView(
              child: LiveGroupSheet(
                sessionListenable: sessionNotifier,
                isOnline: isOnline,
                initialDisplayName: 'Grigore',
                onCreateGroup:
                    onCreateGroup ??
                    (name) async {
                      final s = GroupSessionModel(
                        code: 'K7P42X9M',
                        selfMemberId: 'm1',
                        members: [
                          GroupMemberModel(
                            memberId: 'm1',
                            displayName: name,
                            lat: 45.4,
                            lon: 25.46,
                            isSelf: true,
                          ),
                        ],
                      );
                      sessionNotifier.value = s;
                      return s;
                    },
                onJoinGroup: (_, _) async => null,
                onLeaveGroup: () async => sessionNotifier.value = null,
                onShareText: onShareText,
              ),
            ),
          ),
        ),
      );
    }

    testWidgets(
      'tapping family link creates watch link, shares URL, shows active state + banner, and Stop revokes',
      (tester) async {
        final fakeService = _FakeTrailLiveService();
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm1',
            members: [
              GroupMemberModel(
                memberId: 'm1',
                displayName: 'Grigore',
                lat: 45.4,
                lon: 25.46,
                isSelf: true,
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        String? sharedText;
        await tester.pumpWidget(
          buildHarness(
            sessionNotifier: sessionNotifier,
            fakeService: fakeService,
            onShareText: (t) async => sharedText = t,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Link pentru familie'), findsOneWidget);
        expect(find.text('Familia vede grupul'), findsNothing);

        await tester.tap(find.byKey(const ValueKey('group-family-link-row')));
        await tester.pumpAndSettle();

        expect(fakeService.createdForCodes, ['K7P42X9M']);
        expect(
          sharedText,
          'Vezi unde sunt pe munte: https://trasee.skillfy.ro/unde/tok-family-1',
        );
        expect(find.text('Linkul e activ'), findsOneWidget);
        expect(find.text('Oprește linkul'), findsOneWidget);
        expect(find.text('Familia vede grupul'), findsOneWidget);

        await tester.tap(
          find.byKey(const ValueKey('group-family-link-stop-btn')),
        );
        await tester.pumpAndSettle();

        expect(fakeService.revokedForCodes, ['K7P42X9M']);
        expect(find.text('Linkul e activ'), findsNothing);
        expect(find.text('Familia vede grupul'), findsNothing);
      },
    );

    testWidgets(
      'solo hiker tapping family link runs AccountReason.createGroup gate and creates group first',
      (tester) async {
        final fakeService = _FakeTrailLiveService();
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(null);
        addTearDown(sessionNotifier.dispose);

        final gateReasons = <AccountReason>[];
        var allowGate = false;
        String? sharedText;

        await tester.pumpWidget(
          buildHarness(
            sessionNotifier: sessionNotifier,
            fakeService: fakeService,
            onShareText: (t) async => sharedText = t,
            accountGate: (ctx, ref, reason) async {
              gateReasons.add(reason);
              return allowGate;
            },
          ),
        );
        await tester.pumpAndSettle();

        // First tap: gate denies -> no group, no watch link.
        await tester.tap(find.byKey(const ValueKey('group-family-link-row')));
        await tester.pumpAndSettle();

        expect(gateReasons, [AccountReason.createGroup]);
        expect(sessionNotifier.value, isNull);
        expect(fakeService.createdForCodes, isEmpty);

        // Second tap: gate allows -> creates group, creates watch link, shares URL.
        allowGate = true;
        await tester.tap(find.byKey(const ValueKey('group-family-link-row')));
        await tester.pumpAndSettle();

        expect(gateReasons, [
          AccountReason.createGroup,
          AccountReason.createGroup,
        ]);
        expect(sessionNotifier.value?.code, 'K7P42X9M');
        expect(fakeService.createdForCodes, ['K7P42X9M']);
        expect(
          sharedText,
          'Vezi unde sunt pe munte: https://trasee.skillfy.ro/unde/tok-family-1',
        );
      },
    );

    testWidgets('offline disables family link row with offline note', (
      tester,
    ) async {
      final fakeService = _FakeTrailLiveService();
      final sessionNotifier = ValueNotifier<GroupSessionModel?>(
        const GroupSessionModel(
          code: 'K7P42X9M',
          selfMemberId: 'm1',
          members: [],
        ),
      );
      addTearDown(sessionNotifier.dispose);

      await tester.pumpWidget(
        buildHarness(
          sessionNotifier: sessionNotifier,
          fakeService: fakeService,
          isOnline: false,
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.text('Linkul pentru familie merge doar cu semnal.'),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('group-family-link-row')));
      await tester.pumpAndSettle();

      expect(fakeService.createdForCodes, isEmpty);
    });

    testWidgets(
      'shows Familia vede grupul banner to every member when session.watchActive is true',
      (tester) async {
        final fakeService = _FakeTrailLiveService();
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm-other',
            watchActive: true,
            members: [
              GroupMemberModel(
                memberId: 'm-other',
                displayName: 'Maria',
                lat: 45.4,
                lon: 25.46,
                isSelf: true,
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        await tester.pumpWidget(
          buildHarness(
            sessionNotifier: sessionNotifier,
            fakeService: fakeService,
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byKey(const ValueKey('group-family-watching-banner')),
          findsOneWidget,
        );
        expect(find.text('Familia vede grupul'), findsOneWidget);
      },
    );

    testWidgets(
      'S0-4: +30 min ETA shows success toast only when request succeeds, and error otherwise',
      (tester) async {
        final fakeService = _FakeTrailLiveService();
        final sessionNotifier = ValueNotifier<GroupSessionModel?>(
          const GroupSessionModel(
            code: 'K7P42X9M',
            selfMemberId: 'm1',
            watchActive: true,
            members: [
              GroupMemberModel(
                memberId: 'm1',
                displayName: 'Grigore',
                lat: 45.4,
                lon: 25.46,
                isSelf: true,
              ),
            ],
          ),
        );
        addTearDown(sessionNotifier.dispose);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              trailLiveServiceProvider.overrideWithValue(fakeService),
            ],
            child: MaterialApp(
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              locale: const Locale('ro'),
              home: Scaffold(
                body: SingleChildScrollView(
                  child: LiveGroupSheet(
                    sessionListenable: sessionNotifier,
                    isOnline: false,
                    initialDisplayName: 'Grigore',
                    onCreateGroup: (_) async => null,
                    onJoinGroup: (_, _) async => null,
                    onLeaveGroup: () async {},
                    onExtendWatchEta30m: (_) async {
                      throw StateError('network down');
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(
          find.byKey(const ValueKey('group-watch-extend-30m-btn')),
        );
        await tester.pumpAndSettle();

        final roL10n = lookupAppLocalizations(const Locale('ro'));
        expect(find.text(roL10n.liveCheckInExtendedToast), findsNothing);
        expect(find.text('Linkul e activ · +30 min'), findsNothing);
        expect(
          find.byKey(const ValueKey('group-watch-extend-error-snackbar')),
          findsOneWidget,
        );
      },
    );
  });
}
