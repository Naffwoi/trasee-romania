import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/components/trail/trail_salvamont_card.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/region/tile_proxy_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/services/tile_proxy_server.dart';
import 'package:hiiko/util/navigation/dem_tile_grid.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => UserEntity(
    id: 'user-test-id',
    collectionId: 'users',
    collectionName: 'users',
    actorId: 'actor-id',
    username: 'tester',
    preferredUsername: 'tester',
    email: 'tester@example.com',
    iri: 'https://example.com/u/tester',
    serverUrl: 'https://example.com',
    created: DateTime(2024),
    updated: DateTime(2024),
    avatar: null,
  );
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _FakeProxy extends Fake implements TileProxyServer {
  _FakeProxy(this.terrainDemGrid);

  @override
  DemTileGrid? terrainDemGrid;
}

void main() {
  late SalvamontDataset dataset;

  setUpAll(() {
    dataset = SalvamontDataset.fromJson(
      jsonDecode(File('assets/data/salvamont_ro.json').readAsStringSync())
          as Map<String, dynamic>,
    );
  });

  Future<void> pumpPanel(WidgetTester tester, TileProxyServer? proxy) async {
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final trail = Trail.empty().copyWith(
      id: 'server-1',
      expand: null,
      photos: const [],
      localPhotos: const [],
      description: '',
      category: null,
      lat: 45.5040,
      lon: 25.5760,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          unitProvider.overrideWithValue('metric'),
          signedInGuestTrailsProvider.overrideWithValue(const []),
          foreignGuestLocalIdsProvider.overrideWithValue(const {}),
          onlineStatusProvider.overrideWith(_StubOnline.new),
          trailSyncProvider.overrideWith(_StubTrailSync.new),
          salvamontDatasetProvider.overrideWith((ref) async => dataset),
          tileProxyServerProvider.overrideWithValue(proxy),
        ],
        child: MaterialApp(
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('en'),
          home: Scaffold(
            body: TrailPanel(trail: trail, scrollController: controller),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'TrailPanel forwards tileProxyServer.terrainDemGrid to the card',
    (tester) async {
      final grid = DemTileGrid(customSampler: (_, _) => 1000.0);
      await pumpPanel(tester, _FakeProxy(grid));
      final card = tester.widget<TrailSalvamontCard>(
        find.byType(TrailSalvamontCard),
      );
      expect(card.demGrid, same(grid));
    },
  );

  testWidgets('TrailPanel passes null demGrid when no tile proxy is running', (
    tester,
  ) async {
    await pumpPanel(tester, null);
    final card = tester.widget<TrailSalvamontCard>(
      find.byType(TrailSalvamontCard),
    );
    expect(card.demGrid, isNull);
  });

  testWidgets(
    'TrailPanel with terrainDemGrid == null renders the card without "nu știm"',
    (tester) async {
      await pumpPanel(tester, _FakeProxy(null));
      expect(find.byType(TrailSalvamontCard), findsOneWidget);
      final card = tester.widget<TrailSalvamontCard>(
        find.byType(TrailSalvamontCard),
      );
      expect(card.demGrid, isNull);
      for (final unknown in [
        'nu știm',
        'Semnal: nu știm (lipsesc datele de teren)',
        'Signal: unknown (missing terrain data)',
      ]) {
        expect(find.textContaining(unknown), findsNothing);
      }
      final en = lookupAppLocalizations(const Locale('en'));
      expect(find.textContaining(en.salvamont_signal_unknown), findsNothing);
      expect(find.textContaining(en.salvamont_signal_good), findsNothing);
    },
  );

  testWidgets('TrailPanel with no proxy never shows an unknown-signal line', (
    tester,
  ) async {
    await pumpPanel(tester, null);
    final en = lookupAppLocalizations(const Locale('en'));
    expect(find.textContaining(en.salvamont_signal_unknown), findsNothing);
  });
}
