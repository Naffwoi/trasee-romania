import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiiko/theme/colors.dart';
import 'package:hiiko/theme/hiiko_tokens.dart';
import 'package:hiiko/theme/theme.dart';

double _wcagContrast(Color a, Color b) {
  final la = a.computeLuminance();
  final lb = b.computeLuminance();
  final hi = la > lb ? la : lb;
  final lo = la > lb ? lb : la;
  return (hi + 0.05) / (lo + 0.05);
}

bool _isForbiddenGoldOrYellow(Color color) {
  if (color.a == 0) return false;
  final hsv = HSVColor.fromColor(color);
  if (hsv.hue >= 35.0 && hsv.hue <= 60.0 && hsv.saturation > 0.3) {
    return true;
  }
  final hsl = HSLColor.fromColor(color);
  if (hsl.hue >= 35.0 && hsl.hue <= 60.0 && hsl.saturation > 0.3) {
    return true;
  }
  return false;
}

Map<String, Color?> _collectThemeColors(ThemeData theme) {
  final s = theme.colorScheme;
  final tokens = theme.extension<OutdoorTokens>();
  return <String, Color?>{
    'scaffoldBackgroundColor': theme.scaffoldBackgroundColor,
    'colorScheme.primary': s.primary,
    'colorScheme.onPrimary': s.onPrimary,
    'colorScheme.primaryContainer': s.primaryContainer,
    'colorScheme.onPrimaryContainer': s.onPrimaryContainer,
    'colorScheme.secondary': s.secondary,
    'colorScheme.onSecondary': s.onSecondary,
    'colorScheme.secondaryContainer': s.secondaryContainer,
    'colorScheme.onSecondaryContainer': s.onSecondaryContainer,
    'colorScheme.tertiary': s.tertiary,
    'colorScheme.onTertiary': s.onTertiary,
    'colorScheme.surface': s.surface,
    'colorScheme.onSurface': s.onSurface,
    'colorScheme.surfaceContainerLowest': s.surfaceContainerLowest,
    'colorScheme.surfaceContainerLow': s.surfaceContainerLow,
    'colorScheme.surfaceContainer': s.surfaceContainer,
    'colorScheme.surfaceContainerHigh': s.surfaceContainerHigh,
    'colorScheme.surfaceContainerHighest': s.surfaceContainerHighest,
    'colorScheme.onSurfaceVariant': s.onSurfaceVariant,
    'colorScheme.error': s.error,
    'colorScheme.onError': s.onError,
    'colorScheme.errorContainer': s.errorContainer,
    'colorScheme.onErrorContainer': s.onErrorContainer,
    'colorScheme.outline': s.outline,
    'colorScheme.outlineVariant': s.outlineVariant,
    'dividerTheme.color': theme.dividerTheme.color,
    'inputDecorationTheme.fillColor': theme.inputDecorationTheme.fillColor,
    'progressIndicatorTheme.color': theme.progressIndicatorTheme.color,
    'cardTheme.color': theme.cardTheme.color,
    'elevatedButton.bg':
        theme.elevatedButtonTheme.style?.backgroundColor?.resolve(const {}),
    'elevatedButton.fg':
        theme.elevatedButtonTheme.style?.foregroundColor?.resolve(const {}),
    'filledButton.bg':
        theme.filledButtonTheme.style?.backgroundColor?.resolve(const {}),
    'filledButton.fg':
        theme.filledButtonTheme.style?.foregroundColor?.resolve(const {}),
    'outlinedButton.fg':
        theme.outlinedButtonTheme.style?.foregroundColor?.resolve(const {}),
    'outlinedButton.side':
        theme.outlinedButtonTheme.style?.side?.resolve(const {})?.color,
    'textButton.fg':
        theme.textButtonTheme.style?.foregroundColor?.resolve(const {}),
    if (tokens != null) ...<String, Color?>{
      'outdoor.canvas': tokens.canvas,
      'outdoor.surfaceCard': tokens.surfaceCard,
      'outdoor.surfaceElevated': tokens.surfaceElevated,
      'outdoor.inkPrimary': tokens.inkPrimary,
      'outdoor.inkSecondary': tokens.inkSecondary,
      'outdoor.actionPrimary': tokens.actionPrimary,
      'outdoor.onActionPrimary': tokens.onActionPrimary,
      'outdoor.statusSafe': tokens.statusSafe,
      'outdoor.statusWarning': tokens.statusWarning,
      'outdoor.statusDanger': tokens.statusDanger,
      'outdoor.statusInfo': tokens.statusInfo,
      'outdoor.hairlineBorder': tokens.hairlineBorder,
    },
  };
}

void main() {
  group('RD1-1: HiikoTokens single palette source', () {
    test('light theme exposes hiiko green palette and aligns OutdoorTokens', () {
      final light = AppTheme.lightTheme;
      final scheme = light.colorScheme;
      const outdoor = OutdoorTokens.light();

      expect(HiikoTokens.forest, const Color(0xFF1F5A4E));
      expect(HiikoTokens.ink, const Color(0xFF142420));
      expect(HiikoTokens.cabinet, const Color(0xFF4A9183));
      expect(HiikoTokens.sage, const Color(0xFFF4F6F3));
      expect(HiikoTokens.mint, const Color(0xFFE3EEE9));
      expect(HiikoTokens.textSecondary, const Color(0xFF3E514B));
      expect(HiikoTokens.textMuted, const Color(0xFF5E6F69));
      expect(HiikoTokens.border, const Color(0xFFE1E7E3));
      expect(HiikoTokens.borderStrong, const Color(0xFFD5DDD8));
      expect(HiikoTokens.sos, const Color(0xFFB62F24));
      expect(HiikoTokens.record, const Color(0xFFE35A4C));
      expect(HiikoTokens.dangerBg, const Color(0xFFF8E5E2));
      expect(HiikoTokens.dangerText, const Color(0xFF8F2219));
      expect(HiikoTokens.surface, Colors.white);

      expect(scheme.primary, const Color(0xFF1F5A4E));
      expect(scheme.onPrimary, Colors.white);
      expect(scheme.onSurface, const Color(0xFF142420));
      expect(light.scaffoldBackgroundColor, const Color(0xFFF4F6F3));
      expect(scheme.surface, Colors.white);
      expect(scheme.error, const Color(0xFFB62F24));
      expect(scheme.secondary, const Color(0xFFE3EEE9));
      expect(scheme.onSecondary, const Color(0xFF142420));

      expect(outdoor.actionPrimary, scheme.primary);
      expect(AppColors.primaryLight, HiikoTokens.forest);
      expect(AppColors.contentLight, HiikoTokens.ink);
      expect(AppColors.errorLight, HiikoTokens.sos);
    });

    test('dark theme uses calibrated hiiko dark palette with WCAG contrast', () {
      final dark = AppTheme.darkTheme;
      final scheme = dark.colorScheme;
      const outdoor = OutdoorTokens.dark();

      expect(HiikoTokens.darkBackground, const Color(0xFF0F1A17));
      expect(HiikoTokens.darkSurface, const Color(0xFF16231F));
      expect(HiikoTokens.darkSurfaceElevated, const Color(0xFF1E2F2A));
      expect(HiikoTokens.darkPrimary, const Color(0xFF6FB3A4));
      expect(HiikoTokens.darkOnPrimary, const Color(0xFF0F1A17));
      expect(HiikoTokens.darkInk, const Color(0xFFF2F6F4));
      expect(HiikoTokens.darkTextSecondary, const Color(0xFFB6C7C1));
      expect(HiikoTokens.darkBorder, const Color(0xFF2B3E38));
      expect(HiikoTokens.darkSos, const Color(0xFFF87171));
      expect(HiikoTokens.darkOnSos, const Color(0xFF450A0A));
      expect(HiikoTokens.darkDangerBg, const Color(0xFF5C1915));
      expect(HiikoTokens.darkDangerText, const Color(0xFFFEE2E2));

      expect(dark.scaffoldBackgroundColor, HiikoTokens.darkBackground);
      expect(scheme.surface, HiikoTokens.darkSurface);
      expect(scheme.primary, HiikoTokens.darkPrimary);
      expect(scheme.onPrimary, HiikoTokens.darkOnPrimary);
      expect(scheme.onSurface, HiikoTokens.darkInk);
      expect(scheme.error, HiikoTokens.darkSos);
      expect(outdoor.actionPrimary, scheme.primary);

      expect(
        _wcagContrast(scheme.onSurface, scheme.surface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _wcagContrast(HiikoTokens.darkTextSecondary, HiikoTokens.darkSurface),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _wcagContrast(scheme.primary, dark.scaffoldBackgroundColor),
        greaterThanOrEqualTo(3.0),
      );
      expect(
        _wcagContrast(scheme.primary, scheme.onPrimary),
        greaterThanOrEqualTo(4.5),
      );
      expect(
        _wcagContrast(outdoor.statusWarning, outdoor.surfaceCard),
        greaterThanOrEqualTo(7.0),
      );
    });

    test('sun theme keeps high-contrast forest primary on white canvas', () {
      final sun = AppTheme.sunTheme;
      const outdoor = OutdoorTokens.sun();

      expect(sun.scaffoldBackgroundColor, Colors.white);
      expect(sun.colorScheme.primary, const Color(0xFF0F3F35));
      expect(sun.colorScheme.onSurface, Colors.black);
      expect(sun.colorScheme.error, const Color(0xFF991B1B));
      expect(outdoor.actionPrimary, const Color(0xFF0F3F35));
      expect(outdoor.canvas, Colors.white);
      expect(outdoor.inkPrimary, Colors.black);
      expect(outdoor.statusDanger, const Color(0xFF991B1B));
    });

    test('no color in light, dark, or sun themes has gold/yellow hue (35-60 deg, sat > 0.3)', () {
      final themes = <String, ThemeData>{
        'lightTheme': AppTheme.lightTheme,
        'darkTheme': AppTheme.darkTheme,
        'sunTheme': AppTheme.sunTheme,
      };

      for (final entry in themes.entries) {
        final colors = _collectThemeColors(entry.value);
        for (final colorEntry in colors.entries) {
          final color = colorEntry.value;
          if (color == null) continue;
          expect(
            _isForbiddenGoldOrYellow(color),
            isFalse,
            reason:
                '${entry.key}.${colorEntry.key} ($color) falls in forbidden gold/yellow hue 35-60 deg with sat > 0.3',
          );
        }
      }
    });
  });

  group('RD1-2: Figtree font family and typography', () {
    testWidgets('Theme.of(context).textTheme.bodyMedium uses Figtree', (
      tester,
    ) async {
      TextTheme? captured;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Builder(
            builder: (context) {
              captured = Theme.of(context).textTheme;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(captured, isNotNull);
      expect(captured!.bodyMedium?.fontFamily, 'Figtree');
      expect(captured!.bodyMedium?.fontSize, inInclusiveRange(15.0, 16.0));

      final headlineMedium = captured!.headlineMedium!;
      expect(headlineMedium.fontWeight, FontWeight.w800);
      expect(
        headlineMedium.letterSpacing,
        closeTo(-0.02 * headlineMedium.fontSize!, 0.01),
      );

      final titleLarge = captured!.titleLarge!;
      expect(titleLarge.fontWeight, FontWeight.w800);
      expect(
        titleLarge.letterSpacing,
        closeTo(-0.01 * titleLarge.fontSize!, 0.01),
      );
    });

    test('HiikoTokens.numbers enables tabular figures', () {
      expect(
        HiikoTokens.numbers.fontFeatures,
        contains(const FontFeature.tabularFigures()),
      );
    });

    test('bundled Figtree TTF assets exist and are valid font binaries', () {
      const files = <String>[
        'assets/fonts/Figtree/Figtree-Regular.ttf',
        'assets/fonts/Figtree/Figtree-Medium.ttf',
        'assets/fonts/Figtree/Figtree-SemiBold.ttf',
        'assets/fonts/Figtree/Figtree-Bold.ttf',
        'assets/fonts/Figtree/Figtree-ExtraBold.ttf',
      ];
      for (final path in files) {
        final file = File(path);
        expect(file.existsSync(), isTrue, reason: 'Missing $path');
        final bytes = file.readAsBytesSync();
        expect(bytes.length, greaterThan(10000), reason: '$path looks empty');
        final isTrueType =
            bytes[0] == 0x00 &&
            bytes[1] == 0x01 &&
            bytes[2] == 0x00 &&
            bytes[3] == 0x00;
        final isOpenType =
            bytes[0] == 0x4F &&
            bytes[1] == 0x54 &&
            bytes[2] == 0x54 &&
            bytes[3] == 0x4F;
        expect(
          isTrueType || isOpenType,
          isTrue,
          reason: '$path does not have valid TTF/OTF header',
        );
      }
    });
  });

  group('RD1-3: Shapes and onSecondary contrast', () {
    test('buttons, inputs, and cards follow hiiko shapes', () {
      for (final entry in <String, (ThemeData, Color)>{
        'light': (AppTheme.lightTheme, HiikoTokens.forest),
        'dark': (AppTheme.darkTheme, HiikoTokens.darkPrimary),
        'sun': (AppTheme.sunTheme, HiikoTokens.sunPrimary),
      }.entries) {
        final name = entry.key;
        final theme = entry.value.$1;
        final expectedOutlineColor = entry.value.$2;

        final filledStyle = theme.filledButtonTheme.style!;
        expect(
          filledStyle.minimumSize?.resolve(const {}),
          const Size(0, 54),
          reason: '$name filledButton minimumSize',
        );
        expect(
          filledStyle.shape?.resolve(const {}),
          isA<StadiumBorder>(),
          reason: '$name filledButton shape',
        );
        expect(
          filledStyle.textStyle?.resolve(const {})?.fontWeight,
          FontWeight.w700,
          reason: '$name filledButton weight',
        );

        final elevatedStyle = theme.elevatedButtonTheme.style!;
        expect(
          elevatedStyle.minimumSize?.resolve(const {}),
          const Size(0, 54),
          reason: '$name elevatedButton minimumSize',
        );
        expect(
          elevatedStyle.shape?.resolve(const {}),
          isA<StadiumBorder>(),
          reason: '$name elevatedButton shape',
        );
        expect(
          elevatedStyle.textStyle?.resolve(const {})?.fontWeight,
          FontWeight.w700,
          reason: '$name elevatedButton weight',
        );

        final outlinedStyle = theme.outlinedButtonTheme.style!;
        final side = outlinedStyle.side?.resolve(const {});
        expect(side?.width, 1.5, reason: '$name outlinedButton border width');
        expect(
          side?.color,
          expectedOutlineColor,
          reason: '$name outlinedButton border color',
        );
        expect(
          outlinedStyle.shape?.resolve(const {}),
          isA<StadiumBorder>(),
          reason: '$name outlinedButton shape',
        );

        final inputBorder = theme.inputDecorationTheme.border;
        expect(inputBorder, isA<OutlineInputBorder>());
        expect(
          (inputBorder! as OutlineInputBorder).borderRadius,
          BorderRadius.circular(14),
          reason: '$name input borderRadius',
        );

        final cardShape = theme.cardTheme.shape;
        expect(cardShape, isA<RoundedRectangleBorder>());
        expect(
          (cardShape! as RoundedRectangleBorder).borderRadius,
          BorderRadius.circular(16),
          reason: '$name card borderRadius',
        );
      }
    });

    test('onSecondary contrast meets WCAG AA (>= 4.5:1) in light, dark, and sun themes', () {
      for (final entry in <String, ThemeData>{
        'light': AppTheme.lightTheme,
        'dark': AppTheme.darkTheme,
        'sun': AppTheme.sunTheme,
      }.entries) {
        final s = entry.value.colorScheme;
        expect(
          _wcagContrast(s.secondary, s.onSecondary),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} secondary/onSecondary contrast failed',
        );
        expect(
          _wcagContrast(s.primary, s.onPrimary),
          greaterThanOrEqualTo(4.5),
          reason: '${entry.key} primary/onPrimary contrast failed',
        );
      }
    });
  });
}
