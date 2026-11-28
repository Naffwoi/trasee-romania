import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:maplibre/maplibre.dart';
import 'package:hiiko/components/community/reel_page.dart';
import 'package:hiiko/components/community/reel_route_sheet.dart';
import 'package:hiiko/components/community/track_inset_painter.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/community_post.dart';
import 'package:hiiko/models/community_reel_item.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/local_settings_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/util/account_gate.dart';
import 'package:hiiko/util/geo/polyline.dart';

class _StubAuth extends Auth {
  _StubAuth(this._user);
  final UserEntity? _user;

  @override
  UserEntity? build() => _user;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

UserEntity _signedInUser() => UserEntity(
  id: 'u-me',
  collectionId: 'users',
  collectionName: 'users',
  actorId: 'actor-me',
  username: 'ion',
  preferredUsername: 'ion',
  email: 'ion@example.ro',
  iri: 'https://trasee.skillfy.ro/u/ion',
  serverUrl: 'https://trasee.skillfy.ro',
  created: DateTime(2026),
  updated: DateTime(2026),
);

Dio _mockDio(
  Future<Response<dynamic>> Function(RequestOptions options) handler,
) {
  final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'));
  dio.interceptors.add(
    InterceptorsWrapper(
      onRequest: (options, interceptorHandler) async {
        try {
          final res = await handler(options);
          interceptorHandler.resolve(res);
        } on DioException catch (e) {
          interceptorHandler.reject(e);
        }
      },
    ),
  );
  return dio;
}

final _samplePolyline = PolylineUtil.encode(const [
  Geographic(lat: 45.40, lon: 25.45),
  Geographic(lat: 45.44, lon: 25.48),
  Geographic(lat: 45.45, lon: 25.46),
]);

CommunityReelItem _sampleReel({
  String id = 'sl-1_0',
  String? summitLogId = 'sl-1',
  String? trailId = 'trail-omu',
  String trailName = 'Cabana Omu din Bușteni',
  String? location = 'Bucegi',
  String? photoUrl = 'https://example.ro/omu.jpg',
  int photoIndex = 0,
  int photoCount = 2,
  String? polyline,
  String? authorId = 'actor-ana',
  String authorName = 'Ana Munteanu',
  String? authorHandle = 'ana_m',
  String? text = 'Vedere superbă de pe creastă în zori.',
  int likeCount = 12,
  bool likedByMe = false,
  int commentCount = 4,
  String activityType = 'hike',
}) => CommunityReelItem(
  id: id,
  summitLogId: summitLogId,
  trailId: trailId,
  trailName: trailName,
  location: location,
  photoUrl: photoUrl,
  photoIndex: photoIndex,
  photoCount: photoCount,
  polyline: polyline,
  authorId: authorId,
  authorName: authorName,
  authorHandle: authorHandle,
  created: DateTime.now().subtract(const Duration(days: 2)),
  distanceM: 14200,
  elevationGainM: 1150,
  durationS: 16200,
  text: text,
  likeCount: likeCount,
  likedByMe: likedByMe,
  commentCount: commentCount,
  activityType: activityType,
);

Widget _host({
  required Widget child,
  UserEntity? user,
  Dio? dio,
  List<String>? pushedRoutes,
  Brightness brightness = Brightness.light,
  double textScaleFactor = 1.0,
  bool disableAnimations = false,
}) {
  final pushed = pushedRoutes ?? <String>[];
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, state) => Scaffold(body: child),
      ),
      GoRoute(
        path: '/profile/:handle',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Profile'));
        },
      ),
      GoRoute(
        path: '/trail/:id',
        builder: (context, state) {
          pushed.add(state.uri.toString());
          return const Scaffold(body: Text('Trail Detail'));
        },
        routes: [
          GoRoute(
            path: 'navigate',
            builder: (context, state) {
              pushed.add(state.uri.toString());
              return const Scaffold(body: Text('Navigate'));
            },
          ),
        ],
      ),
    ],
  );

  return ProviderScope(
    overrides: [
      authProvider.overrideWith(() => _StubAuth(user)),
      onlineStatusProvider.overrideWith(_StubOnline.new),
      unitProvider.overrideWithValue('metric'),
      accountGateProvider.overrideWithValue((_, _, _) async => true),
      if (dio != null) apiProvider.overrideWith(() => _StubApi(dio)),
    ],
    child: MaterialApp.router(
      routerConfig: router,
      theme: ThemeData(brightness: brightness, useMaterial3: true),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: AppLocalizations.supportedLocales,
      locale: const Locale('ro'),
      builder: (context, appChild) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScaleFactor),
          disableAnimations: disableAnimations,
        ),
        child: appChild!,
      ),
    ),
  );
}

void main() {
  group('CommunityReelItem model', () {
    test('fromJson parses camelCase and snake_case fields and resolves URLs', () {
      final item = CommunityReelItem.fromJson(
        {
          'id': 'sl-42_0',
          'summitLogId': 'sl-42',
          'trailId': 'tr-9',
          'trailName': 'Vârful Moldoveanu',
          'location': 'Făgăraș',
          'photoUrl': '/api/v1/files/summit_logs/sl-42/pic.jpg',
          'photoIndex': 0,
          'photoCount': 3,
          'polyline': _samplePolyline,
          'authorId': 'actor-ion',
          'authorName': 'Ion Pop',
          'authorHandle': 'ion_p',
          'authorAvatar': 'avatar.png',
          'created': '2026-08-14T12:00:00Z',
          'distanceM': 18500,
          'elevationGainM': 1400,
          'durationS': 21600,
          'text': '<p>Vreme excelentă!</p>',
          'likeCount': 19,
          'likedByMe': true,
          'commentCount': 5,
        },
        baseUrl: 'https://trasee.skillfy.ro',
      );

      expect(item, isNotNull);
      expect(item!.id, 'sl-42_0');
      expect(item.summitLogId, 'sl-42');
      expect(item.trailId, 'tr-9');
      expect(item.trailName, 'Vârful Moldoveanu');
      expect(item.location, 'Făgăraș');
      expect(
        item.photoUrl,
        'https://trasee.skillfy.ro/api/v1/files/summit_logs/sl-42/pic.jpg',
      );
      expect(item.photoIndex, 0);
      expect(item.photoCount, 3);
      expect(item.polyline, _samplePolyline);
      expect(item.authorId, 'actor-ion');
      expect(item.authorName, 'Ion Pop');
      expect(item.authorHandle, 'ion_p');
      expect(
        item.authorAvatar,
        'https://trasee.skillfy.ro/api/v1/files/actors/actor-ion/avatar.png',
      );
      expect(item.distanceM, 18500);
      expect(item.elevationGainM, 1400);
      expect(item.durationS, 21600);
      expect(item.text, 'Vreme excelentă!');
      expect(item.likeCount, 19);
      expect(item.likedByMe, isTrue);
      expect(item.commentCount, 5);
    });

    test('flattenFromPost expands 1 reel per photo and 1 cover reel when empty', () {
      final multiPhotoPost = CommunityPost(
        id: 'sl-1',
        kind: CommunityPostKind.summitLog,
        trailId: 't-1',
        authorId: 'a-1',
        authorName: 'Ana',
        authorHandle: 'ana',
        title: 'Retezat',
        location: 'Hunedoara',
        created: DateTime(2026, 8, 1),
        photos: const ['https://ex.ro/1.jpg', 'https://ex.ro/2.jpg'],
        polyline: _samplePolyline,
        distanceM: 12000,
        gainM: 900,
        durationS: 14400,
        text: 'Superb',
        likeCount: 7,
        likedByMe: true,
      );

      final flattened = CommunityReelItem.flattenFromPost(multiPhotoPost);
      expect(flattened.length, 2);
      expect(flattened[0].photoUrl, 'https://ex.ro/1.jpg');
      expect(flattened[0].photoIndex, 0);
      expect(flattened[0].photoCount, 2);
      expect(flattened[0].summitLogId, 'sl-1');
      expect(flattened[1].photoUrl, 'https://ex.ro/2.jpg');
      expect(flattened[1].photoIndex, 1);
      expect(flattened[1].photoCount, 2);
      expect(flattened[0].id, isNot(flattened[1].id));

      final noPhotoPost = CommunityPost(
        id: 't-2',
        kind: CommunityPostKind.trail,
        trailId: 't-2',
        authorName: 'Dan',
        title: 'Ciucaș',
        created: DateTime(2026, 8, 2),
        thumbnail: 'https://ex.ro/cover.jpg',
      );
      final coverOnly = CommunityReelItem.flattenFromPost(noPhotoPost);
      expect(coverOnly.length, 1);
      expect(coverOnly.single.photoUrl, 'https://ex.ro/cover.jpg');
      expect(coverOnly.single.photoCount, 1);
      expect(coverOnly.single.summitLogId, isNull);
      expect(coverOnly.single.activityType, 'hike');
    });

    test('activityType defaults to hike and parses camelCase + snake_case JSON', () {
      final defaultItem = CommunityReelItem.fromJson({
        'id': 'sl-def_0',
        'trailName': 'Piatra Craiului',
        'authorName': 'Ana',
      });
      expect(defaultItem, isNotNull);
      expect(defaultItem!.activityType, 'hike');

      final camelItem = CommunityReelItem.fromJson({
        'id': 'sl-ski_0',
        'trailName': 'Bâlea Lac',
        'authorName': 'Radu',
        'activityType': 'ski_touring',
      });
      expect(camelItem, isNotNull);
      expect(camelItem!.activityType, 'ski_touring');

      final snakeItem = CommunityReelItem.fromJson({
        'id': 'sl-snow_0',
        'trailName': 'Postăvaru',
        'authorName': 'Ioana',
        'activity_type': 'snowshoe',
      });
      expect(snakeItem, isNotNull);
      expect(snakeItem!.activityType, 'snowshoe');

      final resortItem = CommunityReelItem.fromJson({
        'id': 'sl-res_0',
        'trailName': 'Sinaia',
        'authorName': 'Dan',
        'activity_type': 'resort_ski',
      });
      expect(resortItem, isNotNull);
      expect(resortItem!.activityType, 'resort_ski');

      final copied = defaultItem.copyWith(activityType: 'ski_touring');
      expect(copied.activityType, 'ski_touring');
    });
  });

  group('ReelPage widget', () {
    testWidgets('renders metadata, white Vezi traseul CTA + trail duration, liked heart in HiikoTokens.record, and >=48x48 targets with tooltips', (
      tester,
    ) async {
      var likeTapped = 0;
      var shareTapped = 0;

      await tester.pumpWidget(
        _host(
          child: ReelPage(
            item: _sampleReel(likedByMe: true, likeCount: 25, commentCount: 6),
            photoBuilder: (_, url) => Container(
              key: ValueKey('reel-photo-$url'),
              color: Colors.teal.shade900,
            ),
            onLikeTap: () => likeTapped++,
            onShareTap: () => shareTapped++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('@ana_m'), findsOneWidget);
      expect(find.text('Vedere superbă de pe creastă în zori.'), findsOneWidget);
      expect(find.text('Vezi traseul'), findsOneWidget);
      expect(find.text('Cabana Omu din Bușteni · 4 h 30'), findsOneWidget);
      expect(find.text('25'), findsOneWidget);
      expect(find.text('Trimite'), findsOneWidget);

      // Comment & overflow buttons are hidden from the right rail per E7/E06.
      expect(find.byKey(const Key('reel-comments-btn')), findsNothing);
      expect(find.byKey(const Key('reel-more-btn')), findsNothing);

      // Liked heart uses HiikoTokens.record (#E35A4C).
      final heartIcon = tester.widget<Icon>(find.byIcon(Icons.favorite));
      expect(heartIcon.color, HiikoTokens.record);

      // White Vezi traseul pill uses HiikoTokens.surface + HiikoTokens.ink.
      final seeTrailBtn = tester.widget<FilledButton>(
        find.byKey(const Key('reel-see-trail-btn')),
      );
      expect(
        seeTrailBtn.style?.backgroundColor?.resolve(<WidgetState>{}),
        HiikoTokens.surface,
      );
      expect(
        seeTrailBtn.style?.foregroundColor?.resolve(<WidgetState>{}),
        HiikoTokens.ink,
      );
      expect(find.byIcon(Icons.trending_up), findsOneWidget);

      // Right-rail action buttons have >= 48x48 hit target and non-empty tooltip.
      for (final key in const [
        Key('reel-like-btn'),
        Key('reel-share-btn'),
      ]) {
        final finder = find.byKey(key);
        expect(finder, findsOneWidget);
        final size = tester.getSize(finder);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
        final btn = tester.widget<IconButton>(finder);
        expect(btn.tooltip, isNotNull);
        expect(btn.tooltip!.trim(), isNotEmpty);
      }

      expect(
        tester.getSize(find.byKey(const Key('reel-see-trail-btn'))).height,
        greaterThanOrEqualTo(48),
      );

      await tester.tap(find.byKey(const Key('reel-like-btn')));
      await tester.tap(find.byKey(const Key('reel-share-btn')));
      await tester.pump();

      expect(likeTapped, 1);
      expect(shareTapped, 1);
    });

    testWidgets('tapping Vezi traseul opens ReelRouteSheet with TrackInsetPainter in HiikoTokens.forest and stats', (
      tester,
    ) async {
      var started = 0;
      var opened = 0;

      await tester.pumpWidget(
        _host(
          child: ReelPage(
            item: _sampleReel(polyline: _samplePolyline),
            photoBuilder: (_, _) => const ColoredBox(color: Colors.black),
            onStartTrail: () => started++,
            onOpenTrailPage: () => opened++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('reel-see-trail-btn')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reel-route-sheet')), findsOneWidget);
      expect(find.byKey(const Key('reel-start-trail-btn')), findsOneWidget);
      expect(find.byKey(const Key('reel-open-trail-btn')), findsOneWidget);
      expect(find.text('Pornește pe traseul ăsta'), findsOneWidget);
      expect(find.text('Deschide pagina traseului'), findsOneWidget);
      expect(find.text('14,2 km'), findsOneWidget);
      expect(find.text('1 150 m'), findsOneWidget);

      // Verify TrackInsetPainter renders with HiikoTokens.forest stroke.
      final paints = tester.widgetList<CustomPaint>(
        find.descendant(
          of: find.byKey(const Key('reel-route-sheet')),
          matching: find.byType(CustomPaint),
        ),
      );
      final trackPaint = paints
          .map((p) => p.painter)
          .whereType<TrackInsetPainter>()
          .toList();
      expect(trackPaint, hasLength(1));
      expect(trackPaint.single.strokeColor, HiikoTokens.forest);

      await tester.tap(find.byKey(const Key('reel-start-trail-btn')));
      await tester.pumpAndSettle();
      expect(started, 1);
      expect(find.byKey(const Key('reel-route-sheet')), findsNothing);

      // Re-open and test secondary button.
      await tester.tap(find.byKey(const Key('reel-see-trail-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('reel-open-trail-btn')));
      await tester.pumpAndSettle();
      expect(opened, 1);
    });

    testWidgets('ReelRouteSheet without polyline shows fallback note and NEVER fakes a TrackInsetPainter', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          child: ReelRouteSheet(
            item: _sampleReel(polyline: null),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('reel-route-sheet')), findsOneWidget);
      expect(
        find.text('Traseu fără rută înregistrată — poți vedea pagina traseului.'),
        findsOneWidget,
      );
      final paints = tester.widgetList<CustomPaint>(find.byType(CustomPaint));
      expect(
        paints.map((p) => p.painter).whereType<TrackInsetPainter>(),
        isEmpty,
      );
    });

    testWidgets('long-press opens moderation sheet and fires onBlockedAuthor on confirm', (
      tester,
    ) async {
      var blockedCalled = 0;
      final dio = _mockDio((options) async {
        return Response(
          requestOptions: options,
          statusCode: 201,
          data: {'id': 'blk-1', 'blocked': 'actor-ana'},
        );
      });

      await tester.pumpWidget(
        _host(
          user: _signedInUser(),
          dio: dio,
          child: ReelPage(
            item: _sampleReel(),
            photoBuilder: (_, _) => const ColoredBox(color: Colors.black),
            onBlockedAuthor: () => blockedCalled++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.longPress(find.byType(ReelPage));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-action-block')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('moderation-block-confirm')));
      await tester.pumpAndSettle();

      expect(blockedCalled, 1);
    });

    testWidgets('zero overflow at 320x568 with 1.3x text scale and disableAnimations', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        _host(
          textScaleFactor: 1.3,
          disableAnimations: true,
          child: ReelPage(
            item: _sampleReel(
              photoUrl: null,
              trailName: 'Traseu foarte lung de creastă prin Munții Făgăraș până la Vârful Moldoveanu',
              location: 'Munții Făgăraș · Județul Argeș',
              text: 'Descriere detaliată despre starea traseului, zăpadă pe șa și timp total parcurs.',
              likeCount: 1234,
              commentCount: 567,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('reel-see-trail-btn')), findsOneWidget);

      // Also verify ReelRouteSheet at 320x568 @ 1.3x.
      await tester.tap(find.byKey(const Key('reel-see-trail-btn')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('reel-route-sheet')), findsOneWidget);
    });

    testWidgets(
      'RD12-1: hides activity pill for hike and shows HiikoTokens.mint/forest pill for winter activities with zero overflow at 320x568@1.3x',
      (tester) async {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        // Regular hike reel: pill is hidden to avoid clutter.
        await tester.pumpWidget(
          _host(
            textScaleFactor: 1.3,
            child: ReelPage(
              item: _sampleReel(activityType: 'hike'),
              photoBuilder: (_, _) => const ColoredBox(color: Colors.black),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('reel-activity-pill')), findsNothing);
        expect(tester.takeException(), isNull);

        // Non-hike winter reels display localized hiiko pill.
        for (final (wire, expectedLabel) in const [
          ('ski_touring', 'Schi de tură'),
          ('resort_ski', 'Pârtie'),
          ('snowshoe', 'Rachete de zăpadă'),
        ]) {
          await tester.pumpWidget(
            _host(
              textScaleFactor: 1.3,
              child: ReelPage(
                item: _sampleReel(activityType: wire),
                photoBuilder: (_, _) => const ColoredBox(color: Colors.black),
              ),
            ),
          );
          await tester.pumpAndSettle();

          final pillFinder = find.byKey(const Key('reel-activity-pill'));
          expect(pillFinder, findsOneWidget);
          expect(
            find.descendant(
              of: pillFinder,
              matching: find.text(expectedLabel),
            ),
            findsOneWidget,
          );
          final pillContainer = tester.widget<Container>(pillFinder);
          final dec = pillContainer.decoration as BoxDecoration;
          expect(dec.color, HiikoTokens.mint);
          final textWidget = tester.widget<Text>(
            find.descendant(
              of: pillFinder,
              matching: find.text(expectedLabel),
            ),
          );
          expect(textWidget.style?.color, HiikoTokens.forest);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      'VF2-5 second review: placeholder SVG photos resolve to dark ReelFallbackBackdrop with white/mint TrackInsetPainter',
      (tester) async {
        final fromJsonReel = CommunityReelItem.fromJson({
          'id': 'reel-ph-1',
          'trailId': 'trail-omu',
          'trailName': 'Predeal – Cabana Gârbova – Azuga',
          'photoUrl': 'wanderer_route_placeholder_42.svg',
          'photoCount': 1,
          'polyline': _samplePolyline,
          'authorName': 'hiiko',
          'created': '2026-11-27T09:00:00Z',
        });
        expect(fromJsonReel, isNotNull);
        expect(fromJsonReel!.photoUrl, isNull);
        expect(fromJsonReel.photoCount, 0);

        final flattened = CommunityReelItem.flattenFromPost(
          CommunityPost(
            id: 'post-ph-1',
            kind: CommunityPostKind.trail,
            title: 'Predeal – Cabana Gârbova – Azuga',
            authorName: 'hiiko',
            created: DateTime.utc(2026, 11, 27),
            photos: const ['wanderer_route_placeholder_1.svg'],
            thumbnail: 'wanderer_route_placeholder_1.svg',
            polyline: _samplePolyline,
          ),
        );
        expect(flattened, hasLength(1));
        expect(flattened.first.photoUrl, isNull);
        expect(flattened.first.photoCount, 0);

        var networkCalled = 0;
        await tester.pumpWidget(
          _host(
            child: ReelPage(
              item: _sampleReel(
                photoUrl:
                    'https://trasee.skillfy.ro/api/files/trails/1/wanderer_route_placeholder_99.svg',
                polyline: _samplePolyline,
              ),
              photoBuilder: (_, _) {
                networkCalled++;
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(networkCalled, 0);
        final backdrop = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(CustomPaint).first.evaluate().isEmpty
                    ? find.byType(ReelPage)
                    : find.byType(ReelPage),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        final dec = backdrop.decoration as BoxDecoration;
        expect(dec.gradient, isA<LinearGradient>());
        final grad = dec.gradient! as LinearGradient;
        expect(grad.colors.first, HiikoTokens.forest);
        expect(grad.colors.last, HiikoTokens.darkBackground);

        final customPaint = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .firstWhere((cp) => cp.painter is TrackInsetPainter);
        final painter = customPaint.painter! as TrackInsetPainter;
        expect(painter.strokeColor.a, greaterThanOrEqualTo(0.9));
        expect(painter.startColor, HiikoTokens.mint);
        expect(painter.endColor, Colors.white);
      },
    );
  });
}
