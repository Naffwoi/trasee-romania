import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/review_fields.dart';
import 'package:hiiko/i18n/app_localizations.dart';
import 'package:hiiko/models/trail_condition.dart';

Widget _wrap({
  int? rating,
  Set<TrailCondition> conditions = const {},
  required ValueChanged<int> onRating,
  required ValueChanged<Set<TrailCondition>> onConditions,
  required TextEditingController tipController,
  bool showRating = true,
}) => MaterialApp(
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
      child: ReviewFields(
        rating: rating,
        conditions: conditions,
        onRating: onRating,
        onConditions: onConditions,
        tipController: tipController,
        showRating: showRating,
      ),
    ),
  ),
);

void main() {
  testWidgets(
    'star tap emits onRating(4), tap targets >= 48px, chips toggle, and tip field has maxLength 500',
    (tester) async {
      int? selectedRating;
      Set<TrailCondition> selectedConditions = {};
      final controller = TextEditingController();
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        _wrap(
          rating: selectedRating,
          conditions: selectedConditions,
          onRating: (r) => selectedRating = r,
          onConditions: (c) => selectedConditions = c,
          tipController: controller,
        ),
      );

      final l10n = lookupAppLocalizations(const Locale('en'));
      expect(find.text(l10n.review_composer_rating_q), findsOneWidget);
      expect(find.text(l10n.review_composer_conditions_q), findsOneWidget);

      // 5 stars with >= 48px tap targets
      for (var i = 1; i <= 5; i++) {
        final starFinder = find.byKey(ValueKey('review-star-$i'));
        expect(starFinder, findsOneWidget);
        final size = tester.getSize(starFinder);
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }

      // Tap 4th star -> onRating(4)
      await tester.tap(find.byKey(const ValueKey('review-star-4')));
      await tester.pump();
      expect(selectedRating, 4);

      // All 9 TrailCondition chips rendered
      for (final c in TrailCondition.values) {
        expect(find.text(trailConditionLabel(l10n, c)), findsOneWidget);
      }

      // Toggle Mud chip on
      await tester.tap(find.text(l10n.trail_condition_noroi));
      await tester.pump();
      expect(selectedConditions, contains(TrailCondition.mud));

      // Tip TextField wired with maxLength 500
      final textField = tester.widget<TextField>(find.byType(TextField));
      expect(textField.maxLength, 500);
      expect(textField.controller, same(controller));
    },
  );

  testWidgets('hides rating block when showRating is false', (tester) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _wrap(
        onRating: (_) {},
        onConditions: (_) {},
        tipController: controller,
        showRating: false,
      ),
    );

    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.review_composer_rating_q), findsNothing);
    expect(find.byKey(const ValueKey('review-star-1')), findsNothing);
    expect(find.text(l10n.review_composer_conditions_q), findsOneWidget);
  });
}
