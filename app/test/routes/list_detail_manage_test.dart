import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/list.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/list_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/routes/list_detail_screen.dart';
import 'package:hiiko/services/list_api.dart';
import 'package:hiiko/services/trail_live_service.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubList extends ListNotifier {
  _StubList(this._list);
  final HiikoList _list;

  @override
  Future<HiikoList> build(String id) async => _list;
}

class _StubCategories extends CategoryNotifier {
  @override
  Future<List<Category>> build() async => const [];
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _EmptyLiveAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'activeHikers30m': 0,
        'reports': const <Object?>[],
        'sosAlerts': const <Object?>[],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RecordingListApi extends ListApi {
  _RecordingListApi() : super(Dio());

  final List<({String id, String name})> renamed = [];
  final List<({String id, bool public})> publicChanges = [];
  final List<({String listId, String trailId})> removedTrails = [];
  final List<String> deleted = [];

  @override
  Future<HiikoList> rename(String id, {required String name}) async {
    renamed.add((id: id, name: name));
    return HiikoList(id: id, name: name);
  }

  @override
  Future<HiikoList> setPublic(String id, {required bool public}) async {
    publicChanges.add((id: id, public: public));
    return HiikoList(id: id, name: 'Colecție', public: public);
  }

  @override
  Future<HiikoList> removeTrail(String id, String trailId) async {
    removedTrails.add((listId: id, trailId: trailId));
    return HiikoList(id: id, name: 'Colecție');
  }

  @override
  Future<void> delete(String id) async {
    deleted.add(id);
  }
}

class _FailingListApi extends _RecordingListApi {
  Never _boom() =>
      throw DioException(requestOptions: RequestOptions(path: '/x'));

  @override
  Future<HiikoList> rename(String id, {required String name}) async =>
      _boom();

  @override
  Future<HiikoList> setPublic(String id, {required bool public}) async =>
      _boom();

  @override
  Future<HiikoList> removeTrail(String id, String trailId) async => _boom();

  @override
  Future<void> delete(String id) async => _boom();
}

UserEntity _userWithActor(String actorId) => UserEntity(
  id: 'user-$actorId',
  collectionId: 'users',
  collectionName: 'users',
  actorId: actorId,
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Widget _buildScreen({
  required UserEntity? user,
  required HiikoList list,
  required _RecordingListApi listApi,
}) {
  final liveService = TrailLiveService(
    dio: Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
      ..httpClientAdapter = _EmptyLiveAdapter(),
    tokenLoader: () async => 'a' * 64,
  );

  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      listProvider(list.id).overrideWith(() => _StubList(list)),
      listApiProvider.overrideWithValue(listApi),
      trailLiveServiceProvider.overrideWithValue(liveService),
      unitProvider.overrideWithValue('metric'),
      categoryProvider.overrideWith(_StubCategories.new),
      subcategoryProvider.overrideWith(_StubSubcategories.new),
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
      home: ListDetailScreen(id: list.id),
    ),
  );
}

void main() {
  final trail1 = Trail.mock().copyWith(id: 'trail-1', name: 'Vârful Omu');
  final list = HiikoList(
    id: 'list-1',
    name: 'Weekend în Bucegi',
    author: 'actor-owner',
    public: false,
    trails: const ['trail-1'],
    expand: ListExpand(trails: [trail1]),
  );

  testWidgets(
    '(f) author sees AppBar menu (Redenumește / Oricine o poate vedea / Șterge colecția) and remove-trail action',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final listApi = _RecordingListApi();

      await tester.pumpWidget(
        _buildScreen(
          user: _userWithActor('actor-owner'),
          list: list,
          listApi: listApi,
        ),
      );
      await tester.pumpAndSettle();

      // AppBar menu button visible for author.
      final menuBtn = find.byKey(const ValueKey('list-detail-menu-btn'));
      expect(menuBtn, findsOneWidget);

      await tester.tap(menuBtn);
      await tester.pumpAndSettle();

      expect(find.text('Redenumește'), findsOneWidget);
      expect(find.text('Oricine o poate vedea'), findsOneWidget);
      expect(find.text('Șterge colecția'), findsOneWidget);

      // Toggle public.
      await tester.tap(find.text('Oricine o poate vedea'));
      await tester.pumpAndSettle();
      expect(listApi.publicChanges, [(id: 'list-1', public: true)]);

      // Rename via dialog.
      await tester.tap(menuBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Redenumește'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Bucegi Toamna');
      await tester.tap(find.text('Salvează'));
      await tester.pumpAndSettle();
      expect(listApi.renamed, [(id: 'list-1', name: 'Bucegi Toamna')]);

      // Remove trail button on row.
      final removeBtn = find.byKey(const ValueKey('list-remove-trail-trail-1'));
      await tester.ensureVisible(removeBtn);
      expect(removeBtn, findsOneWidget);
      await tester.tap(removeBtn);
      await tester.pumpAndSettle();
      expect(listApi.removedTrails, [(listId: 'list-1', trailId: 'trail-1')]);

      // Delete collection confirmation dialog.
      await tester.tap(menuBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Șterge colecția'));
      await tester.pumpAndSettle();
      expect(
        find.text('Ștergi „Weekend în Bucegi”? Traseele rămân.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Șterge'));
      await tester.pumpAndSettle();
      expect(listApi.deleted, ['list-1']);
    },
  );

  testWidgets('(f) non-owner does not see AppBar menu or remove-trail action', (
    tester,
  ) async {
    final listApi = _RecordingListApi();

    await tester.pumpWidget(
      _buildScreen(
        user: _userWithActor('actor-someone-else'),
        list: list,
        listApi: listApi,
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const ValueKey('list-detail-menu-btn')), findsNothing);
    expect(
      find.byKey(const ValueKey('list-remove-trail-trail-1')),
      findsNothing,
    );
  });

  testWidgets(
    'failing collection actions show an error instead of failing silently',
    (tester) async {
      tester.view.physicalSize = const Size(800, 1400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _buildScreen(
          user: _userWithActor('actor-owner'),
          list: list,
          listApi: _FailingListApi(),
        ),
      );
      await tester.pumpAndSettle();

      final menuBtn = find.byKey(const ValueKey('list-detail-menu-btn'));

      await tester.tap(menuBtn);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Oricine o poate vedea'));
      await tester.pumpAndSettle();
      expect(find.text('Ceva nu a mers bine'), findsOneWidget);
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).first))
          .clearSnackBars();
      await tester.pumpAndSettle();

      final removeBtn = find.byKey(const ValueKey('list-remove-trail-trail-1'));
      await tester.ensureVisible(removeBtn);
      await tester.tap(removeBtn);
      await tester.pumpAndSettle();
      expect(find.text('Ceva nu a mers bine'), findsOneWidget);
    },
  );
}
