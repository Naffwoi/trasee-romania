import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/trail/page/trail_marking_badge.dart';
import 'package:hiiko/util/trail/trail_marking.dart';

void main() {
  testWidgets(
    'TrailMarkingBadge paints custom square badge for all shapes and colors',
    (tester) async {
      for (final shape in TrailMarkingShape.values) {
        for (final color in TrailMarkingColor.values) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: TrailMarkingBadge(
                    marking: TrailMarking(shape: shape, color: color),
                    size: 24,
                  ),
                ),
              ),
            ),
          );

          final badgeFinder = find.byType(TrailMarkingBadge);
          expect(badgeFinder, findsOneWidget);
          expect(tester.getSize(badgeFinder), const Size(24, 24));
          expect(
            find.descendant(
              of: badgeFinder,
              matching: find.byType(CustomPaint),
            ),
            findsOneWidget,
          );
        }
      }
    },
  );
}
