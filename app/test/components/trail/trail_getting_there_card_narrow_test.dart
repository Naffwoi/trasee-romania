import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_getting_there_card.dart';
import 'package:hiiko/entities/region_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/region/region_provider.dart';
import 'package:hiiko/provider/trail/trail_library_provider.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _EmptyStreetAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({'photos': <Object>[]}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _StubLibrary extends TrailLibraryNotifier {
  @override
  List<Trail> build() => const [];
}

class _StubRegions extends RegionListNotifier {
  @override
  List<RegionEntity> build() => const [];
}

void main() {
  final now = DateTime.utc(2026, 11, 25);
  final trail = Trail(
    id: 'trail-piatra-craiului-1',
    name: 'Cabana Plaiul Foii – Refugiul Șpirlea',
    location: 'Piatra Craiului',
    lat: 45.5245,
    lon: 25.2145,
    created: now,
    updated: now,
  );

  Future<void> pumpCard(
    WidgetTester tester, {
    required Size size,
    required bool massifReady,
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
      ..httpClientAdapter = _EmptyStreetAdapter();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(dio),
          trailLibraryProvider.overrideWith(_StubLibrary.new),
          regionListNotifierProvider.overrideWith(_StubRegions.new),
          downloadedTrailIdsProvider.overrideWithValue(
            massifReady ? {trail.id} : const <String>{},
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
          builder: (context, child) {
            final data = MediaQuery.of(context);
            return MediaQuery(
              data: data.copyWith(textScaler: TextScaler.linear(textScale)),
              child: child!,
            );
          },
          home: Scaffold(
            body: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: TrailGettingThereCard(
                trail: trail,
                parking: const TrailParking(distanceM: 50, fee: 'no'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final ready in [false, true]) {
    final stateLabel = ready ? 'ready badge' : 'download button';

    testWidgets(
      'TrailGettingThereCard massif row does not overflow at 320x568 with textScale 1.3 ($stateLabel)',
      (tester) async {
        await pumpCard(
          tester,
          size: const Size(320, 568),
          massifReady: ready,
          textScale: 1.3,
        );
        expect(tester.takeException(), isNull);
        final btn = find.byKey(const ValueKey('trail-massif-pack-btn'));
        expect(btn, findsOneWidget);
        await tester.tap(btn);
        await tester.pump();
      },
    );

    testWidgets(
      'TrailGettingThereCard massif row does not overflow at 375x667 ($stateLabel)',
      (tester) async {
        await pumpCard(
          tester,
          size: const Size(375, 667),
          massifReady: ready,
        );
        expect(tester.takeException(), isNull);
        final btn = find.byKey(const ValueKey('trail-massif-pack-btn'));
        expect(btn, findsOneWidget);
        await tester.tap(btn);
        await tester.pump();
      },
    );

    testWidgets(
      'TrailGettingThereCard massif row does not overflow at 430x932 ($stateLabel)',
      (tester) async {
        await pumpCard(
          tester,
          size: const Size(430, 932),
          massifReady: ready,
        );
        expect(tester.takeException(), isNull);
        final btn = find.byKey(const ValueKey('trail-massif-pack-btn'));
        expect(btn, findsOneWidget);
        await tester.tap(btn);
        await tester.pump();
      },
    );
  }
}
