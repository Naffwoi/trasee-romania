import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/category.dart';
import 'package:hiiko/models/route_anchor.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/models/subcategory.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/provider/trail/category_provider.dart';
import 'package:hiiko/provider/trail/subcategory_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';

const _ptA = Geographic(lat: 45.4000, lon: 25.4500);
const _ptB = Geographic(lat: 45.4040, lon: 25.4540);
const _ptC = Geographic(lat: 45.4080, lon: 25.4580);

class _InMemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  SmartOutdoorPrefs stored = const SmartOutdoorPrefs();

  @override
  Future<SmartOutdoorPrefs> load() async => stored;

  @override
  Future<void> save(SmartOutdoorPrefs prefs) async {
    stored = prefs;
  }

  @override
  Future<SmartOutdoorPrefs> update(
    SmartOutdoorPrefs Function(SmartOutdoorPrefs current) transform,
  ) async {
    final next = transform(stored);
    await save(next);
    return next;
  }
}

class _FakeCategoryNotifier extends CategoryNotifier {
  @override
  FutureOr<List<Category>> build() async => const [];
}

class _FakeSubcategoryNotifier extends SubcategoryNotifier {
  @override
  List<Subcategory> build() => const [];
}

class _AlwaysOnlineStatus extends OnlineStatus {
  @override
  bool build() => true;
}

class _RecordingValhallaApi extends Api {
  final List<Map<String, dynamic>> routeRequests = [];

  @override
  Dio build() {
    final dio = Dio(BaseOptions(baseUrl: 'https://test.local/api/v1'));
    dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) {
          Response ok(Object data) =>
              Response(requestOptions: options, statusCode: 200, data: data);
          if (options.path.contains('/valhalla/route')) {
            final body = Map<String, dynamic>.from(options.data! as Map);
            routeRequests.add(body);
            final locs = (body['locations'] as List).cast<Map>();
            final pts = [
              for (final loc in locs)
                Geographic(
                  lat: (loc['lat'] as num).toDouble(),
                  lon: (loc['lon'] as num).toDouble(),
                ),
            ];
            handler.resolve(
              ok({
                'trip': {
                  'legs': [
                    {'shape': PolylineUtil.encode(pts, precision: 6)},
                  ],
                  'summary': {'time': 600.0},
                },
              }),
            );
            return;
          }
          if (options.path.contains('/valhalla/height')) {
            final shape = (options.data as Map)['shape'] as List;
            handler.resolve(
              ok({'height': List<num>.filled(shape.length, 1200)}),
            );
            return;
          }
          if (options.path.contains('/valhalla/trace-attributes')) {
            handler.resolve(ok(const {'edges': <Object>[]}));
            return;
          }
          handler.resolve(ok(const <String, dynamic>{}));
        },
      ),
    );
    return dio;
  }
}

/// Hosts [SettingsTab] alongside the same `maxSacGradeProvider` and
/// `avoidSteepHillsProvider` listeners wired in `RoutePlannerScreen`.
class _SettingsTabWithPlannerListeners extends ConsumerWidget {
  const _SettingsTabWithPlannerListeners();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<SacHikingGrade?>(maxSacGradeProvider, (prev, next) {
      if (prev == next) return;
      ref
          .read(routeAnchorsProvider.notifier)
          .updateRoutingConstraints(
            maxSacGrade: next,
            avoidSteepHills: ref.read(avoidSteepHillsProvider),
            reResolveExisting: true,
          );
    });

    ref.listen<bool>(avoidSteepHillsProvider, (prev, next) {
      if (prev == next) return;
      ref
          .read(routeAnchorsProvider.notifier)
          .updateRoutingConstraints(
            maxSacGrade: ref.read(maxSacGradeProvider),
            avoidSteepHills: next,
            reResolveExisting: true,
          );
    });

    return const Scaffold(body: SettingsTab());
  }
}

Future<void> _flushAsyncWork() async {
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

void main() {
  group('SettingsTab SAC & steep-slope toggles (M1-2 / PLAN-02)', () {
    Future<
      ({
        ProviderContainer container,
        _RecordingValhallaApi api,
        _InMemorySmartOutdoorPrefsStore store,
      })
    >
    mountWithOffGridRoute(WidgetTester tester) async {
      final api = _RecordingValhallaApi();
      final store = _InMemorySmartOutdoorPrefsStore();
      final container = ProviderContainer(
        overrides: [
          apiProvider.overrideWith(() => api),
          onlineStatusProvider.overrideWith(() => _AlwaysOnlineStatus()),
          smartOutdoorPrefsStoreProvider.overrideWithValue(store),
          categoryProvider.overrideWith(() => _FakeCategoryNotifier()),
          subcategoryProvider.overrideWith(() => _FakeSubcategoryNotifier()),
        ],
      );
      addTearDown(container.dispose);

      final notifier = container.read(routeAnchorsProvider.notifier);
      notifier.resetForSession(
        RouteTravelBucket.hiking.costing,
        costingOptionsFor(RouteTravelBucket.hiking),
      );
      notifier.appendAnchor(_ptA);
      notifier.appendAnchor(_ptB);
      notifier.appendAnchor(_ptC);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(_flushAsyncWork);
      await tester.pump(const Duration(milliseconds: 50));

      // Convert leg 2 (B -> C) into an explicit off-grid leg. This also pushes
      // an undo snapshot onto undoStack.
      final anchors = container.read(routeAnchorsProvider).anchors;
      expect(notifier.acceptOffGridSegment(anchors[1].id, anchors[2].id), isTrue);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.runAsync(_flushAsyncWork);
      await tester.pump(const Duration(milliseconds: 50));

      final preState = container.read(routeAnchorsProvider);
      expect(api.routeRequests, hasLength(2));
      expect(preState.segments, hasLength(2));
      expect(preState.segments[0].state, SegmentState.routed);
      expect(preState.segments[1].state, SegmentState.offGrid);
      expect(preState.undoStack, isNotEmpty);

      api.routeRequests.clear();

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            locale: Locale('en'),
            home: _SettingsTabWithPlannerListeners(),
          ),
        ),
      );
      await tester.pumpAndSettle();

      return (container: container, api: api, store: store);
    }

    testWidgets(
      'toggling SAC grade preserves off-grid leg and undo stack while re-resolving routed leg',
      (tester) async {
        final ctx = await mountWithOffGridRoute(tester);
        final preState = ctx.container.read(routeAnchorsProvider);
        final preUndoDepth = preState.undoStack.length;
        final preOffGridPolyline = List<Geographic>.from(
          preState.segments[1].polyline,
        );

        await tester.ensureVisible(find.byKey(const ValueKey('planner-sac-t3')));
        await tester.tap(find.byKey(const ValueKey('planner-sac-t3')));
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        final postState = ctx.container.read(routeAnchorsProvider);
        expect(ctx.container.read(maxSacGradeProvider), SacHikingGrade.t3);
        expect(ctx.store.stored.maxSacGrade, SacHikingGrade.t3);
        expect(postState.costingOptions?['max_hiking_difficulty'], 3);

        // Off-grid leg must remain off-grid with identical geometry.
        expect(postState.segments[1].state, SegmentState.offGrid);
        expect(postState.segments[1].polyline, preOffGridPolyline);

        // Undo history must NOT be cleared.
        expect(postState.undoStack.length, preUndoDepth);

        // Only the routed leg (A -> B) should be re-resolved with the new cap.
        expect(ctx.api.routeRequests, hasLength(1));
        final req = ctx.api.routeRequests.single;
        final locs = (req['locations'] as List).cast<Map>();
        expect((locs[0]['lat'] as num).toDouble(), closeTo(_ptA.lat, 1e-6));
        expect((locs[1]['lat'] as num).toDouble(), closeTo(_ptB.lat, 1e-6));
        expect(
          (req['costing_options'] as Map)['pedestrian']['max_hiking_difficulty'],
          3,
        );
      },
    );

    testWidgets(
      'toggling avoid steep hills preserves off-grid leg and undo stack while re-resolving routed leg',
      (tester) async {
        final ctx = await mountWithOffGridRoute(tester);
        final preState = ctx.container.read(routeAnchorsProvider);
        final preUndoDepth = preState.undoStack.length;
        final preOffGridPolyline = List<Geographic>.from(
          preState.segments[1].polyline,
        );

        final steepSwitch = find.byKey(
          const ValueKey('planner-avoid-steep-switch'),
        );
        await tester.ensureVisible(steepSwitch);
        await tester.tap(steepSwitch);
        await tester.pump();
        await tester.runAsync(_flushAsyncWork);
        await tester.pumpAndSettle();

        final postState = ctx.container.read(routeAnchorsProvider);
        expect(ctx.container.read(avoidSteepHillsProvider), isTrue);
        expect(ctx.store.stored.avoidSteepHills, isTrue);
        expect(postState.costingOptions?['use_hills'], 0.15);

        // Off-grid leg must remain off-grid with identical geometry.
        expect(postState.segments[1].state, SegmentState.offGrid);
        expect(postState.segments[1].polyline, preOffGridPolyline);

        // Undo history must NOT be cleared.
        expect(postState.undoStack.length, preUndoDepth);

        // Only the routed leg (A -> B) should be re-resolved with use_hills 0.15.
        expect(ctx.api.routeRequests, hasLength(1));
        final req = ctx.api.routeRequests.single;
        expect(
          (req['costing_options'] as Map)['pedestrian']['use_hills'],
          0.15,
        );
      },
    );
  });
}
