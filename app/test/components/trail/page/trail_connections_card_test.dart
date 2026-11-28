import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/trail/page/trail_connections_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/trail/trail_connections_provider.dart';
import 'package:hiiko/util/geo/polyline.dart';
import 'package:hiiko/util/trail/trail_connections.dart';

void main() {
  final sampleTrail = Trail.empty().copyWith(
    id: 'trail-self',
    name: 'Creasta Bucegi',
    polyline: PolylineUtil.encode(const [
      Geographic(lat: 45.39, lon: 25.49),
      Geographic(lat: 45.40, lon: 25.50),
    ]),
  );

  testWidgets(
    'renders station and plain rows, gap subtitle, and navigates on tap',
    (tester) async {
      String? pushedTrailId;

      final connections = <TrailConnection>[
        const TrailConnection(
          candidate: ConnectionCandidate(
            id: 'trail-station-1',
            name: 'T gara',
            startLat: 45.401,
            startLon: 25.500,
            endLat: 45.415,
            endLon: 25.535,
            distance: 5200,
            duration: 5400,
            trainAccessible: true,
            railStationName: 'Bușteni',
            railStationLat: 45.416,
            railStationLon: 25.536,
          ),
          gapMeters: 120,
          reversed: false,
          reachesStation: true,
        ),
        const TrailConnection(
          candidate: ConnectionCandidate(
            id: 'trail-near-2',
            name: 'T near',
            startLat: 45.403,
            startLon: 25.500,
            endLat: 45.440,
            endLon: 25.520,
            distance: 8400,
            duration: 10800,
          ),
          gapMeters: 334,
          reversed: false,
          reachesStation: false,
        ),
      ];

      final router = GoRouter(
        initialLocation: '/',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => Scaffold(
              body: TrailConnectionsCard(trail: sampleTrail),
            ),
          ),
          GoRoute(
            path: '/trail/:id',
            builder: (_, state) {
              pushedTrailId = state.pathParameters['id'];
              return Scaffold(body: Text('DEST:${state.pathParameters['id']}'));
            },
          ),
        ],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            unitProvider.overrideWithValue('metric'),
            trailConnectionsProvider.overrideWith(
              (ref, trail) async => connections,
            ),
          ],
          child: MaterialApp.router(
            routerConfig: router,
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('trail-connections-title')),
        findsOneWidget,
      );
      expect(find.text('Poți continua'), findsOneWidget);
      expect(
        find.text('Leagă-l cu T gara ca să ajungi la gara Bușteni'),
        findsOneWidget,
      );
      expect(find.text('Poți continua cu T near'), findsOneWidget);
      expect(
        find.textContaining('începe la 334 m de capăt'),
        findsOneWidget,
      );

      await tester.tap(find.text('Poți continua cu T near'));
      await tester.pumpAndSettle();

      expect(pushedTrailId, 'trail-near-2');
      expect(find.text('DEST:trail-near-2'), findsOneWidget);
    },
  );

  testWidgets('renders nothing when connection list is empty', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unitProvider.overrideWithValue('metric'),
          trailConnectionsProvider.overrideWith(
            (ref, trail) async => const <TrailConnection>[],
          ),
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
          home: Scaffold(body: TrailConnectionsCard(trail: sampleTrail)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('trail-connections-title')),
      findsNothing,
    );
  });

  testWidgets('renders nothing when trail has no end point', (tester) async {
    final noEndTrail = Trail.empty().copyWith(
      id: 'trail-no-end',
      name: 'Fără capăt',
    );
    var called = false;

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          unitProvider.overrideWithValue('metric'),
          trailConnectionsProvider.overrideWith((ref, req) async {
            called = true;
            return const <TrailConnection>[];
          }),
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
          home: Scaffold(body: TrailConnectionsCard(trail: noEndTrail)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(called, isFalse);
    expect(
      find.byKey(const ValueKey('trail-connections-title')),
      findsNothing,
    );
  });
}
