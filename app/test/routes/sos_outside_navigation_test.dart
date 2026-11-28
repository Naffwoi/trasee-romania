import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart' as ml;
import 'package:hiiko/components/navigation/sos_banner_and_dialog.dart';
import 'package:hiiko/components/trail/page/trail_sticky_cta_bar.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/emergency/salvamont_models.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/settings.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/salvamont_provider.dart';
import 'package:hiiko/provider/settings_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/local_trail_provider.dart';
import 'package:hiiko/provider/trail/map_cluster_search_provider.dart';
import 'package:hiiko/provider/trail/map_trail_search_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/provider/trail/trail_download_state_provider.dart';
import 'package:hiiko/provider/trail/trail_filter_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';
import 'package:hiiko/routes/map_screen.dart';
import 'package:hiiko/routes/sos_send_screen.dart';
import 'package:hiiko/routes/trail_detail_screen.dart';
import 'package:hiiko/services/trail_live_service.dart';
import 'package:hiiko/util/trail/offline_filter_bounds.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._value);
  final bool _value;
  @override
  bool build() => _value;
}

class _StubSettings extends SettingsNotifier {
  @override
  Settings? build() => null;
}

class _StubCategories extends CategoryNotifier {
  @override
  Future<List<Category>> build() async => const [];
}

class _StubSubcategories extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _StubTrailFilter extends TrailFilterNotifier {
  @override
  Future<TrailFilter> build(String filterId) async =>
      buildDefaultTrailFilter(kOfflineTrailFilterValues);
}

class _StubMapTrailSearch extends MapTrailSearch {
  @override
  Future<List<TrailSearchResult>> build({
    String? authorId,
    required String filterId,
  }) async => const [];
}

class _StubMapClusterSearch extends MapClusterSearch {
  @override
  Future<Map<String, dynamic>> build({
    String? authorId,
    required String filterId,
  }) async => const {'type': 'FeatureCollection', 'features': <Object>[]};
}

class _StubTrailNotifier extends TrailNotifier {
  _StubTrailNotifier(this._trail);
  final Trail _trail;
  @override
  Future<Trail> build(String id) async => _trail;
}

class _StubTrailLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _StubDownloadingIds extends DownloadingTrailIds {
  @override
  Set<String> build() => const {};
}

class _StubTrailSync extends TrailSync {
  @override
  Set<String> build() => const {};
}

const _emptySalvamont = SalvamontDataset(
  version: 1,
  emergency112: '112',
  nationalDispatchPhone: '+40725826668',
  nationalDispatchLabel: '0-SALVAMONT',
  services: {},
  points: [],
);

void main() {
  group('H12 BC — SOS outside navigation', () {
    testWidgets(
      'MapScreen renders SosFloatingButton and opens SosTriggerDialog',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(() => _StubOnline(false)),
              settingsProvider.overrideWith(_StubSettings.new),
              categoryProvider.overrideWith(_StubCategories.new),
              subcategoryProvider.overrideWith(_StubSubcategories.new),
              trailFilterProvider('map').overrideWith(_StubTrailFilter.new),
              mapTrailSearchProvider(
                authorId: null,
                filterId: 'map',
              ).overrideWith(_StubMapTrailSearch.new),
              mapClusterSearchProvider(
                authorId: null,
                filterId: 'map',
              ).overrideWith(_StubMapClusterSearch.new),
              localeProvider.overrideWithValue(const Locale('ro')),
              unitProvider.overrideWithValue('metric'),
              trailLiveServiceProvider.overrideWithValue(null),
              salvamontDatasetProvider.overrideWith(
                (ref) async => _emptySalvamont,
              ),
            ],
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: Scaffold(
                body: MapScreen(
                  initialCenter: ml.Geographic(lat: 45.9, lon: 25.0),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final sosBtn = find.byType(SosFloatingButton);
        expect(sosBtn, findsOneWidget);

        await tester.tap(sosBtn);
        await tester.pumpAndSettle();

        expect(find.byType(SosSendScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('sos-call-112-btn')), findsOneWidget);
        expect(
          find.byKey(const ValueKey('sos-call-salvamont-btn')),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'TrailDetailScreen renders SosFloatingButton, opens SosTriggerDialog, and avoids duplicate Semantics wrappers',
      (tester) async {
        final trail = Trail.empty().copyWith(
          id: 'trail-sos-1',
          name: 'Creasta Pietrei Craiului',
          expand: null,
          photos: const [],
          localPhotos: const [],
          description: '',
          category: null,
          syncState: TrailSyncState.synced,
          lat: 45.52,
          lon: 25.21,
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authProvider.overrideWith(_StubAuth.new),
              onlineStatusProvider.overrideWith(() => _StubOnline(true)),
              unitProvider.overrideWithValue('metric'),
              localeProvider.overrideWithValue(const Locale('ro')),
              trailProvider('trail-sos-1')
                  .overrideWith(() => _StubTrailNotifier(trail)),
              ownLiveCaptureProvider('trail-sos-1').overrideWithValue(false),
              ownLiveCaptureProvider(null).overrideWithValue(false),
              trailLibraryProvider.overrideWith(_StubTrailLibrary.new),
              downloadingTrailIdsProvider.overrideWith(_StubDownloadingIds.new),
              trailSyncProvider.overrideWith(_StubTrailSync.new),
              trailLiveServiceProvider.overrideWithValue(null),
              salvamontDatasetProvider.overrideWith(
                (ref) async => _emptySalvamont,
              ),
            ],
            child: const MaterialApp(
              localizationsDelegates: [
                AppLocalizations.delegate,
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              locale: Locale('ro'),
              home: TrailDetailScreen(id: 'trail-sos-1'),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Polish: IconButtons carry tooltips and must not be double-wrapped in
        // redundant Semantics(label: ..., button: true).
        for (final key in const [
          ValueKey('trail-detail-download-btn'),
          ValueKey('trail-detail-navigate-btn'),
        ]) {
          final btn = find.byKey(key);
          expect(btn, findsOneWidget);
          final parentSemantics = find.ancestor(
            of: btn,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Semantics &&
                  w.properties.button == true &&
                  w.properties.label != null,
            ),
          );
          expect(parentSemantics, findsNothing);
        }

        // SOS lives inside TrailStickyCtaBar on the left at 48x48 and opens dialog.
        final sosBtn = find.byType(SosFloatingButton);
        expect(sosBtn, findsOneWidget);
        expect(
          find.descendant(
            of: find.byType(TrailStickyCtaBar),
            matching: sosBtn,
          ),
          findsOneWidget,
        );
        expect(tester.getSize(sosBtn), const Size(48, 48));

        await tester.tap(sosBtn);
        await tester.pumpAndSettle();

        expect(find.byType(SosSendScreen), findsOneWidget);
        expect(find.byKey(const ValueKey('sos-call-112-btn')), findsOneWidget);
      },
    );
  });
}
