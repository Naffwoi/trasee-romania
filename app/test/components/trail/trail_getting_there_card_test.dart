import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hiiko/components/trail/page/trail_getting_there_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/services/trail_nearby_places_service.dart';

class _StreetAdapter implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    return ResponseBody.fromString(
      jsonEncode({
        'photos': [
          {
            'id': 'sp-1',
            'provider': 'kartaview',
            'thumbUrl': 'https://example.com/street1.jpg',
            'fullUrl': 'https://example.com/street1_full.jpg',
            'heading': 90,
            'capturedAt': '2025-08',
            'distanceM': 35,
            'attribution': 'KartaView',
          },
        ],
      }),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets(
    'TrailGettingThereCard renders single header, normalized Infofer train URL, parking details, and street strip without duplicate title',
    (tester) async {
      Uri? launchedUri;
      final dio = Dio(BaseOptions(baseUrl: 'https://example.com/api/v1'))
        ..httpClientAdapter = _StreetAdapter();

      final trail = Trail.empty().copyWith(
        id: 'trail-tamina',
        name: 'Timișu de Sus – Tamina',
        trainAccessible: true,
        railStationName: 'Timișu de Sus',
        railStationDistanceM: 1100,
        lat: 45.52,
        lon: 25.58,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(dio)],
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('ro'),
            home: Scaffold(
              body: TrailGettingThereCard(
                trail: trail,
                parking: const TrailParking(
                  distanceM: 80,
                  fee: 'no',
                  capacity: 20,
                ),
                urlLauncher: (uri, {mode = LaunchMode.platformDefault}) async {
                  launchedUri = uri;
                  return true;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Single header (no duplicate from TrailheadStreetPreviewStrip)
      expect(find.text('Cum ajungi la start'), findsOneWidget);

      // Train row & link
      expect(
        find.text('Gara Timișu de Sus · 1,1 km pe jos'),
        findsOneWidget,
      );
      final timetableFinder = find.text('Vezi mersul trenurilor');
      expect(timetableFinder, findsOneWidget);

      await tester.tap(timetableFinder);
      await tester.pumpAndSettle();
      expect(
        launchedUri.toString(),
        'https://mersultrenurilor.infofer.ro/ro-RO/Statie/Timisu-de-Sus',
      );

      // Parking row
      expect(find.text('Parcare la start'), findsOneWidget);
      expect(find.textContaining('Gratuită'), findsOneWidget);
      expect(find.textContaining('20 locuri'), findsOneWidget);

      // Street preview photo caption
      expect(find.textContaining('35 m · 2025-08'), findsOneWidget);
    },
  );
}
