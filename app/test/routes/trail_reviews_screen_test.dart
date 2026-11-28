import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/review_composer_sheet.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/provider/api_provider.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/routes/trail_reviews_screen.dart';
import 'package:hiiko/util/account_gate.dart';

class _StubApi extends Api {
  _StubApi(this._dio);
  final Dio _dio;

  @override
  Dio build() => _dio;
}

class _PagedCommentsAdapter implements HttpClientAdapter {
  _PagedCommentsAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => handler(options);

  @override
  void close({bool force = false}) {}
}

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubComments extends CommentNotifier {
  _StubComments(this._items);
  final List<Comment> _items;

  @override
  Future<List<Comment>> build(String trailId) async => _items;
}

void main() {
  testWidgets('TrailReviewsScreen renders all comments in CommentList', (
    tester,
  ) async {
    final trail = Trail(
      id: 'tr-rev-screen',
      name: 'Postăvarul',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 1),
    );
    final actor = Actor(
      id: 'a-1',
      collectionId: 'actors',
      collectionName: 'actors',
      created: DateTime.utc(2026, 1, 1),
      updated: DateTime.utc(2026, 1, 1),
      username: 'Dan',
      preferredUsername: 'dan',
      iri: '',
      inbox: '',
      publicKey: '',
      lastFetched: '',
      user: 'u-1',
    );
    final comments = List.generate(
      5,
      (i) => Comment(
        id: 'c-$i',
        text: 'Full review $i',
        author: 'a-1',
        trail: trail.id,
        created: DateTime.utc(2026, 11, 20 - i),
        updated: DateTime.utc(2026, 11, 20 - i),
        expand: CommentExpand(author: actor),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          onlineStatusProvider.overrideWith(_StubOnline.new),
          commentProvider(trail.id).overrideWith(
            () => _StubComments(comments),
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
          locale: const Locale('en'),
          home: TrailReviewsScreen(trail: trail),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.reviews_title), findsOneWidget);
    expect(find.text('Full review 0'), findsOneWidget);
    expect(find.text('Full review 4'), findsOneWidget);
  });

  testWidgets(
    'S0-13: TrailReviewsScreen shows "Încarcă mai multe" when more pages exist and loads page 2 on tap',
    (tester) async {
      final now = DateTime.utc(2026, 11, 26, 12);
      final trail = Trail(
        id: 'tr-paged-reviews',
        name: 'Făgăraș',
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
      );
      final adapter = _PagedCommentsAdapter((options) {
        final page =
            int.tryParse(options.queryParameters['page']?.toString() ?? '') ??
            1;
        final items = page == 1
            ? List.generate(
                30,
                (i) => {
                  'id': 'rev-$i',
                  'text': 'Recenzie pagina 1 #$i',
                  'author': 'a-1',
                  'trail': trail.id,
                  'created': now
                      .subtract(Duration(days: 20 + i))
                      .toIso8601String(),
                  'updated': now
                      .subtract(Duration(days: 20 + i))
                      .toIso8601String(),
                  'expand': {
                    'author': {
                      'id': 'a-1',
                      'collectionId': 'actors',
                      'collectionName': 'actors',
                      'created': '2026-01-01T00:00:00.000Z',
                      'updated': '2026-01-01T00:00:00.000Z',
                      'username': 'Dan',
                      'preferred_username': 'dan',
                      'iri': '',
                      'inbox': '',
                      'public_key': '',
                      'last_fetched': '',
                      'user': 'u-1',
                    },
                  },
                },
              )
            : [
                {
                  'id': 'rev-30',
                  'text': 'Recenzie pagina 2 #30',
                  'author': 'a-1',
                  'trail': trail.id,
                  'created': now
                      .subtract(const Duration(days: 60))
                      .toIso8601String(),
                  'updated': now
                      .subtract(const Duration(days: 60))
                      .toIso8601String(),
                  'expand': {
                    'author': {
                      'id': 'a-1',
                      'collectionId': 'actors',
                      'collectionName': 'actors',
                      'created': '2026-01-01T00:00:00.000Z',
                      'updated': '2026-01-01T00:00:00.000Z',
                      'username': 'Dan',
                      'preferred_username': 'dan',
                      'iri': '',
                      'inbox': '',
                      'public_key': '',
                      'last_fetched': '',
                      'user': 'u-1',
                    },
                  },
                },
              ];
        return ResponseBody.fromString(
          jsonEncode({
            'page': page,
            'perPage': 30,
            'totalItems': 31,
            'totalPages': 2,
            'items': items,
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });
      final dio = Dio(BaseOptions(baseUrl: 'https://trasee.skillfy.ro/api/v1'))
        ..httpClientAdapter = adapter;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            apiProvider.overrideWith(() => _StubApi(dio)),
            commentClockProvider.overrideWithValue(() => now),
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
            home: TrailReviewsScreen(trail: trail),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Recenzie pagina 1 #0'), findsOneWidget);
      expect(find.text('Recenzie pagina 2 #30'), findsNothing);

      final loadMoreBtn = find.text('Încarcă mai multe');
      await tester.scrollUntilVisible(
        loadMoreBtn,
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(loadMoreBtn, findsOneWidget);

      await tester.tap(loadMoreBtn);
      await tester.pumpAndSettle();

      expect(find.text('Recenzie pagina 2 #30'), findsOneWidget);
      expect(find.text('Încarcă mai multe'), findsNothing);
    },
  );

  testWidgets(
    'RD3-3: TrailReviewsScreen shows ReviewSummaryCard + sticky write CTA (>=48dp) with zero overflow at 320x568@1.3x, 375x667, 430x932 and opens ReviewComposerSheet',
    (tester) async {
      final trail = Trail(
        id: 'tr-rev-sticky',
        name: 'Bucegi',
        ratingAvg: 4.8,
        ratingCount: 12,
        ascentCount: 25,
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
      );
      final actor = Actor(
        id: 'a-1',
        collectionId: 'actors',
        collectionName: 'actors',
        created: DateTime.utc(2026, 1, 1),
        updated: DateTime.utc(2026, 1, 1),
        username: 'Dan',
        preferredUsername: 'dan',
        iri: '',
        inbox: '',
        publicKey: '',
        lastFetched: '',
        user: 'u-1',
      );
      final comments = [
        Comment(
          id: 'c-1',
          text: 'Excelent traseu!',
          author: 'a-1',
          trail: trail.id,
          created: DateTime.utc(2026, 11, 20),
          updated: DateTime.utc(2026, 11, 20),
          rating: 5,
          conditions: const ['marcaj_bun'],
          expand: CommentExpand(author: actor),
        ),
      ];

      Widget buildApp(double textScale) => ProviderScope(
        overrides: [
          authProvider.overrideWith(_StubAuth.new),
          onlineStatusProvider.overrideWith(_StubOnline.new),
          accountGateProvider.overrideWithValue((ctx, ref, reason) async => true),
          commentProvider(trail.id).overrideWith(
            () => _StubComments(comments),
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
          builder: (context, home) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
            ),
            child: home!,
          ),
          home: TrailReviewsScreen(trail: trail),
        ),
      );

      for (final (size, scale) in const [
        (Size(320, 568), 1.3),
        (Size(430, 932), 1.0),
        (Size(375, 667), 1.0),
      ]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(buildApp(scale));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.byType(ReviewSummaryCard), findsOneWidget);
        final stickyBtn = find.byKey(
          const ValueKey('trail-reviews-sticky-write-btn'),
        );
        expect(stickyBtn, findsOneWidget);
        expect(tester.getSize(stickyBtn).height, greaterThanOrEqualTo(48));
      }

      await tester.tap(
        find.byKey(const ValueKey('trail-reviews-sticky-write-btn')),
      );
      await tester.pumpAndSettle();

      expect(find.byType(ReviewComposerSheet), findsOneWidget);
      expect(find.text('Publică'), findsOneWidget);
    },
  );
}
