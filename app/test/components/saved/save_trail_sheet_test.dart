import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/saved/save_trail_sheet.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/saved/my_collections_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/services/list_api.dart';
import 'package:hiiko/util/account_gate.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

class _RecordingTrailNotifier extends TrailNotifier {
  _RecordingTrailNotifier(this._trail);
  final Trail _trail;
  final List<String> likedBy = [];
  final List<String> unlikedBy = [];
  bool failLike = false;

  @override
  Future<Trail> build(String id) async => _trail;

  @override
  Future<void> like(String actorId) async {
    if (failLike) throw Exception('like failed');
    likedBy.add(actorId);
  }

  @override
  Future<void> unlike(String actorId) async {
    if (failLike) throw Exception('unlike failed');
    unlikedBy.add(actorId);
  }
}

class _RecordingDownloader extends DownloadingTrailIds {
  final List<String> downloadedTrailIds = [];

  @override
  Set<String> build() => const {};

  @override
  Future<void> download(Trail trail, {bool silent = false}) async {
    downloadedTrailIds.add(trail.id);
  }
}

class _RecordingListApi extends ListApi {
  _RecordingListApi() : super(Dio());

  final List<({String listId, String trailId})> added = [];
  final List<({String listId, String trailId})> removed = [];
  final List<({String name, bool public, List<String> trails})> created = [];
  bool failCreate = false;
  bool failMutate = false;

  @override
  Future<HiikoList> addTrail(String id, String trailId) async {
    if (failMutate) throw Exception('addTrail failed');
    added.add((listId: id, trailId: trailId));
    return HiikoList(id: id, name: 'Test', trails: [trailId]);
  }

  @override
  Future<HiikoList> removeTrail(String id, String trailId) async {
    if (failMutate) throw Exception('removeTrail failed');
    removed.add((listId: id, trailId: trailId));
    return HiikoList(id: id, name: 'Test', trails: const []);
  }

  @override
  Future<HiikoList> create({
    required String name,
    required String author,
    bool public = false,
    List<String> trails = const [],
    String? description,
  }) async {
    if (failCreate) throw Exception('boom');
    created.add((name: name, public: public, trails: trails));
    return HiikoList(
      id: 'new-list-1',
      name: name,
      public: public,
      author: author,
      trails: trails,
    );
  }
}

UserEntity _signedInUser() => UserEntity(
  id: 'user-1',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-me',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Widget _sheetHost({
  required UserEntity? user,
  required Trail trail,
  required _RecordingTrailNotifier trailNotifier,
  required _RecordingDownloader downloader,
  required _RecordingListApi listApi,
  List<HiikoList> ownedLists = const [],
  Set<String> downloadedIds = const {},
  bool isOnline = true,
  bool preselectDownload = false,
  AccountGateFn? accountGate,
}) {
  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      onlineStatusProvider.overrideWith(() => _StubOnline(isOnline)),
      trailProvider(trail.id).overrideWith(() => trailNotifier),
      downloadingTrailIdsProvider.overrideWith(() => downloader),
      downloadedTrailIdsProvider.overrideWithValue(downloadedIds),
      ownedListsProvider.overrideWith((ref) async => ownedLists),
      listApiProvider.overrideWithValue(listApi),
      if (accountGate != null) accountGateProvider.overrideWithValue(accountGate),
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
      home: Scaffold(
        body: Consumer(
          builder: (context, ref, _) => Center(
            child: ElevatedButton(
              onPressed: () => showSaveTrailSheet(
                context,
                ref,
                trailId: trail.id,
                trailName: trail.name,
                preselectDownload: preselectDownload,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  final trail = Trail.empty().copyWith(id: 'trail-1', name: 'Vârful Omu');

  testWidgets(
    '(e) toggling collection checkboxes calls add/remove once',
    (tester) async {
      final trailNotifier = _RecordingTrailNotifier(trail);
      final downloader = _RecordingDownloader();
      final listApi = _RecordingListApi();
      final lists = [
        const HiikoList(
          id: 'list-unchecked',
          name: 'Weekend Bucegi',
          author: 'actor-me',
          trails: [],
        ),
        const HiikoList(
          id: 'list-checked',
          name: 'Preferate iarna',
          author: 'actor-me',
          trails: ['trail-1'],
        ),
      ];

      await tester.pumpWidget(
        _sheetHost(
          user: _signedInUser(),
          trail: trail,
          trailNotifier: trailNotifier,
          downloader: downloader,
          listApi: listApi,
          ownedLists: lists,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Salvează în…'), findsOneWidget);

      // Toggle unchecked -> checked: addTrail called once.
      await tester.tap(
        find.byKey(const ValueKey('save-sheet-collection-list-unchecked')),
      );
      await tester.pumpAndSettle();
      expect(listApi.added, [(listId: 'list-unchecked', trailId: 'trail-1')]);

      // Toggle checked -> unchecked: removeTrail called once.
      await tester.tap(
        find.byKey(const ValueKey('save-sheet-collection-list-checked')),
      );
      await tester.pumpAndSettle();
      expect(listApi.removed, [(listId: 'list-checked', trailId: 'trail-1')]);
    },
  );

  testWidgets(
    '(e) offline disables collection and favorite rows with offline_title hint',
    (tester) async {
      final trailNotifier = _RecordingTrailNotifier(trail);
      final downloader = _RecordingDownloader();
      final listApi = _RecordingListApi();
      const lists = [
        HiikoList(
          id: 'list-1',
          name: 'Weekend Bucegi',
          author: 'actor-me',
          trails: [],
        ),
      ];

      await tester.pumpWidget(
        _sheetHost(
          user: _signedInUser(),
          trail: trail,
          trailNotifier: trailNotifier,
          downloader: downloader,
          listApi: listApi,
          ownedLists: lists,
          isOnline: false,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Ești offline'), findsAtLeastNWidgets(1));

      final checkbox = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('save-sheet-collection-list-1')),
      );
      expect(checkbox.onChanged, isNull);

      final favTile = tester.widget<ListTile>(
        find.byKey(const ValueKey('save-sheet-favorite-row')),
      );
      expect(favTile.enabled, isFalse);

      // Tapping disabled rows triggers no mutations.
      await tester.tap(
        find.byKey(const ValueKey('save-sheet-collection-list-1')),
      );
      await tester.tap(find.byKey(const ValueKey('save-sheet-favorite-row')));
      await tester.pumpAndSettle();
      expect(listApi.added, isEmpty);
      expect(trailNotifier.likedBy, isEmpty);
    },
  );

  testWidgets('(e) preselectDownload: true only highlights; download starts on tap and shows the saved toast', (
    tester,
  ) async {
    final trailNotifier = _RecordingTrailNotifier(trail);
    final downloader = _RecordingDownloader();
    final listApi = _RecordingListApi();

    await tester.pumpWidget(
      _sheetHost(
        user: _signedInUser(),
        trail: trail,
        trailNotifier: trailNotifier,
        downloader: downloader,
        listApi: listApi,
        preselectDownload: true,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(downloader.downloadedTrailIds, isEmpty);
    final downloadRow = tester.widget<ListTile>(
      find.byKey(const ValueKey('save-sheet-download-row')),
    );
    expect(downloadRow.tileColor, isNotNull);

    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('save-sheet-download-row'))),
    );
    await tester.tap(find.byKey(const ValueKey('save-sheet-download-row')));
    await tester.pumpAndSettle();

    expect(downloader.downloadedTrailIds, ['trail-1']);
    expect(
      container.read(toastProvider).map((t) => t.text),
      contains('Salvat. Îl găsești în Salvate.'),
    );
  });

  testWidgets('creating a collection that fails shows an error toast instead of throwing', (
    tester,
  ) async {
    final listApi = _RecordingListApi()..failCreate = true;
    await tester.pumpWidget(
      _sheetHost(
        user: _signedInUser(),
        trail: trail,
        trailNotifier: _RecordingTrailNotifier(trail),
        downloader: _RecordingDownloader(),
        listApi: listApi,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(
      tester.element(find.byKey(const ValueKey('save-sheet-new-collection'))),
    );
    await tester.tap(find.byKey(const ValueKey('save-sheet-new-collection')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('create-collection-name-field')),
      'Nou',
    );
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(container.read(toastProvider).last.type, ToastType.error);
  });

  testWidgets(
    'S0-20: favorite and collection toggle failures revert state and show a visible error',
    (tester) async {
      final trailNotifier = _RecordingTrailNotifier(trail)..failLike = true;
      final listApi = _RecordingListApi()..failMutate = true;
      const lists = [
        HiikoList(
          id: 'list-err',
          name: 'Weekend Bucegi',
          author: 'actor-me',
          trails: [],
        ),
      ];

      await tester.pumpWidget(
        _sheetHost(
          user: _signedInUser(),
          trail: trail,
          trailNotifier: trailNotifier,
          downloader: _RecordingDownloader(),
          listApi: listApi,
          ownedLists: lists,
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(
        tester.element(find.byKey(const ValueKey('save-sheet-favorite-row'))),
      );

      // 1. Failing favorite toggle reverts heart icon and surfaces error.
      await tester.tap(find.byKey(const ValueKey('save-sheet-favorite-row')));
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.favorite_border), findsOneWidget);
      expect(
        container.read(toastProvider).any(
          (t) => t.type == ToastType.error && t.text == 'Ceva nu a mers bine',
        ),
        isTrue,
      );
      expect(find.byKey(const ValueKey('save-sheet-error')), findsOneWidget);
      expect(find.text('Ceva nu a mers bine'), findsWidgets);

      // 2. Failing collection toggle reverts checkbox and surfaces error.
      final toastsBefore = container.read(toastProvider).length;
      await tester.tap(
        find.byKey(const ValueKey('save-sheet-collection-list-err')),
      );
      await tester.pumpAndSettle();

      final checkbox = tester.widget<CheckboxListTile>(
        find.byKey(const ValueKey('save-sheet-collection-list-err')),
      );
      expect(checkbox.value, isFalse);
      expect(container.read(toastProvider).length, greaterThan(toastsBefore));
      expect(container.read(toastProvider).last.type, ToastType.error);
      expect(find.byKey(const ValueKey('save-sheet-error')), findsOneWidget);
    },
  );

  testWidgets('guest sees download row and sign-in line triggering AccountReason.collections', (
    tester,
  ) async {
    final trailNotifier = _RecordingTrailNotifier(trail);
    final downloader = _RecordingDownloader();
    final listApi = _RecordingListApi();
    final reasons = <AccountReason>[];

    await tester.pumpWidget(
      _sheetHost(
        user: null,
        trail: trail,
        trailNotifier: trailNotifier,
        downloader: downloader,
        listApi: listApi,
        accountGate: (context, ref, reason) async {
          reasons.add(reason);
          return false;
        },
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();

    expect(find.text('Descarcă pentru offline'), findsOneWidget);
    expect(
      find.text(
        'Intră în cont ca să-ți păstrezi favoritele și colecțiile pe orice telefon.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Intră în cont'));
    await tester.pumpAndSettle();
    expect(reasons, [AccountReason.collections]);
  });
}
