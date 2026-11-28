import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/hiiko_layout.dart';

void main() {
  testWidgets('navClearance reserves capsule height + margins + bottom inset', (
    tester,
  ) async {
    late double clearance;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(padding: EdgeInsets.only(bottom: 34)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: Builder(
            builder: (context) {
              clearance = navClearance(context);
              return const SizedBox.shrink();
            },
          ),
        ),
      ),
    );

    expect(kNavCapsuleHeight, 52.0);
    expect(clearance, 34.0 + 10.0 + 52.0 + 12.0);
  });
}
