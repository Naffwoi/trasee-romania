import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/review_summary_card.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/comment.dart';
import 'package:hiiko/models/trail.dart';
import 'package:hiiko/models/trail_condition.dart';
import 'package:hiiko/theme/outdoor_tokens.dart';

bool _isForbiddenYellowOrGold(Color? color) {
  if (color == null || color.a == 0) return false;
  final hsl = HSLColor.fromColor(color);
  return hsl.hue >= 35.0 && hsl.hue <= 60.0 && hsl.saturation > 0.35;
}

void _expectNoYellowChrome(WidgetTester tester) {
  for (final widget in tester.allWidgets) {
    if (widget is Icon) {
      expect(
        _isForbiddenYellowOrGold(widget.color),
        isFalse,
        reason: 'Forbidden yellow/gold icon color: ${widget.color}',
      );
    } else if (widget is Container && widget.decoration is BoxDecoration) {
      final dec = widget.decoration! as BoxDecoration;
      expect(
        _isForbiddenYellowOrGold(dec.color),
        isFalse,
        reason: 'Forbidden yellow/gold container color: ${dec.color}',
      );
    } else if (widget is Text) {
      expect(
        _isForbiddenYellowOrGold(widget.style?.color),
        isFalse,
        reason: 'Forbidden yellow/gold text color: ${widget.style?.color}',
      );
    }
  }
}

Trail _trail({
  double ratingAvg = 4.6,
  int ratingCount = 23,
  int ascentCount = 41,
}) => Trail(
  id: 'tr-summary-1',
  name: 'Vârful Omu',
  ratingAvg: ratingAvg,
  ratingCount: ratingCount,
  ascentCount: ascentCount,
  created: DateTime.utc(2026, 1, 1),
  updated: DateTime.utc(2026, 1, 1),
);

Comment _comment(
  String id, {
  int? rating,
  List<String> conditions = const [],
}) => Comment(
  id: id,
  text: 'Review $id',
  author: 'a-$id',
  trail: 'tr-summary-1',
  created: DateTime.utc(2026, 11, 20),
  updated: DateTime.utc(2026, 11, 20),
  rating: rating,
  conditions: conditions,
);

Widget _wrap(
  Widget child, {
  Locale locale = const Locale('ro'),
  ThemeData? theme,
  double textScale = 1.0,
}) => MaterialApp(
  theme:
      theme ??
      ThemeData.light().copyWith(extensions: const [OutdoorTokens.light()]),
  localizationsDelegates: const [
    AppLocalizations.delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
  ],
  supportedLocales: AppLocalizations.supportedLocales,
  locale: locale,
  builder: (context, home) => MediaQuery(
    data: MediaQuery.of(context).copyWith(
      textScaler: TextScaler.linear(textScale),
    ),
    child: home!,
  ),
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: child,
    ),
  ),
);

void main() {
  group('computeReviewSummaryStats', () {
    test('computes 5..1 star counts, ratedCount, and sorted condition tallies', () {
      final stats = computeReviewSummaryStats([
        _comment('1', rating: 5, conditions: ['marcaj_bun', 'noroi', 'noroi']),
        _comment('2', rating: 5, conditions: ['marcaj_bun', 'zapada']),
        _comment('3', rating: 4, conditions: ['noroi', 'unknown_wire']),
        _comment('4', rating: 2, conditions: ['liniste']),
        _comment('5', rating: null, conditions: ['zapada']),
        _comment('6', rating: 0), // invalid rating ignored
      ]);

      expect(stats.ratedCount, 4);
      expect(stats.starCounts, {5: 2, 4: 1, 3: 0, 2: 1, 1: 0});
      expect(stats.countForStar(5), 2);
      expect(stats.countForStar(3), 0);

      // marcaj_bun (2, idx 0), noroi (2, idx 2), zapada (2, idx 4), liniste (1, idx 8)
      expect(stats.conditionTallies, const [
        ReviewConditionTally(condition: TrailCondition.markingGood, count: 2),
        ReviewConditionTally(condition: TrailCondition.mud, count: 2),
        ReviewConditionTally(condition: TrailCondition.snow, count: 2),
        ReviewConditionTally(condition: TrailCondition.quiet, count: 1),
      ]);
    });

    test('returns zeros and empty condition tallies for empty comments', () {
      final stats = computeReviewSummaryStats(const []);
      expect(stats.ratedCount, 0);
      expect(stats.starCounts, {5: 0, 4: 0, 3: 0, 2: 0, 1: 0});
      expect(stats.conditionTallies, isEmpty);
    });
  });

  group('ReviewSummaryCard widget', () {
    testWidgets(
      'renders tabular average, 5->1 forest bars, "23 de recenzii" summary, and "Ce zic drumeții" pills',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        final comments = [
          _comment('1', rating: 5, conditions: ['marcaj_bun', 'noroi']),
          _comment('2', rating: 5, conditions: ['marcaj_bun']),
          _comment('3', rating: 4, conditions: ['noroi']),
        ];

        await tester.pumpWidget(
          _wrap(ReviewSummaryCard(trail: _trail(), comments: comments)),
        );
        await tester.pumpAndSettle();

        expect(find.text('4,6'), findsOneWidget);
        expect(find.textContaining('23 de recenzii'), findsOneWidget);
        expect(
          find.text(l10n.reviews_summary(l10n.trail_reviews_count(23), 41)),
          findsOneWidget,
        );

        for (var star = 5; star >= 1; star--) {
          expect(find.byKey(ValueKey('review-star-bar-$star')), findsOneWidget);
        }

        expect(find.text(l10n.reviews_hikers_say_title), findsOneWidget);
        expect(
          find.text('${l10n.trail_condition_marcaj_bun} · 2'),
          findsOneWidget,
        );
        expect(find.text('${l10n.trail_condition_noroi} · 2'), findsOneWidget);

        _expectNoYellowChrome(tester);
      },
    );

    testWidgets(
      'hides star bars when ratedCount == 0 and hides conditions when empty',
      (tester) async {
        final l10n = lookupAppLocalizations(const Locale('ro'));
        await tester.pumpWidget(
          _wrap(
            ReviewSummaryCard(
              trail: _trail(ratingAvg: 0, ratingCount: 0, ascentCount: 5),
              comments: [_comment('1', rating: null)],
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const ValueKey('review-star-bar-5')), findsNothing);
        expect(find.text(l10n.reviews_hikers_say_title), findsNothing);
        expect(find.text('0,0'), findsNothing);
      },
    );

    testWidgets('zero yellow chrome in dark and sun modes', (tester) async {
      final comments = [
        _comment('1', rating: 5, conditions: ['marcaj_bun']),
        _comment('2', rating: 3, conditions: ['noroi']),
      ];

      for (final theme in [
        ThemeData.dark().copyWith(extensions: const [OutdoorTokens.dark()]),
        ThemeData.light().copyWith(extensions: const [OutdoorTokens.sun()]),
      ]) {
        await tester.pumpWidget(
          _wrap(
            ReviewSummaryCard(trail: _trail(), comments: comments),
            theme: theme,
          ),
        );
        await tester.pumpAndSettle();
        _expectNoYellowChrome(tester);
      }
    });

    testWidgets(
      'zero RenderFlex overflow at 320x568@1.3x, 375x667, and 430x932',
      (tester) async {
        final comments = [
          _comment(
            '1',
            rating: 5,
            conditions: ['marcaj_bun', 'noroi', 'izvorul_curge', 'liniste'],
          ),
          _comment('2', rating: 4, conditions: ['marcaj_sters', 'copac_cazut']),
        ];

        final viewports = <(Size, double)>[
          (const Size(320, 568), 1.3),
          (const Size(375, 667), 1.0),
          (const Size(430, 932), 1.0),
        ];

        for (final (size, scale) in viewports) {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(
            _wrap(
              ReviewSummaryCard(trail: _trail(), comments: comments),
              textScale: scale,
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
