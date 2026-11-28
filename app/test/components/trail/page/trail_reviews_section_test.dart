import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/review_composer_sheet.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/components/trail/page/trail_reviews_section.dart';
import 'package:hiiko/entities/user_entity.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/actor.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/provider/auth_provider.dart';
import 'package:hiiko/provider/online_status_provider.dart';
import 'package:hiiko/provider/toast_provider.dart';
import 'package:hiiko/provider/trail/comment_provider.dart';
import 'package:hiiko/provider/trail/tour_publish_provider.dart';
import 'package:hiiko/routes/trail_reviews_screen.dart';
import 'package:hiiko/util/account_gate.dart';

class _StubAuth extends Auth {
  @override
  UserEntity? build() => null;
}

class _StubOnline extends OnlineStatus {
  @override
  bool build() => true;
}

class _StubComments extends CommentNotifier {
  _StubComments(this._items, {this.onRefresh});
  final List<Comment> _items;
  final VoidCallback? onRefresh;

  @override
  Future<List<Comment>> build(String trailId) async => _items;

  @override
  Future<void> refresh() async {
    onRefresh?.call();
  }
}

class _StubTourPublish extends TourPublish {
  _StubTourPublish({
    required this.outcome,
    required this.onPublish,
  });

  final PublishOutcome outcome;
  final void Function({
    required String trailId,
    int? rating,
    required Set<TrailCondition> conditions,
    required String text,
  })
  onPublish;

  @override
  Future<PublishOutcome> publishReview({
    required String trailId,
    int? rating,
    required Set<TrailCondition> conditions,
    required String text,
  }) async {
    onPublish(
      trailId: trailId,
      rating: rating,
      conditions: conditions,
      text: text,
    );
    return outcome;
  }
}

Actor _actor(String id, String name, String handle) => Actor(
  id: id,
  collectionId: 'actors',
  collectionName: 'actors',
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
  username: name,
  preferredUsername: handle,
  iri: '',
  inbox: '',
  publicKey: '',
  lastFetched: '',
  user: id,
);

List<Comment> _sampleComments() => List.generate(
  4,
  (i) => Comment(
    id: 'c-$i',
    text: 'Review body $i',
    author: 'a-$i',
    trail: 'tr-rev-1',
    created: DateTime.utc(2026, 11, 20 - i, 10),
    updated: DateTime.utc(2026, 11, 20 - i, 10),
    rating: 5 - (i % 2),
    conditions: i == 0 ? const ['marcaj_bun', 'noroi'] : const ['marcaj_bun'],
    expand: CommentExpand(author: _actor('a-$i', 'User $i', 'user$i')),
  ),
);

Trail _sampleTrail() => Trail(
  id: 'tr-rev-1',
  name: 'Piatra Craiului',
  ratingAvg: 4.6,
  ratingCount: 18,
  ascentCount: 42,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

void main() {
  testWidgets(
    'renders localized big rating, summary, top 3 comments, and pushes TrailReviewsScreen',
    (tester) async {
      final trail = _sampleTrail();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            commentProvider(trail.id).overrideWith(
              () => _StubComments(_sampleComments()),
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
            home: Scaffold(
              body: SingleChildScrollView(
                child: TrailReviewsSection(trail: trail),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('ro'));
      expect(find.text(l10n.reviews_title), findsOneWidget);
      expect(find.byType(ReviewSummaryCard), findsOneWidget);
      expect(find.text('4,6'), findsOneWidget);
      expect(
        find.text(l10n.reviews_summary(l10n.trail_reviews_count(18), 42)),
        findsOneWidget,
      );
      expect(find.text(l10n.reviews_hikers_say_title), findsOneWidget);
      expect(
        find.text('${l10n.trail_condition_marcaj_bun} · 4'),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('review-star-bar-5')), findsOneWidget);

      // Top 3 newest only
      expect(find.text('Review body 0'), findsOneWidget);
      expect(find.text('Review body 1'), findsOneWidget);
      expect(find.text('Review body 2'), findsOneWidget);
      expect(find.text('Review body 3'), findsNothing);

      // See all pushes TrailReviewsScreen
      final seeAllFinder = find.text(l10n.reviews_see_all);
      await tester.ensureVisible(seeAllFinder);
      await tester.pumpAndSettle();
      await tester.tap(seeAllFinder);
      await tester.pumpAndSettle();
      expect(find.byType(TrailReviewsScreen), findsOneWidget);
    },
  );

  testWidgets(
    'TrailReviewsSection has zero RenderFlex overflow at 320x568@1.3x',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final trail = _sampleTrail();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            commentProvider(trail.id).overrideWith(
              () => _StubComments(_sampleComments()),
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
                textScaler: const TextScaler.linear(1.3),
              ),
              child: home!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: TrailReviewsSection(trail: trail),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'write review gates account, opens ReviewComposerSheet, publishes, toasts, and refreshes',
    (tester) async {
      final trail = _sampleTrail();
      var gateCalled = false;
      var refreshCalled = false;
      int? publishedRating;
      String? publishedText;
      late ProviderContainer container;

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            accountGateProvider.overrideWithValue((ctx, ref, reason) async {
              gateCalled = reason == AccountReason.publish;
              return true;
            }),
            commentProvider(trail.id).overrideWith(
              () => _StubComments(
                const [],
                onRefresh: () => refreshCalled = true,
              ),
            ),
            tourPublishProvider.overrideWith(
              () => _StubTourPublish(
                outcome: PublishOutcome.sent,
                onPublish: ({
                  required trailId,
                  rating,
                  required conditions,
                  required text,
                }) {
                  publishedRating = rating;
                  publishedText = text;
                },
              ),
            ),
          ],
          child: Consumer(
            builder: (context, ref, _) {
              container = ProviderScope.containerOf(context, listen: false);
              return MaterialApp(
                localizationsDelegates: const [
                  AppLocalizations.delegate,
                  GlobalMaterialLocalizations.delegate,
                  GlobalWidgetsLocalizations.delegate,
                  GlobalCupertinoLocalizations.delegate,
                ],
                supportedLocales: AppLocalizations.supportedLocales,
                locale: const Locale('en'),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: TrailReviewsSection(trail: trail),
                  ),
                ),
              );
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      final l10n = lookupAppLocalizations(const Locale('en'));
      await tester.tap(find.text(l10n.reviews_write));
      await tester.pumpAndSettle();

      expect(gateCalled, isTrue);
      expect(find.byType(ReviewComposerSheet), findsOneWidget);
      expect(find.text(l10n.tour_done_publish), findsNothing);
      expect(find.text(l10n.review_composer_publish), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('review-star-5')));
      await tester.enterText(find.byType(TextField), 'Superb ridge!');
      await tester.pump();

      await tester.tap(find.text(l10n.review_composer_publish));
      await tester.pumpAndSettle();

      expect(publishedRating, 5);
      expect(publishedText, 'Superb ridge!');
      expect(refreshCalled, isTrue);
      expect(
        container.read(toastProvider).any((t) => t.text == l10n.review_thanks),
        isTrue,
      );
    },
  );

  testWidgets(
    'ReviewComposerSheet displays verifiedCompletionBadge when user has verified log',
    (tester) async {
      final trail = _sampleTrail();
      final l10n = lookupAppLocalizations(const Locale('ro'));

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authProvider.overrideWith(_StubAuth.new),
            onlineStatusProvider.overrideWith(_StubOnline.new),
            reviewHasVerifiedCompletionProvider(trail.id).overrideWithValue(true),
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
            home: Scaffold(body: ReviewComposerSheet(trail: trail)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.byKey(const ValueKey('review-composer-verified-badge')),
        findsOneWidget,
      );
      expect(find.text(l10n.verifiedCompletionBadge), findsOneWidget);
      expect(find.text(l10n.review_composer_publish), findsOneWidget);
      expect(find.text('Publică în comunitate'), findsNothing);
    },
  );
}
