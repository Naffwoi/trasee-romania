import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/components/map/glass_map_button.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';

void main() {
  group('GlassMapButton (RD2-3 Android + MapLibre glass rule)', () {
    testWidgets(
      'uses BackdropFilter on iOS and has >= 48x48 dp tap target and tooltip',
      (tester) async {
        var tapped = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.iOS),
            home: Scaffold(
              body: Center(
                child: GlassMapButton(
                  key: const ValueKey('test-glass-btn'),
                  tooltip: 'Straturi hartă',
                  onPressed: () => tapped++,
                  child: const Icon(Icons.layers),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(BackdropFilter), findsOneWidget);
        expect(find.byTooltip('Straturi hartă'), findsOneWidget);

        final rect = tester.getRect(find.byKey(const ValueKey('test-glass-btn')));
        expect(rect.width, greaterThanOrEqualTo(48));
        expect(rect.height, greaterThanOrEqualTo(48));

        await tester.tap(find.byKey(const ValueKey('test-glass-btn')));
        await tester.pump();
        expect(tapped, 1);
      },
    );

    testWidgets(
      'NEVER uses BackdropFilter on Android and uses 0.90 tinted fill + soft shadow',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.android),
            home: Scaffold(
              body: Center(
                child: GlassMapButton(
                  key: const ValueKey('test-glass-btn-android'),
                  tooltip: 'Hartă 3D',
                  onPressed: () {},
                  child: const Text('3D'),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(BackdropFilter), findsNothing);
        expect(find.byTooltip('Hartă 3D'), findsOneWidget);

        final decoratedBoxes = tester.widgetList<DecoratedBox>(
          find.descendant(
            of: find.byKey(const ValueKey('test-glass-btn-android')),
            matching: find.byType(DecoratedBox),
          ),
        );
        final hasTintedFillAndShadow = decoratedBoxes.any((box) {
          final dec = box.decoration;
          if (dec is! BoxDecoration) return false;
          final color = dec.color;
          final hasShadow = dec.boxShadow != null && dec.boxShadow!.isNotEmpty;
          return color == Colors.white.withValues(alpha: 0.90) && hasShadow;
        });
        expect(hasTintedFillAndShadow, isTrue);
      },
    );

    testWidgets(
      'Android dark mode uses darkSurface at 0.90 alpha without BackdropFilter',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.darkTheme.copyWith(platform: TargetPlatform.android),
            home: Scaffold(
              body: Center(
                child: GlassMapButton(
                  key: const ValueKey('test-glass-btn-dark'),
                  tooltip: 'Locația mea',
                  onPressed: () {},
                  child: const Icon(Icons.my_location),
                ),
              ),
            ),
          ),
        );

        expect(find.byType(BackdropFilter), findsNothing);
        final decoratedBoxes = tester.widgetList<DecoratedBox>(
          find.descendant(
            of: find.byKey(const ValueKey('test-glass-btn-dark')),
            matching: find.byType(DecoratedBox),
          ),
        );
        final hasDarkFill = decoratedBoxes.any((box) {
          final dec = box.decoration;
          if (dec is! BoxDecoration) return false;
          return dec.color == HiikoTokens.darkSurface.withValues(alpha: 0.90) &&
              dec.boxShadow != null &&
              dec.boxShadow!.isNotEmpty;
        });
        expect(hasDarkFill, isTrue);
      },
    );

    testWidgets('GlassMapSurface also gates BackdropFilter to iOS only', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.android),
          home: const Scaffold(
            body: Center(
              child: GlassMapSurface(
                child: SizedBox(width: 200, height: 48),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsNothing);

      await tester.pumpWidget(
        MaterialApp(
          key: const ValueKey('ios-surface-app'),
          theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.iOS),
          home: const Scaffold(
            body: Center(
              child: GlassMapSurface(
                child: SizedBox(width: 200, height: 48),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(BackdropFilter), findsOneWidget);
    });
  });
}
