import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:hiiko/components/tour/post_tour_highlight_wizard_sheet.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_highlight.dart';
import 'package:hiiko/services/trail_highlights_repository.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';
import 'package:hiiko/util/tour/post_tour_highlight_scanner.dart';

class _RecordingHighlightsRepository extends TrailHighlightsRepository {
  _RecordingHighlightsRepository()
    : super(
        dio: Dio(BaseOptions(baseUrl: 'https://test.local/api/v1')),
        directoryProvider: () async => null,
        tokenLoader: () async => 'test-device-token',
      );

  final List<({String trailId, HighlightCategory category, String title, String? tip})>
  addedHighlights = [];
  final List<({String trailId, String? highlightId, String caption})>
  uploadedPhotos = [];

  @override
  Future<TrailHighlight> addHighlight({
    required String trailId,
    TrailHighlightKind kind = TrailHighlightKind.point,
    required HighlightCategory category,
    required String title,
    String description = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    double? alongTrackStartM,
    double? alongTrackEndM,
    bool privateLandWarning = false,
    String? tip,
    TrailSeasonFilter seasonTag = TrailSeasonFilter.all,
  }) async {
    addedHighlights.add((
      trailId: trailId,
      category: category,
      title: title,
      tip: tip,
    ));
    return TrailHighlight(
      id: 'hl-created-${addedHighlights.length}',
      trailId: trailId,
      kind: kind,
      category: category,
      title: title,
      description: description,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackStartM: alongTrackStartM ?? 0.0,
      alongTrackEndM: alongTrackEndM ?? alongTrackStartM ?? 0.0,
      createdAt: DateTime.utc(2026, 8, 15, 10),
    );
  }

  @override
  Future<TrailViewPhoto> uploadTrailViewPhoto({
    required String trailId,
    String? highlightId,
    required Uint8List photoBytes,
    String fileName = 'trailview.jpg',
    String caption = '',
    required double lat,
    required double lon,
    double ele = 0.0,
    double? alongTrackM,
    required int capturedMonth,
  }) async {
    uploadedPhotos.add((
      trailId: trailId,
      highlightId: highlightId,
      caption: caption,
    ));
    return TrailViewPhoto(
      id: 'photo-${uploadedPhotos.length}',
      trailId: trailId,
      highlightId: highlightId,
      caption: caption,
      lat: lat,
      lon: lon,
      ele: ele,
      alongTrackM: alongTrackM ?? 0.0,
      capturedMonth: capturedMonth,
      season: TrailSeasonFilter.fromMonth(capturedMonth),
      createdAt: DateTime.utc(2026, 8, 15, 10),
    );
  }
}

PostTourHighlightProposal _sampleProposal() {
  final tiny = img.Image(width: 16, height: 16);
  img.fill(tiny, color: img.ColorRgb8(40, 120, 80));
  final jpegBytes = Uint8List.fromList(img.encodeJpg(tiny, quality: 80));
  final photo = PostTourPhotoCandidate(
    id: 'photo-1',
    fileName: 'waterfall.jpg',
    lat: 45.41,
    lon: 25.51,
    ele: 1250.0,
    alongTrackM: 1800.0,
    capturedAt: DateTime.utc(2026, 8, 15, 9, 30),
    capturedMonth: 8,
    distanceToTrackM: 4.0,
    readBytes: () async => jpegBytes,
  );
  return PostTourHighlightProposal(
    id: 'proposal-1',
    category: HighlightCategory.viewpoint,
    lat: 45.41,
    lon: 25.51,
    ele: 1250.0,
    alongTrackM: 1800.0,
    capturedMonth: 8,
    photos: [photo],
  );
}

void main() {
  testWidgets(
    'typing a custom title in PostTourHighlightWizardSheet sends it on the created highlight (TRAIL-06)',
    (tester) async {
      final repo = _RecordingHighlightsRepository();
      final proposal = _sampleProposal();

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: AppLocalizations.supportedLocales,
            locale: const Locale('en'),
            theme: ThemeData(extensions: const [OutdoorTokens.light()]),
            home: Scaffold(
              body: PostTourHighlightWizardSheet(
                trailId: 'trail-server-42',
                proposals: [proposal],
                repository: repo,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      final titleField = find.widgetWithText(
        TextFormField,
        l10n.postTourHighlightTitleLabel,
      );
      expect(titleField, findsOneWidget);

      await tester.enterText(titleField, 'Urlatoarea Waterfall');
      await tester.enterText(
        find.byKey(const ValueKey('post-tour-tip-input-0')),
        'Best view right from the wooden bridge',
      );
      await tester.ensureVisible(
        find.byKey(const ValueKey('post-tour-publish-btn')),
      );
      await tester.tap(find.byKey(const ValueKey('post-tour-publish-btn')));
      await tester.pump();
      await tester.runAsync(() async {
        for (var i = 0; i < 100 && repo.uploadedPhotos.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      });
      await tester.pumpAndSettle();

      expect(repo.addedHighlights, hasLength(1));
      expect(repo.addedHighlights.single.trailId, 'trail-server-42');
      expect(repo.addedHighlights.single.title, 'Urlatoarea Waterfall');
      expect(repo.uploadedPhotos, hasLength(1));
      expect(repo.uploadedPhotos.single.caption, 'Urlatoarea Waterfall');
    },
  );
}
