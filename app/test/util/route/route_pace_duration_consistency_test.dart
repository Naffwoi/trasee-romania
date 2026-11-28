import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/route_planner/settings_tab.dart';
import 'package:hiiko/models/route_travel_bucket.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/route_anchor_provider.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/navigation/smart_outdoor_prefs_store.dart';
import 'package:hiiko/util/route/route_intelligence_analyzer.dart';

const _ptA = Geographic(lat: 45.4000, lon: 25.4500);
const _ptB = Geographic(lat: 45.4300, lon: 25.4800);
const _baselineDurationSeconds = 3600.0;
const _baselineWalkingSpeedKmh = 5.1;

class _InMemorySmartOutdoorPrefsStore extends SmartOutdoorPrefsStore {
  _InMemorySmartOutdoorPrefsStore([this.stored = const SmartOutdoorPrefs()]);

  SmartOutdoorPrefs stored;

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

class _AlwaysOnlineStatus extends OnlineStatus {
  @override
  bool build() => true;
}

/// Mimics real Valhalla server behavior: returns a trip duration inversely
/// proportional to the requested `walking_speed` relative to the 5.1 km/h
/// baseline. If client code mistakenly scales `walking_speed` in
/// `costing_options` AND multiplies again in `RouteIntelligenceAnalyzer`,
/// the resulting duration is double-scaled (`durationMultiplier^2`).
class _SpeedAwareValhallaApi extends Api {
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
            final costing = body['costing'] as String;
            final costingOpts =
                (body['costing_options'] as Map?)?[costing] as Map?;
            final walkingSpeed =
                (costingOpts?['walking_speed'] as num?)?.toDouble() ??
                _baselineWalkingSpeedKmh;
            final simulatedTime =
                _baselineDurationSeconds *
                (_baselineWalkingSpeedKmh / walkingSpeed);

            handler.resolve(
              ok({
                'trip': {
                  'legs': [
                    {
                      'shape': PolylineUtil.encode(
                        const [_ptA, _ptB],
                        precision: 6,
                      ),
                    },
                  ],
                  'summary': {'time': simulatedTime},
                },
              }),
            );
            return;
          }
          if (options.path.contains('/valhalla/height')) {
            final shape = (options.data as Map)['shape'] as List;
            handler.resolve(
              ok({'height': List<num>.filled(shape.length, 1000)}),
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

void main() {
  group('FitnessPaceLevel single-source duration scaling (M1-3 / PLAN-01)', () {
    test(
      'costingOptionsFor keeps Valhalla speeds at baseline while preserving SAC and avoidSteepHills',
      () {
        for (final level in FitnessPaceLevel.values) {
          final hikingOpts = costingOptionsFor(
            RouteTravelBucket.hiking,
            paceLevel: level,
            maxSacGrade: SacHikingGrade.t3,
            avoidSteepHills: true,
          );
          expect(
            hikingOpts['walking_speed'],
            _baselineWalkingSpeedKmh,
            reason: 'hiking walking_speed must stay baseline for $level',
          );
          expect(hikingOpts['max_hiking_difficulty'], 3);
          expect(hikingOpts['use_hills'], 0.15);

          final bikeOpts = costingOptionsFor(
            RouteTravelBucket.bikingMountain,
            paceLevel: level,
            avoidSteepHills: true,
          );
          expect(
            bikeOpts['cycling_speed'],
            RouteTravelBucket.bikingMountain.costingOptions['cycling_speed'],
            reason: 'cycling_speed must stay baseline for $level',
          );
          expect(bikeOpts['use_hills'], 0.15);
        }
      },
    );

    test(
      'RouteIntelligenceAnalyzer, RouteAnchorsState.estimatedDurationSeconds, and cumulativeStatsByAnchorId agree and equal baseline * durationMultiplier (+/-1s) for every FitnessPaceLevel',
      () async {
        for (final level in FitnessPaceLevel.values) {
          final api = _SpeedAwareValhallaApi();
          final store = _InMemorySmartOutdoorPrefsStore(
            SmartOutdoorPrefs(fitnessPaceLevel: level),
          );
          final container = ProviderContainer(
            overrides: [
              apiProvider.overrideWith(() => api),
              onlineStatusProvider.overrideWith(() => _AlwaysOnlineStatus()),
              smartOutdoorPrefsStoreProvider.overrideWithValue(store),
            ],
          );
          addTearDown(container.dispose);

          // Set the pace level explicitly via the notifier (matches user flow).
          await container
              .read(fitnessPaceProvider.notifier)
              .setPaceLevel(level);

          final notifier = container.read(routeAnchorsProvider.notifier);
          notifier.resetForSession(
            RouteTravelBucket.hiking.costing,
            costingOptionsFor(RouteTravelBucket.hiking, paceLevel: level),
          );
          notifier.appendAnchor(_ptA);
          notifier.appendAnchor(_ptB);
          await Future<void>.delayed(const Duration(milliseconds: 50));

          final state = container.read(routeAnchorsProvider);
          final report = RouteIntelligenceAnalyzer.analyzeSegments(
            state.segments,
            travelProfile: state.travelProfile,
            paceLevel: level,
          );
          final expectedSeconds =
              _baselineDurationSeconds * level.durationMultiplier;
          final lastAnchorStats =
              state.cumulativeStatsByAnchorId[state.anchors.last.id]!;

          expect(
            report.estimatedDurationSeconds,
            closeTo(expectedSeconds, 1.0),
            reason: 'Analyzer duration mismatch for $level',
          );
          expect(
            state.estimatedDurationSeconds,
            closeTo(expectedSeconds, 1.0),
            reason: 'RouteAnchorsState.estimatedDurationSeconds mismatch for $level',
          );
          expect(
            lastAnchorStats.durationSeconds,
            closeTo(expectedSeconds, 1.0),
            reason: 'cumulativeStatsByAnchorId duration mismatch for $level',
          );
          expect(
            (report.estimatedDurationSeconds - state.estimatedDurationSeconds)
                .abs(),
            lessThanOrEqualTo(1.0),
            reason: 'Analyzer and RouteAnchorsState must agree for $level',
          );
        }
      },
    );
  });
}
