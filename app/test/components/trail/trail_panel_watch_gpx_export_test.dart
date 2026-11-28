import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gpx/gpx.dart';
import 'package:hiiko/components/trail/trail_panel.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_sync_state.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/provider/trail/trail_sync_provider.dart';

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

void main() {
  testWidgets(
    'shows generic error SnackBar when WatchGpxExporter.exportAndShare fails',
    (tester) async {
      const pathProviderChannel = MethodChannel(
        'plugins.flutter.io/path_provider',
      );
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        pathProviderChannel,
        (call) async => throw PlatformException(
          code: 'IO_ERROR',
          message: 'Simulated export failure',
        ),
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          pathProviderChannel,
          null,
        ),
      );

      final scrollController = ScrollController();
      addTearDown(scrollController.dispose);

      final gpx = Gpx()
        ..trks = [
          Trk(
            trksegs: [
              Trkseg(
                trkpts: [
                  Wpt(lat: 45.41, lon: 25.53, ele: 900),
                  Wpt(lat: 45.44, lon: 25.46, ele: 2505),
                ],
              ),
            ],
          ),
        ];

      final trail = Trail.empty().copyWith(
        id: 'local-watch-export-err',
        name: 'Export Error Trail',
        description: '',
        syncState: TrailSyncState.pending,
        expand: TrailExpand(gpx: gpx),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            unitProvider.overrideWithValue('metric'),
            signedInGuestTrailsProvider.overrideWithValue(const []),
            foreignGuestLocalIdsProvider.overrideWithValue(const {}),
            trailSyncProvider.overrideWith(_StubTrailSync.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
          ],
          child: MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: TrailPanel(
                trail: trail,
                scrollController: scrollController,
                embedNativeMap: false,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('trail-export-watch-gpx-btn'));
      expect(btn, findsOneWidget);

      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Something went wrong'), findsOneWidget);
    },
  );
}
