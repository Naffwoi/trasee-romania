import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/selected_trail_map_card.dart';
import 'package:hiiko/components/trail/active_hikers_badge.dart';
import 'package:hiiko/components/trail/trail_photo_placeholder.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/global_search_models.dart';
import 'package:hiiko/models/live/trail_live_models.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/trail_live_summary_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  _StubOnline(this._online);
  final bool _online;

  @override
  bool build() => _online;
}

TrailSearchResult _sampleTrail({
  String id = 'trail-1',
  String name = 'Bușteni – Cascada Urlătoarea',
  int difficulty = 0,
  double distance = 6500,
  double duration = 7200,
  double ratingAvg = 0.0,
  bool trainAccessible = true,
  String railStationName = 'Bușteni',
  double railStationDistanceM = 900,
  double? railStationLat = 45.4119,
  double? railStationLon = 25.5378,
}) => TrailSearchResult(
  id: id,
  author: 'actor-1',
  authorName: 'Mihai',
  authorAvatar: '',
  name: name,
  description: 'Traseu clasic',
  location: 'Bucegi',
  distance: distance,
  elevationGain: 265,
  elevationLoss: 265,
  duration: duration,
  difficulty: difficulty,
  completed: false,
  date: 0,
  created: 0,
  public: true,
  thumbnail: '',
  likeCount: 0,
  gpx: '',
  geo: const GeoLocation(lat: 45.41, lng: 25.54),
  trainAccessible: trainAccessible,
  railStationName: railStationName,
  railStationDistanceM: railStationDistanceM,
  railStationLat: railStationLat,
  railStationLon: railStationLon,
  ratingAvg: ratingAvg,
);

Widget _harness({
  required TrailSearchResult trail,
  required VoidCallback onOpenDetail,
  required VoidCallback onDismiss,
  ProviderContainer? container,
  int activeHikers = 3,
  bool isOnline = true,
  double textScale = 1.0,
  int trailIndex = 0,
  int trailCount = 1,
  ValueChanged<int>? onSelectTrailIndex,
  Future<void> Function(
    BuildContext context,
    WidgetRef ref, {
    required String trailId,
    required String trailName,
  })?
  onSaveTap,
  Future<void> Function(
    BuildContext context,
    WidgetRef ref, {
    required TrailSearchResult trail,
  })?
  onDownloadTap,
  Future<void> Function(
    BuildContext context, {
    required String station,
    required double distanceM,
    required double stationLat,
    required double stationLon,
  })?
  onTrainTap,
}) {
  final liveKey = TrailLiveKey(trail.id, lat: trail.geo.lat, lon: trail.geo.lng);
  final app = MaterialApp(
    theme: AppTheme.lightTheme,
    locale: const Locale('ro'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: AppLocalizations.supportedLocales,
    builder: (context, child) {
      final mq = MediaQuery.of(context);
      return MediaQuery(
        data: mq.copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      );
    },
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SelectedTrailMapCard(
            trail: trail,
            onOpenDetail: onOpenDetail,
            onDismiss: onDismiss,
            onSaveTap: onSaveTap,
            onDownloadTap: onDownloadTap,
            onTrainTap: onTrainTap,
            trailIndex: trailIndex,
            trailCount: trailCount,
            onSelectTrailIndex: onSelectTrailIndex,
          ),
        ),
      ),
    ),
  );

  if (container != null) {
    return UncontrolledProviderScope(container: container, child: app);
  }

  return ProviderScope(
    overrides: [
      authProvider.overrideWith(_StubAuth.new),
      onlineStatusProvider.overrideWith(() => _StubOnline(isOnline)),
      unitProvider.overrideWithValue('metric'),
      localeProvider.overrideWithValue(const Locale('ro')),
      trailLiveSummaryProvider(liveKey).overrideWith(
        (_) async => TrailLiveSummary(
          trailId: trail.id,
          activeHikers30m: activeHikers,
        ),
      ),
    ],
    child: app,
  );
}

void main() {
  group('SelectedTrailMapCard (RD2-5)', () {
    testWidgets(
      'shows photo placeholder, hiiko difficulty badge, compact stats with HiikoTokens.numbers, >=48x48 Save/Download/Dismiss with tooltips, train chip; taps work',
      (tester) async {
        var openedDetail = 0;
        var dismissed = 0;
        (String, String)? savedCall;
        String? downloadedTrailId;
        (String, double, double, double)? trainCall;

        final trail = _sampleTrail(
          difficulty: 1,
          distance: 9200,
          duration: 15000, // 4 h 10
          ratingAvg: 4.6,
          trainAccessible: true,
          railStationName: 'Bușteni',
          railStationDistanceM: 900,
          railStationLat: 45.4119,
          railStationLon: 25.5378,
        );

        await tester.pumpWidget(
          _harness(
            trail: trail,
            onOpenDetail: () => openedDetail++,
            onDismiss: () => dismissed++,
            onSaveTap: (_, _, {required trailId, required trailName}) async {
              savedCall = (trailId, trailName);
            },
            onDownloadTap: (_, _, {required trail}) async {
              downloadedTrailId = trail.id;
            },
            onTrainTap:
                (
                  _, {
                  required station,
                  required distanceM,
                  required stationLat,
                  required stationLon,
                }) async {
                  trainCall = (station, distanceM, stationLat, stationLon);
                },
          ),
        );
        await tester.pumpAndSettle();

        // App logo placeholder kept for trails without photo.
        expect(find.byType(TrailPhotoPlaceholder), findsOneWidget);

        // Difficulty badge + ActiveHikersBadge.
        expect(find.text('Mediu'), findsOneWidget);
        expect(find.byType(ActiveHikersBadge), findsOneWidget);

        // Name & compact stats line with tabular figures.
        expect(find.text('Bușteni – Cascada Urlătoarea'), findsOneWidget);
        final statsFinder = find.text('★ 4,6 · Mediu · 9,2 km · 4 h 10');
        expect(statsFinder, findsOneWidget);
        final statsText = tester.widget<Text>(statsFinder);
        expect(
          statsText.style?.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );

        // Train chip visible.
        expect(find.text('Cu trenul · 900 m'), findsOneWidget);

        // No Navigate / Grup buttons.
        expect(find.text('Navighează'), findsNothing);
        expect(find.text('Grup'), findsNothing);
        expect(find.text('Group'), findsNothing);

        // Round Save, Download, and Dismiss buttons all >= 48x48 dp + tooltips.
        for (final key in const [
          'selected-trail-save-btn',
          'selected-trail-download-btn',
          'selected-trail-dismiss-btn',
        ]) {
          final rect = tester.getRect(find.byKey(ValueKey(key)));
          expect(rect.width, greaterThanOrEqualTo(48));
          expect(rect.height, greaterThanOrEqualTo(48));
        }
        expect(find.byTooltip('Salvează'), findsOneWidget);
        expect(find.byTooltip('Descarcă pentru offline'), findsOneWidget);
        expect(find.byTooltip('Închide'), findsOneWidget);

        // Tap Save.
        await tester.tap(find.bySemanticsLabel('Salvează'));
        await tester.pumpAndSettle();
        expect(savedCall, ('trail-1', 'Bușteni – Cascada Urlătoarea'));
        expect(openedDetail, 0);

        // Tap Download while online.
        await tester.tap(
          find.byKey(const ValueKey('selected-trail-download-btn')),
        );
        await tester.pumpAndSettle();
        expect(downloadedTrailId, 'trail-1');
        expect(openedDetail, 0);

        // Tap train chip.
        await tester.tap(find.text('Cu trenul · 900 m'));
        await tester.pumpAndSettle();
        expect(trainCall, ('Bușteni', 900.0, 45.4119, 25.5378));
        expect(openedDetail, 0);

        // Whole-card tap -> onOpenDetail.
        await tester.tap(find.text('Bușteni – Cascada Urlătoarea'));
        await tester.pumpAndSettle();
        expect(openedDetail, 1);

        // Dismiss button -> onDismiss.
        await tester.tap(
          find.byKey(const ValueKey('selected-trail-dismiss-btn')),
        );
        await tester.pumpAndSettle();
        expect(dismissed, 1);
      },
    );

    testWidgets(
      'download button enforces offline guard when offline and queues toast',
      (tester) async {
        var downloadCalls = 0;
        final trail = _sampleTrail();
        final liveKey = TrailLiveKey(
          trail.id,
          lat: trail.geo.lat,
          lon: trail.geo.lng,
        );
        final container = ProviderContainer(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(() => _StubOnline(false)),
            unitProvider.overrideWithValue('metric'),
            localeProvider.overrideWithValue(const Locale('ro')),
            trailLiveSummaryProvider(liveKey).overrideWith(
              (_) async => TrailLiveSummary(
                trailId: trail.id,
                activeHikers30m: 0,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);

        await tester.pumpWidget(
          _harness(
            trail: trail,
            container: container,
            onOpenDetail: () {},
            onDismiss: () {},
            onDownloadTap: (_, _, {required trail}) async {
              downloadCalls++;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.byTooltip('Ești offline — încearcă din nou după ce revii online.'),
          findsOneWidget,
        );

        await tester.tap(
          find.byKey(const ValueKey('selected-trail-download-btn')),
        );
        await tester.pump();
        expect(downloadCalls, 0);
        expect(container.read(toastProvider), isNotEmpty);
        // Drain ToastNotifier's 4s auto-dismiss timer cleanly.
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets(
      'hides train chip when trainAccessible is false or station name is empty',
      (tester) async {
        await tester.pumpWidget(
          _harness(
            trail: _sampleTrail(
              trainAccessible: false,
              railStationName: 'Bușteni',
            ),
            onOpenDetail: () {},
            onDismiss: () {},
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Cu trenul'), findsNothing);

        await tester.pumpWidget(
          _harness(
            trail: _sampleTrail(trainAccessible: true, railStationName: ''),
            onOpenDetail: () {},
            onDismiss: () {},
          ),
        );
        await tester.pumpAndSettle();
        expect(find.textContaining('Cu trenul'), findsNothing);
      },
    );

    testWidgets(
      'uses hiiko difficulty badges (sage/ink, mint/forest, dangerBg/dangerText) with zero yellow',
      (tester) async {
        // Ușor -> sage / ink
        await tester.pumpWidget(
          _harness(
            trail: _sampleTrail(difficulty: 0),
            onOpenDetail: () {},
            onDismiss: () {},
          ),
        );
        await tester.pumpAndSettle();
        final easyBox = tester.widget<Container>(
          find.byKey(const ValueKey('selected-trail-difficulty-badge')),
        );
        expect((easyBox.decoration as BoxDecoration).color, HiikoTokens.sage);
        final easyText = tester.widget<Text>(find.text('Ușor'));
        expect(easyText.style?.color, HiikoTokens.ink);

        // Mediu -> mint / forest (NO yellow 0xFFFFF2DB / 0xFF7A4F01!)
        await tester.pumpWidget(
          _harness(
            trail: _sampleTrail(difficulty: 1),
            onOpenDetail: () {},
            onDismiss: () {},
          ),
        );
        await tester.pumpAndSettle();
        final modBox = tester.widget<Container>(
          find.byKey(const ValueKey('selected-trail-difficulty-badge')),
        );
        expect((modBox.decoration as BoxDecoration).color, HiikoTokens.mint);
        expect(
          (modBox.decoration as BoxDecoration).color,
          isNot(const Color(0xFFFFF2DB)),
        );
        final modText = tester.widget<Text>(find.text('Mediu'));
        expect(modText.style?.color, HiikoTokens.forest);

        // Greu -> dangerBg / dangerText
        await tester.pumpWidget(
          _harness(
            trail: _sampleTrail(difficulty: 2),
            onOpenDetail: () {},
            onDismiss: () {},
          ),
        );
        await tester.pumpAndSettle();
        final hardBox = tester.widget<Container>(
          find.byKey(const ValueKey('selected-trail-difficulty-badge')),
        );
        expect(
          (hardBox.decoration as BoxDecoration).color,
          HiikoTokens.dangerBg,
        );
        final hardText = tester.widget<Text>(find.text('Greu'));
        expect(hardText.style?.color, HiikoTokens.dangerText);
      },
    );

    testWidgets(
      'renders "1 din N" pager with >=48x48 Prev/Next buttons and tooltips when trailCount > 1',
      (tester) async {
        int? selectedIdx;
        await tester.pumpWidget(
          _harness(
            trail: _sampleTrail(),
            onOpenDetail: () {},
            onDismiss: () {},
            trailIndex: 1,
            trailCount: 3,
            onSelectTrailIndex: (i) => selectedIdx = i,
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('2 din 3'), findsOneWidget);
        final prevFinder = find.byKey(
          const ValueKey('selected-trail-pager-prev'),
        );
        final nextFinder = find.byKey(
          const ValueKey('selected-trail-pager-next'),
        );
        expect(prevFinder, findsOneWidget);
        expect(nextFinder, findsOneWidget);
        expect(find.byTooltip('Traseul anterior'), findsOneWidget);
        expect(find.byTooltip('Traseul următor'), findsOneWidget);

        expect(tester.getRect(prevFinder).width, greaterThanOrEqualTo(48));
        expect(tester.getRect(prevFinder).height, greaterThanOrEqualTo(48));
        expect(tester.getRect(nextFinder).width, greaterThanOrEqualTo(48));
        expect(tester.getRect(nextFinder).height, greaterThanOrEqualTo(48));

        await tester.tap(nextFinder);
        await tester.pump();
        expect(selectedIdx, 2);

        await tester.tap(prevFinder);
        await tester.pump();
        expect(selectedIdx, 0);
      },
    );

    testWidgets(
      'no RenderFlex overflow at 320x568 textScale 1.3 and 375x667 with pager and train chip',
      (tester) async {
        for (final (size, scale) in const [
          (Size(320, 568), 1.3),
          (Size(375, 667), 1.0),
        ]) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            _harness(
              trail: _sampleTrail(
                name: 'Bușteni – Vârful Omu pe Valea Cerbului și Înapoi',
                difficulty: 2,
                distance: 14800,
                duration: 24600,
                ratingAvg: 4.8,
                trainAccessible: true,
              ),
              textScale: scale,
              trailIndex: 0,
              trailCount: 3,
              onSelectTrailIndex: (_) {},
              onOpenDetail: () {},
              onDismiss: () {},
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
