import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trail_list_item.dart';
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
import 'package:hiiko/services/trail_live_service.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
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

class _CountingAdapter implements HttpClientAdapter {
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    return ResponseBody.fromString(
      jsonEncode(<String, Object?>{
        'activeHikers30m': 0,
        'reports': const <Object?>[],
        'sosAlerts': const <Object?>[],
      }),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets('list detail builds only visible trail rows', (tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final adapter = _CountingAdapter();
    final service = TrailLiveService(
      dio: Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter,
      tokenLoader: () async => 'a' * 64,
    );
    final trails = List.generate(
      40,
      (i) => Trail.mock().copyWith(id: 'trail-$i', name: 'Trail $i'),
    );
    final list = HiikoList(
      id: 'list-1',
      name: 'Lista',
      expand: ListExpand(trails: trails),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          listProvider('list-1').overrideWith(() => _StubList(list)),
          trailLiveServiceProvider.overrideWithValue(service),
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
          home: const ListDetailScreen(id: 'list-1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final built = tester.widgetList(find.byType(TrailListItem)).length;
    expect(built, greaterThan(0));
    expect(built, lessThan(40), reason: 'rows must be lazy');
    expect(adapter.requests, lessThan(20), reason: 'only visible rows fetch');
  });
}
