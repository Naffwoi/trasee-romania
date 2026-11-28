import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:objectbox/objectbox.dart';
import 'package:hiiko/entities/downloaded_tile_package_entity.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/region_download_state.dart';
import 'package:hiiko/models/region_hierarchy_row.dart';
import 'package:hiiko/models/region_status.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/region/tile_repository_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/routes/settings_offline_regions_screen.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/format.dart';

class _FakeStore implements Store {
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

class _StubRegionRepository extends RegionRepository {
  _StubRegionRepository(this._rows) : super(Dio(), _FakeStore());
  final List<RegionHierarchyRow> _rows;

  @override
  Future<List<RegionHierarchyRow>> refreshCatalogAndFetchHierarchy() async =>
      _rows;
}

class _StubRegionListNotifier extends RegionListNotifier {
  _StubRegionListNotifier(this._regions);
  final List<RegionEntity> _regions;

  @override
  List<RegionEntity> build() => _regions;
}

class _StubTileRepositoryStatus extends TileRepositoryStatus {
  @override
  Map<String, RegionDownloadState> build() => {};
}

class _StubOnlineStatus extends OnlineStatus {
  @override
  bool build() => true;
}

List<RegionHierarchyRow> _fixtureRows() => const [
  RegionHierarchyRow(
    id: 'europe',
    name: 'Europe',
    kind: RegionNodeKind.group,
    parent: '',
    path: 'europe',
    depth: 0,
  ),
  RegionHierarchyRow(
    id: 'ro-bucegi',
    name: 'Romania — Muntenia & Bucegi',
    kind: RegionNodeKind.leaf,
    parent: 'europe',
    path: 'europe.ro_bucegi',
    depth: 1,
  ),
];

RegionEntity _downloadedRegion({
  int vectorBytes = 256 * 1024 * 1024,
  DateTime? downloadedAtUtc,
}) {
  final region = RegionEntity(
    path: 'europe.ro_bucegi',
    id: 'ro-bucegi',
    name: 'Romania — Muntenia & Bucegi',
    minLon: 25.0,
    minLat: 45.0,
    maxLon: 26.0,
    maxLat: 46.0,
    version: '2026-11-01',
    lastDownloadedVersion: '2026-11-01',
    vectorUrl: '/api/v1/regions/ro-bucegi/download',
    vectorSize: vectorBytes,
    demUrl: '/api/v1/regions/ro-bucegi/download-dem',
    demSize: 64 * 1024 * 1024,
    catalogStatus: CatalogStatus.ready,
  );
  region.vectorPackage.target = DownloadedTilePackageEntity(
    status: PackageStatus.downloaded,
    sizeBytesOnDisk: vectorBytes,
    downloadedAtUtc: downloadedAtUtc,
  );
  return region;
}

Future<void> _pumpOfflineScreen(
  WidgetTester tester, {
  required List<RegionEntity> regions,
  List<RegionHierarchyRow>? rows,
  Locale locale = const Locale('en'),
  ThemeMode themeMode = ThemeMode.light,
  Size viewport = const Size(430, 932),
  double textScale = 1.0,
}) async {
  tester.view.physicalSize = viewport;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        onlineStatusProvider.overrideWith(_StubOnlineStatus.new),
        regionRepositoryProvider.overrideWithValue(
          _StubRegionRepository(rows ?? _fixtureRows()),
        ),
        regionListNotifierProvider.overrideWith(
          () => _StubRegionListNotifier(regions),
        ),
        tileRepositoryStatusProvider.overrideWith(
          _StubTileRepositoryStatus.new,
        ),
        downloadedTrailIdsProvider.overrideWithValue(const {}),
      ],
      child: MaterialApp(
        theme: ThemeData.light(useMaterial3: true),
        darkTheme: ThemeData.dark(useMaterial3: true),
        themeMode: themeMode,
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        locale: locale,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
        home: const SettingsOfflineRegionsScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ro');
    await initializeDateFormatting('en');
  });

  testWidgets(
    'offline-storage-bar renders offline_storage_empty when nothing is downloaded',
    (tester) async {
      await _pumpOfflineScreen(tester, regions: const [], rows: const []);
      final l10n = lookupAppLocalizations(const Locale('en'));

      final bar = find.byKey(const ValueKey('offline-storage-bar'));
      expect(bar, findsOneWidget);
      expect(
        find.descendant(of: bar, matching: find.text(l10n.offline_storage_empty)),
        findsOneWidget,
      );

      final indicator = tester.widget<LinearProgressIndicator>(
        find.descendant(
          of: bar,
          matching: find.byType(LinearProgressIndicator),
        ),
      );
      expect(indicator.value, 0.0);
      expect(indicator.color, HiikoTokens.forest);
      expect(indicator.backgroundColor, HiikoTokens.mint);
    },
  );

  testWidgets(
    'offline-storage-bar shows used storage, progress indicator, and last-updated timestamp',
    (tester) async {
      const usedBytes = 256 * 1024 * 1024;
      final region = _downloadedRegion(
        vectorBytes: usedBytes,
        downloadedAtUtc: DateTime.utc(2026, 11, 20, 14, 30),
      );

      await _pumpOfflineScreen(tester, regions: [region]);
      final l10n = lookupAppLocalizations(const Locale('en'));

      final bar = find.byKey(const ValueKey('offline-storage-bar'));
      expect(bar, findsOneWidget);
      expect(
        find.descendant(
          of: bar,
          matching: find.text(l10n.offline_storage_summary(formatBytes(usedBytes))),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: bar,
          matching: find.byKey(const ValueKey('offline-storage-last-updated')),
        ),
        findsOneWidget,
      );
      expect(find.textContaining('Updated:'), findsWidgets);

      final indicator = tester.widget<LinearProgressIndicator>(
        find.descendant(
          of: bar,
          matching: find.byType(LinearProgressIndicator),
        ),
      );
      expect(indicator.value, isNotNull);
      expect(indicator.value!, greaterThan(0.0));
      expect(indicator.color, HiikoTokens.forest);
      expect(indicator.backgroundColor, HiikoTokens.mint);
    },
  );

  testWidgets(
    'every IconButton on SettingsOfflineRegionsScreen has a non-empty tooltip and zero overflow at 320x568 @ 1.3x',
    (tester) async {
      final region = _downloadedRegion(
        downloadedAtUtc: DateTime.utc(2026, 11, 20, 14, 30),
      );

      for (final mode in [ThemeMode.light, ThemeMode.dark]) {
        await _pumpOfflineScreen(
          tester,
          regions: [region],
          locale: const Locale('ro'),
          themeMode: mode,
          viewport: const Size(320, 568),
          textScale: 1.3,
        );
        expect(tester.takeException(), isNull);

        // Scroll to bring tree rows into view and check every visible IconButton.
        await tester.drag(find.byType(CustomScrollView), const Offset(0, -360));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final buttons = tester.widgetList<IconButton>(find.byType(IconButton));
        expect(buttons, isNotEmpty);
        for (final button in buttons) {
          expect(
            button.tooltip,
            isNotNull,
            reason: 'IconButton with icon ${button.icon} is missing tooltip',
          );
          expect(button.tooltip!.trim(), isNotEmpty);
        }
      }
    },
  );
}
