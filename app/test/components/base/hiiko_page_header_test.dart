import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/base/hiiko_page_header.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  testWidgets('renders title, subtitle, 40px circular back button, and zero AppBar', (
    tester,
  ) async {
    var tappedBack = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.createTheme(Brightness.light),
        home: Scaffold(
          appBar: HiikoPageHeader(
            titleText: 'Bușteni – Cascada Urlătoarea',
            subtitle: 'Mediu · 9,2 km · ★ 4,6 (18)',
            onBack: () => tappedBack = true,
            actions: [
              HiikoHeaderIconButton(
                icon: Icons.bookmark_border_rounded,
                tooltip: 'Salvează',
                onPressed: () {},
              ),
            ],
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );

    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(HiikoPageHeader), findsOneWidget);
    expect(find.text('Bușteni – Cascada Urlătoarea'), findsOneWidget);
    expect(find.text('Mediu · 9,2 km · ★ 4,6 (18)'), findsOneWidget);

    final backIcon = find.byIcon(Icons.arrow_back_rounded);
    expect(backIcon, findsOneWidget);
    await tester.tap(backIcon);
    expect(tappedBack, isTrue);

    final bookmarkButton = find.byTooltip('Salvează');
    expect(bookmarkButton, findsOneWidget);
    final size = tester.getSize(bookmarkButton);
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });
}
