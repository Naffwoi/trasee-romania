import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/hiiko_no_results.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/search_history_item.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/search/global_search_provider.dart';
import 'package:hiiko/provider/search/search_history_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/global_search_screen.dart';

class _StubCategories extends CategoryNotifier {
  @override
  Future<List<Category>> build() async => const [];
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubOnlineStatus extends OnlineStatus {
  _StubOnlineStatus(this._initial);
  final bool _initial;
  int refreshCalls = 0;

  @override
  bool build() => _initial;

  @override
  Future<bool> refresh() async {
    refreshCalls++;
    return state;
  }
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  _StubTrailLibrary(this._trails);
  final List<Trail> _trails;

  @override
  List<Trail> build() => _trails;
}

class _StubSearchHistory extends SearchHistoryNotifier {
  @override
  List<SearchHistoryItem> build() => const [];

  @override
  void record(SearchHistoryItem item) {}
}

class _RecordingFailingAdapter implements HttpClientAdapter {
  _RecordingFailingAdapter(this.type);
  final DioExceptionType type;
  int requestCount = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requestCount++;
    throw DioException(requestOptions: options, type: type);
  }

  @override
  void close({bool force = false}) {}
}

Dio _failingDio(_RecordingFailingAdapter adapter) {
  final dio = Dio(BaseOptions(baseUrl: 'https://server.example/api/v1'));
  dio.httpClientAdapter = adapter;
  return dio;
}

List<Trail> _sampleDownloadedTrails() => [
  Trail.empty().copyWith(
    id: 'trail-bucegi',
    name: 'Babele - Vârful Omu',
    location: 'Munții Bucegi',
    description: 'Traseu clasic pe platoul Bucegilor',
    distance: 11200,
    elevationGain: 650,
    duration: 210,
    lat: 45.445,
    lon: 25.456,
  ),
  Trail.empty().copyWith(
    id: 'trail-fagaras',
    name: 'Bâlea Lac - Vârful Moldoveanu',
    location: 'Munții Făgăraș',
    description: 'Creasta principală din Făgăraș',
    distance: 18500,
    elevationGain: 1200,
    duration: 420,
    lat: 45.600,
    lon: 24.736,
  ),
];

void main() {
  group('S0-18 — GlobalSearchNotifier offline local search', () {
    test(
      'when offline, skips network requests and searches downloaded trails diacritic-insensitively',
      () async {
        final adapter = _RecordingFailingAdapter(
          DioExceptionType.connectionError,
        );
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(() => _StubOnlineStatus(false)),
            apiProvider.overrideWithValue(_failingDio(adapter)),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(_sampleDownloadedTrails()),
            ),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(globalSearchProvider, (_, _) {});
        addTearDown(sub.close);

        container.read(globalSearchProvider.notifier).setQuery('fagaras');
        await Future<void>.delayed(const Duration(milliseconds: 600));

        final state = container.read(globalSearchProvider);
        expect(adapter.requestCount, 0);
        expect(state.isOffline, isTrue);
        expect(state.trails.map((t) => t.id).toList(), ['trail-fagaras']);
      },
    );

    test(
      'when optimistically online but backend fails with connectionError, marks offline and falls back to local downloaded trails',
      () async {
        final adapter = _RecordingFailingAdapter(
          DioExceptionType.connectionError,
        );
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(() => _StubOnlineStatus(true)),
            apiProvider.overrideWithValue(_failingDio(adapter)),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(_sampleDownloadedTrails()),
            ),
          ],
        );
        addTearDown(container.dispose);

        final sub = container.listen(globalSearchProvider, (_, _) {});
        addTearDown(sub.close);

        container.read(globalSearchProvider.notifier).setQuery('Bucegi');
        await Future<void>.delayed(const Duration(milliseconds: 600));

        final state = container.read(globalSearchProvider);
        expect(adapter.requestCount, greaterThan(0));
        expect(state.isOffline, isTrue);
        expect(state.trails.map((t) => t.id).toList(), ['trail-bucegi']);
      },
    );
  });

  group('S0-18 — GlobalSearchScreen offline UX', () {
    testWidgets(
      'offline search matching a downloaded trail shows offline banner + local trail (not HiikoNoResults)',
      (tester) async {
        final adapter = _RecordingFailingAdapter(
          DioExceptionType.connectionError,
        );
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(() => _StubOnlineStatus(false)),
            apiProvider.overrideWithValue(_failingDio(adapter)),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(_sampleDownloadedTrails()),
            ),
            searchHistoryProvider.overrideWith(_StubSearchHistory.new),
            categoryProvider.overrideWith(_StubCategories.new),
            subcategoryProvider.overrideWith(_StubSubcategories.new),
            unitProvider.overrideWithValue('metric'),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: GlobalSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Bucegi');
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('ro'));
        expect(find.byType(HiikoNoResults), findsNothing);
        expect(find.text(l10n.searchOfflineBanner), findsOneWidget);
        expect(find.text('Babele - Vârful Omu'), findsOneWidget);
      },
    );

    testWidgets(
      'offline search with no matching downloaded trail shows offline message instead of generic HiikoNoResults',
      (tester) async {
        final adapter = _RecordingFailingAdapter(
          DioExceptionType.connectionError,
        );
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(() => _StubOnlineStatus(false)),
            apiProvider.overrideWithValue(_failingDio(adapter)),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(_sampleDownloadedTrails()),
            ),
            searchHistoryProvider.overrideWith(_StubSearchHistory.new),
            categoryProvider.overrideWith(_StubCategories.new),
            subcategoryProvider.overrideWith(_StubSubcategories.new),
            unitProvider.overrideWithValue('metric'),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: GlobalSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Retezat');
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('ro'));
        expect(find.byType(HiikoNoResults), findsNothing);
        expect(find.text(l10n.offline_title), findsOneWidget);
        expect(find.text(l10n.searchOfflineEmptyBody('Retezat')), findsOneWidget);
        expect(find.text(l10n.offline_try_again), findsOneWidget);
      },
    );

    testWidgets(
      'offline search in non-trail category shows offline category unavailable message instead of HiikoNoResults',
      (tester) async {
        final adapter = _RecordingFailingAdapter(
          DioExceptionType.connectionError,
        );
        final container = ProviderContainer(
          overrides: [
            onlineStatusProvider.overrideWith(() => _StubOnlineStatus(false)),
            apiProvider.overrideWithValue(_failingDio(adapter)),
            trailLibraryProvider.overrideWith(
              () => _StubTrailLibrary(_sampleDownloadedTrails()),
            ),
            searchHistoryProvider.overrideWith(_StubSearchHistory.new),
            categoryProvider.overrideWith(_StubCategories.new),
            subcategoryProvider.overrideWith(_StubSubcategories.new),
            unitProvider.overrideWithValue('metric'),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: GlobalSearchScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.enterText(find.byType(TextField), 'Bucegi');
        await tester.pump(const Duration(milliseconds: 600));
        await tester.pumpAndSettle();

        // Switch to Locations chip while offline.
        container
            .read(globalSearchProvider.notifier)
            .setCategory(GlobalSearchCategory.locations);
        await tester.pumpAndSettle();

        final l10n = lookupAppLocalizations(const Locale('ro'));
        expect(find.byType(HiikoNoResults), findsNothing);
        expect(find.text(l10n.searchOfflineCategoryUnavailable), findsOneWidget);
      },
    );
  });
}
